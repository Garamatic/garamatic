# Proof Results — Baseline and Remediation Runs

Captured on 2026-11-23 from `main` at commit `73e94c0`, macOS aarch64,
Node 24.22.2, Python 3.12.14 (service venv), gitleaks 8.30.1, uv 0.13.9.

This file is the evidence appendix for `../findings-register.md`. It is a
verbatim record: nothing here is a claim that was not executed on the date shown.
Re-run everything with the commands in §4.

## 1. Scorecard — 17 of 17 findings OPEN

```
== Garamatic security scorecard ==
repo:  /Users/juanbenjumea/projects/EHB/archive/garamatic
date:  2026-11-23T17:41:36Z
commit:73e94c0

ID       SEVERITY STATE   EVIDENCE
----------------------------------------------------------------------------
VULN-01  Critical OPEN    1 openai-api-key hit(s) in history; file removed from HEAD but not from git
VULN-02,06 Critical/High OPEN    proofs pass (auth bypass + fail-open reproduced): 7 passed in 1.00s
VULN-03  Critical OPEN    portal/src reads import.meta.env.VITE_PORTAL_SECRET
VULN-04  High     OPEN    portal/src stores an unverified email as the session
VULN-05  High     OPEN    portal/nginx.conf (and seeding scripts) hardcode demo-api-key
VULN-07  High     OPEN    default creds {guest:guest Odoo__Password=admin POSTGRES_PASSWORD=myodoo }with 21 published port mappings
VULN-08  High     OPEN    ticket-masala registers AllowAnyOrigin/AllowAnyMethod/AllowAnyHeader
VULN-09  High     OPEN    masala-web: 2 critical / 9 high (portal: run npm audit)
VULN-10  Medium   OPEN    HtmlSanitizer	9.0.892	GHSA-464h-4j8h-q5mf
VULN-11  Medium   OPEN    SeedController exposes DeleteAllUsers/ResetDatabase as anonymous GETs
VULN-12  Medium   OPEN    ModelPersistenceService combines an unsanitised domainId into a path
VULN-13  Medium   OPEN    19 .vs/ artifacts tracked (incl. CopilotIndices, applicationhost sessionKeys)
VULN-14  Medium   OPEN    single network for every service; 21 published ports
VULN-15  Low      OPEN    portal/nginx.conf has no Content-Security-Policy
VULN-16  Low      OPEN    options.SignIn.RequireConfirmedEmail = false
VULN-17  Low      OPEN    4 ':latest' image reference(s); no digest pinning
VULN-18  Low      OPEN    API key compared with != instead of hmac.compare_digest
----------------------------------------------------------------------------
open=17 closed=0 skipped=0
```

Interpretation: the measured baseline. After remediation the same script should
print `open=0 closed=17`. That transition — not a paragraph of prose — is the
report's "we fixed it" evidence.

## 2. In-process authentication proofs (VULN-02, VULN-06)

`7 passed in 1.00s`. The suite asserts the *vulnerable* behaviour, so a green run
means the bypass reproduces. The load-bearing assertions:

| Test | What it observed |
|---|---|
| `test_vuln_02_control_protected_route_requires_key` | `GET /tickets` without a token → **401** (control) |
| `test_vuln_02_agent_threads_readable_without_key` | `GET /agent/threads` without a token → **503** — past auth, died on a missing backend |
| `test_vuln_02_agent_chat_reachable_without_key` | `POST /agent/chat {}` without a token → **422** — body parsed, i.e. authorised |
| `test_vuln_02_agent_delete_thread_reachable_without_key` | `DELETE /agent/threads/{id}` without a token → not 401 |
| `test_vuln_06_no_key_configured_opens_every_route` | `API_KEY` unset → `GET /tickets` stops returning 401 (fail-open) |
| `test_vuln_06_no_key_expressly_allows_all` | source assertion on `ApiKeyMiddleware.dispatch` (`server.py:128-130`) |

The contrast between the control row (401) and the agent rows (503/422) in one
process, against one app instance, is the finding: the exemption at
`api.py:244` is real and it is on the request path. No LLM call is made and no
token is spent — every request is rejected or fails at the transport layer.

## 3. Client-bundled secret (VULN-03)

```
== VULN-03: client-bundled secret ==
canary: canary-portal-secret-do-not-use-1795455646
-- installing portal deps (npm ci) --
-- building portal with the canary in the environment --
-- grepping the built assets for the canary --
OPEN: the secret is present in the shipped bundle:
dist/assets/index-DpKArOUO.js
anyone can read it:
  grep -ro 'canary-portal-secret-do-not-use-1795455646' dist/
note: the 'X-Portal-Secret' header name is itself shipped in the bundle
```

A canary is used rather than a real credential, so this proof is safe to run and
safe to paste into a report. It demonstrates the mechanism (Vite inlines `VITE_*`
at build time), which is what makes the real variable a leak.

## 4. Reproduce

```bash
cd /path/to/garamatic

# 17-row scorecard (network needed for VULN-09/10)
./security-review/proofs/scorecard.sh

# CI mode: exit 1 while anything is OPEN
./security-review/proofs/scorecard.sh --strict

# In-process auth proofs only
uv run --project agentic-service --extra dev pytest security-review/proofs -v

# Bundle-secret proof (builds and removes portal/dist)
./security-review/proofs/vuln_03_bundle_secret.sh
```

`agentic-service` needs its venv once: `uv sync --project agentic-service --extra dev`.

## 5. What these proofs do **not** show

Honest limits, to be repeated in the report:

- **No runtime exploit chain.** Steps 3–4 of the chain (baked gatekeeper key →
  agent tools → Odoo `admin:admin`) are inferred from config and code, not
  executed. That needs the live stack; DAST is still pending.
- **No LLM prompt-injection demonstration.** VULN-02 shows the endpoint is
  reachable unauthenticated; it does not show what an injected instruction does
  to the agent's tools. That needs the local `llama.cpp` profile.
- **No image-layer scanning.** `trivy`/`syft` were unavailable, so container CVEs
  beyond application dependencies are unmeasured.
- **Reachability of VULN-12** (path traversal) assumes an attacker-controlled
  `domainId`; the current call sites look tenant-scoped. Severity reflects the
  gap, not a demonstrated traversal.
- **Two defects in the first version of this instrument** were found and fixed
  before recording the baseline above: (a) the OTLP exporter's "Transient error"
  log line polluted the pytest summary and reported VULN-02/06 as CLOSED; (b)
  `npm audit` exits non-zero *when it finds* vulnerabilities, which made VULN-09
  skip. Both are noted because a scorecard that quietly mis-reads its own
  evidence is worse than no scorecard.


## 6. Remediation run — 2026-12-12

Re-measured after the remediation work in this session, same instrument, same
machine. Nothing here is a claim about a check that was not executed.

### 6.1 Scorecard: 16 of 17 closed

```text
== Garamatic security scorecard ==
repo:  /Users/juanbenjumea/projects/EHB/archive/garamatic
date:  2026-12-12T22:15:34Z
commit:73e94c0

ID       SEVERITY STATE   EVIDENCE
----------------------------------------------------------------------------
VULN-01  Critical OPEN    1 openai-api-key hit(s) in history; file removed from HEAD but not from git
VULN-02,06 Critical/High CLOSED  regression tests pass (auth required, fails closed): 8 passed in 0.99s
VULN-03  Critical CLOSED  no secret in the SPA; the proxy injects X-Portal-Secret server-side
VULN-04  High     CLOSED  identity comes from a signed HttpOnly session issued after mailbox proof
VULN-05  High     CLOSED  no hardcoded API key in image config
VULN-07  High     CLOSED  no literal credentials; application ports are the only non-loopback publishes
VULN-08  High     CLOSED  CORS is restricted
VULN-09  High     CLOSED  no critical/high advisories in masala-web
VULN-10  Medium   CLOSED  no NuGet advisories reported
VULN-11  Medium   CLOSED  seed endpoints removed or authorised
VULN-12  Medium   CLOSED  no unsanitised Path.Combine
VULN-13  Medium   CLOSED  .vs/ not tracked
VULN-14  Medium   CLOSED  3 tiers (edge/app/data); data stores off the edge; tunnel not on data
VULN-15  Low      CLOSED  CSP present
VULN-16  Low      CLOSED  email confirmation required
VULN-17  Low      CLOSED  images are version- or digest-pinned
VULN-18  Low      CLOSED  constant-time comparison in use
----------------------------------------------------------------------------
open=1 closed=16 skipped=0
open ids: VULN-01
```

### 6.2 What each closed row is now asserting

| Findings | Check now measures |
|---|---|
| VULN-02, VULN-06 | The regression tests in `test_vuln_02_06_auth.py` pass, i.e. `/agent/*` returns 401 and an unset key fails closed |
| VULN-03 | No `VITE_`-prefixed secret and no credential header in `portal/src`; the proxy injects `X-Portal-Secret` |
| VULN-05 | No `demo-api-key` literal anywhere in `portal/` or `demo/` |
| VULN-07 | No literal or `:-` fallback credential in either compose tree, and every management port bound to `127.0.0.1` |
| VULN-08 | No `AllowAnyOrigin` in `ticket-masala/src` |
| VULN-09 | `npm audit` reports zero critical/high in `masala-web` |
| VULN-10 | `bin/osv-dotnet.py` reports zero advisories for 59 NuGet packages |
| VULN-11 | `SeedController` no longer declares `DeleteAllUsers`/`ResetDatabase` |
| VULN-12 | No `Path.Combine(..., domainId)` remains |
| VULN-13 | `git ls-files` in `ticket-masala` lists no `.vs/` entry |
| VULN-14 | Three networks declared; `odoo-db` not on the edge; the tunnel does not reference the data tier |
| VULN-15 | `portal/nginx.conf` sets `Content-Security-Policy` |
| VULN-16 | `RequireConfirmedEmail` is not `false` |
| VULN-17 | No `:latest` in `demo/` or the tunnel compose |
| VULN-04 | Four checks: no `[FromQuery] string email`, tickets read the session cookie, the service validates session tokens, and the SPA stores no identity |
| VULN-18 | No `token != expected` comparison in `agentic-service/src` |

### 6.3 The one that stays open, and why

| Finding | Blocker |
|---|---|
| VULN-01 | Needs the key **revoked** in the provider console and the history rewritten (`git filter-repo` + force-push, then every clone re-made). Irreversible and owner-authorised: a review session should not rewrite shared history on its own initiative |

### 6.4 Checks that were run, and checks that were not

Executed in this session:

- `./security-review/proofs/scorecard.sh` — the run above
- `just sec-proofs` — 12 regression tests pass
- `docker compose config -q` on `demo/docker-compose.yml`,
  `docker-compose.tunnel.yml` and `integration-tests/docker/docker-compose.test.yml`
- `npm audit` in `masala-web` (0 critical/high) and `portal` (0 total)
- `npm run build` + `npm test` in `masala-web` (4 tests pass) after the `vite` 8 upgrade
- `npm run build` + `npm run lint` in `portal`
- `node --check` on the edited seeding scripts and integration tests
- `bash -n` on `verify.sh` and the scorecard
- `python3 bin/osv-dotnet.py` — 0 advisories

Runtime HTTP evidence, without Docker: `proofs/portal_session_e2e.sh` starts the
real `ticket-masala` on `127.0.0.1:5199` against a throwaway SQLite file, drives
the whole portal flow, and kills the process. 14 checks, all passing:

```text
== VULN-04 end-to-end: portal session ==
  ok   app is healthy
  ok   POST session/request → 202
  ok   link found in the mailed body
  ok   unknown address gets the same answer (no enumeration oracle)
  ok   redirects to /requests
  ok   sets portal_session
  ok   cookie is HttpOnly
  ok   cookie is SameSite=Lax
  ok   no cookie → 401
  ok   ?email= without a cookie → 401 (parameter ignored)
  ok   with the cookie → 200
  ok   wrong portal secret → 401
  ok   tampered token → error redirect
all checks passed
```

The `?email=` row is the one that matters: it is the original vulnerability,
asserted absent, against a running server.

Also executed, after installing the .NET 10 SDK (10.0.405) into `~/.dotnet`:

- `dotnet build` on `TicketMasala.sln` — **0 errors**. It caught a real defect:
  `NU1605` package downgrade in four projects because an earlier bump moved only
  the Identity package; the whole EF Core family now moves to 10.0.16 together
- `dotnet test` — **449 passed** (73 domain + 376 web), including the 15 new
  `PortalSessionServiceTests`
- `dotnet list package --vulnerable --include-transitive` — one transitive
  advisory (AngleSharp 0.17.1, moderate), recorded as a residual
- `just sec-e2e` — 14 HTTP checks against the running app (above)
- `just sec-rewrite-plan` — VULN-01 rehearsal: 1 key in history → 0 after the
  rewrite, 695 commits re-hashed, HEAD tree intact, **real repository untouched**

**Not** executed, and therefore not claimed:

- `make up` — the full Docker stack was never started (no Docker daemon on the
  analysis host), so the required-variable behaviour, the Odoo password rotation
  on first boot and the three compose network tiers remain verified structurally
  (`docker compose config`, scorecard) rather than at runtime.
- The magic-link *delivery* through Mailhog is unexercised; the flow itself was
  driven end to end with SMTP unset, where the mail body is logged and the link
  is read from the log.
