# Security Review — Garamatic Stack

Software Security group project (Lecturer: Koen Koreman, EHB).
Target: this repository — the Garamatic municipal citizen-portal ecosystem.

## 1. Scope

| Component | Stack | In scope |
|---|---|---|
| `portal` | React 18 + TypeScript (Vite) behind nginx | yes (code + image config) |
| `ticket-masala` | ASP.NET Core (.NET 10), 531 C# files, EF Core + SQLite FTS5 | yes |
| `agentic-service` | Python 3.13, FastAPI + LangChain + MCP, LLM via OpenRouter/OpenAI/llama.cpp | yes |
| `odoo-integration` | ASP.NET Core, Odoo 17 JSON-RPC bridge | yes |
| `mailing-service` | ASP.NET Core + SendGrid | yes |
| `masala-web` | Vite + Handlebars (hbs) build served by nginx | yes — pages, server config, live headers, and the CSP exercised in a browser (2026-12-14) |
| `integration-contracts` | JSON schemas + JS contract validators | yes |
| `garamatic-web` | static site served by nginx | yes — client script, server config and live headers (2026-12-14) |
| `demo`, `integration-tests`, `monitoring`, `scripts` | compose, seed data, test harness, Grafana/Loki/Prometheus/Tempo | yes |
| Home servers (`acerpepe`, `liedelpi`) | deployment targets, not in this repo | **out of scope** |
| Odoo 17 upstream core | third-party product | excluded (only our integration code) |

Out of scope by agreement: production deployment hosts, SendGrid/OpenRouter account
side, and any tenant data belonging to real citizens (all demo data is synthetic).

## 2. Method

Five passes, matching the five course modules.

1. **Architecture / IT-OT mapping** — service and network inventory from compose
   files, Purdue-model mapping, trust-boundary walk (internet → tunnel → portal →
   gatekeeper/API → data stores → LLM).
2. **SAST** — `semgrep scan` with `p/csharp`, `p/python`, `p/typescript`,
   `p/javascript` over every service tree (694 files parsed, 0 parse errors
   except 1 in ticket-masala).
3. **Secret scanning** — `gitleaks` (v8.30.1) over the full git history *and* the
   working tree of all 8 trees, plus the meta-repo history.
4. **SCA** — `npm audit` on every `package-lock.json`; OSV API batch query
   (`api.osv.dev/v1/querybatch`) for all 59 distinct NuGet packages / 64
   versions extracted from `*.csproj` and `Directory.Packages.props`.
5. **Manual code review** — targeted review of authentication, authorization,
   session handling, secret handling, SQL construction, file paths, CORS, TLS
   validation, dependency pinning, and LLM prompt handling.

DAST was performed on 2026-12-12 against a local `agentic-service` (OWASP ZAP
2.17.1 + 15 targeted checks), then on 2026-12-13 against the containerised stack:
`portal` and `ticket-masala` unscanned surfaces, the authenticated staff surface
through a cookie-injecting proxy, and `nuclei` over the live endpoints
(`dast/README.md`, `dast/active-scan.md`, report §6.2). The MCP transport was not
scanned (ZAP has no MCP support). Findings in the register are code- and
config-level; no finding claims runtime exploitability without a reviewable code
path.

### Reproduce

```bash
# SAST
semgrep scan --config p/csharp ticket-masala
semgrep scan --config p/python  agentic-service
semgrep scan --config p/typescript portal

# Secrets (history + worktree)
gitleaks git --redact ticket-masala
gitleaks dir --redact .

# SCA
(cd masala-web && npm audit)
(cd portal && npm audit)
python3 bin/osv-dotnet.py    # NuGet → OSV batch query
python3 bin/setup-check.py   # can a fresh clone generate its credentials?
python3 bin/pin-images.py --check  # is every image reference digest-pinned?
```

## 3. Severity model

CVSS v3.1 base score, computed from the code path in the evidence column. Severity
bands: Critical ≥ 9.0, High 7.0–8.9, Medium 4.0–6.9, Low < 4.0. Scores are
estimates derived from static evidence; each is justified in the register.

## 4. Positives worth reporting

The stack is not uniformly weak — these reduce false-positive noise and show the
team where the existing practice is already right.

- FTS5 search is written as a **parameterized** `FromSqlRaw(sql, searchTerm)`
  (`ticket-masala/src/TicketMasala.Web/Repositories/EfCoreKnowledgeSnippetRepository.cs:49`)
  — no SQL injection despite raw SQL.
- ASP.NET Identity policy is deliberate: length 8, 4-of-4 character classes,
  unique chars 2, lockout 5 attempts / 5 minutes
  (`WebApplicationBuilderExtensions.cs:59-68`).
- The `ticket-masala` runtime image is **non-root** (`USER 1654`) on a chiseled
  ASP.NET base (`ticket-masala/Dockerfile:69,91`).
- `portal/.env.production` is tracked but contains only comments — no secret leak.
- 25 controllers carry `[Authorize]`; `[AllowAnonymous]` appears only on Identity
  pages (plus the `SeedController` finding below).
- `portal/nginx.conf` already sets `X-Frame-Options`, `X-Content-Type-Options`,
  `Referrer-Policy`.
- gitleaks: **0** secrets in the full history of `odoo-integration`,
  `mailing-service`, `masala-web`, `agentic-service`, `integration-contracts`,
  `garamatic-web`.

## 5. Coverage gaps (state these in the report, do not hide them)

| Gap | Impact on conclusions |
|---|---|
| The authenticated *staff* surface was reached with an injected session cookie, but ZAP's own form auth never got past the login wall, and no MCP transport was scanned (`dast/active-scan.md`) | Authenticated scan coverage is real but reached through a test proxy, not through ZAP's auth machinery |
| No live LLM run — no LLM credential or local model served at review time | The prompt-injection → XSS hop is proven at the sink and unproven at the model; see `ai-agentic-findings.md` §4 |
| ~~`trivy` / `syft` / `nuclei` unavailable~~ — closed: all three run from `nixpkgs` | Image-layer CVEs, SBOMs and Dockerfile misconfiguration are now measured (`just sca-images`, `just sca-iac`); `nuclei` was run over the live stack and found T-51 (Odoo). ZAP runs from its container image with the Automation Framework, and the **active** scan has now been run against both targets (0 High; injection rules clean, authenticated surface not reached — see `dast/active-scan.md`) |
| `trivy config` does not detect docker-compose files (measured: only Dockerfile targets appear in its JSON) | Compose-level properties — published management ports, default credentials, network tiers — are asserted by `proofs/scorecard.sh` (VULN-07, VULN-14) instead |
| Odoo 17 core not audited | ERP-side exposure assessed via our integration code and published ports only |
| Publishing `email.send` is authorised by credential, not by content: a service granted that key can mail any recipient it names | Each service holds its own account and publish keys are pinned by topic permission (T-72, Fixed), and the ingestion relay now accepts a declared event-type contract (T-82) — but the *contents* of an allowed event are still trusted |
| ~~The integration suite's assertions predate the hardening (VULN-76)~~ — closed: the suite presents a delegated identity and builds the stack it tests | `make test` exit 0 on 2026-12-14; 10 of 10 suites green, 0 failing assertions (report §6.21) |
| `TicketGate` is per process: two replicas of `odoo-integration` would still race on one ticket | A unique constraint on the Odoo `ref` field, or a shared lease, is the real boundary (T-74 residual) |
| `odoo-integration`'s suite now runs, but `just ci` still does not run any .NET test project except by explicit invocation | A CI step per service keeps a fake from drifting from its interface again (T-75) |
| Real mail-client rendering of the now-escaped values was not observed (Mailhog only) | The encoding is asserted and the delivered MIME body was read; Outlook/Gmail behaviour is out of reach here |
| 1 semgrep parse error in `ticket-masala` | Some C# files may be partially analysed |
| ~~No `dotnet build`~~ — closed: the .NET 10 SDK was installed | The solution builds with 0 errors and 596 tests pass (523 web + 73 domain) at the final snapshot; `dotnet list package --vulnerable` reports one transitive advisory (AngleSharp 0.17.1) |
| ~~`make up` never run end to end~~ — closed: executed once in §6.5 | 26 containers up, none unhealthy; seeder exit 0 (`Failed: 0`); all five `/metrics` endpoints gated; eight Prometheus targets `up` |

## 6. Executable proofs

The register is only worth what it can demonstrate. `proofs/` turns the three
highest-impact findings into runnable evidence and gives every other finding a
deterministic check.

| Artifact | Purpose | Baseline (2026-11-23) |
|---|---|---|
| `proofs/test_vuln_02_06_auth.py` | In-process pytest proofs: `/agent/*` auth bypass (VULN-02) and fail-open config (VULN-06). No network, no LLM spend | 7 passed — the bypass reproduces |
| `proofs/vuln_03_bundle_secret.sh` | Builds the portal with a **canary** and shows it inlined in `dist/assets/*.js` (VULN-03) | canary found in `index-DpKArOUO.js` |
| `proofs/scorecard.sh` | One OPEN/CLOSED row per register entry, 1:1 with VULN ids | baseline `open=17`; report snapshot (2026-12-14) `open=1 closed=79` across 80 findings (VULN-01 owner-blocked); 2026-12-23 re-scan flagged newer advisories VULN-09/VULN-10, both re-closed after `parse5` 8.1.1 and `YamlDotNet` 18.1.2 bumps |
| `proofs/odoo-money-path-live.txt` | VULN-65/67 measured on the rebuilt worker: a €0 resolution acknowledges without an invoice, 150.00 posts invoice 25, −75.00 is refused and dead-lettered | three amounts, three outcomes |
| `proofs/mutation-odoo-money-path.sh` | The money path's mutation run: gate, zero/negative split, boundary validation, ceiling, retry flag and the June breakage each reintroduced; suite and gate must both fail | six mutations, tree restored byte-identical |
| `bin/check-odoo-money-path.py`, `bin/check-odoo-tests-build.sh` | Gates in `just sec`: the per-ticket gate is taken before the check, the boundary validates before any RPC, retryability reads a flag — and the invoice suite compiles and runs | clean; six mutations flip; the build gate retries once on a file lock but fails at once on `error CS` |
| `proofs/mail-relay-closed.txt` | VULN-63/64 measured on the rebuilt container: anonymous `/send` accepted before, 401/401/200/400/400 after, plus the escaped body a real `ticket.created` produced | 5 cells + broker round trip |
| `mailing-service/tests/MailingService.Tests` | The service's **first** test project (51 tests): token helper, address/subject validation, and every template parameter's escaping — each builder exercised once per parameter | 51 passed; `proofs/mutation-vuln-63-64.sh` flips every guard |
| `bin/check-mail-send-auth.py`, `bin/check-mail-template-escaping.py` | Structural gates in `just sec`: the `/send` guard must sit before the send and both compose files must require the variable; every string parameter of every email builder must be encoded | both clean; four mutations flip |
| `proofs/RESULTS.md` | Verbatim captured output + reproduce commands + what the proofs do *not* show | — |
| `proofs/RUNTIME.md` | End-to-end runs of the real stack (2026-12-13): the defects only running could find, the citizen flow proven over HTTP, segmentation with a passing control, and the documented `make up` path executed once | 26 containers up, none unhealthy; seeder `Failed: 0`; eight Prometheus targets `up` |
| `proofs/amqp-credential-check.py` | Structural check: every compose service that declares `RabbitMQ__HostName` must also declare a user and password | clean; mutation-tested |
| `proofs/mutation-vuln-34-38.log` | Mutation run for the five `make up` findings: each defect is reintroduced and its row must go OPEN | M1–M5 all flip; tree restored and re-measured |
| `proofs/mutation-vuln-39-40.log` | Same discipline for the two browser findings | both flip; restored |
| `proofs/mutation-vuln-41-42.log` | Same discipline for the agent-chat findings (proxy role-gate, allowlist) | both flip; restored |
| `proofs/agent_delegation_e2e.sh` | End-to-end proof of AI-03/VULN-50: the key alone is a service credential, a signed delegation token is a staff identity, and the real chat page runs its tool calls under it. Also the CSRF gate on the chat POST | **14 checks, all passing** (two consecutive runs) |
| `proofs/mutation-vuln-50-51.log` | Mutation runs for VULN-50/51 and the AI-03 row: each link of the delegation chain is removed in turn, the login partition key is stripped of its method, and every row must go OPEN | four flips; all restored |
| `proofs/email_ingestion_e2e.sh` | End-to-end proof of VULN-55: the real app against a throwaway IMAP server. Three messages — a headerless forged `From:`, an authenticated in-domain sender, an authenticated stranger — must yield exactly one ticket, owned by the sender's account | **all checks passing**; the forged address has no account |
| `proofs/csp_pages_check.py` | Against the live stack: every `data-csp-*` action resolves to a registered handler, every inline block carries the response nonce, each block parses. Reuses its session (the login limiter allows five attempts per fifteen minutes per address) and refuses to measure a login page, which answers 200 | 5 pages consistent on three consecutive runs; a declared action with no handler fails it, and so does an expired session instead of a silent pass |
| `bin/secret-scan.sh` | Three scopes for VULN-01: `range` (commits not on `origin/main`), `history` (everything, tolerating only the two dead demo literals), `--selftest` (plants a synthetic key in a throwaway repo and requires it to be reported) | range clean over 20 commits; history reports exactly the 4 known literals; the canary fails the run if the scan stops matching |
| `bin/pin-images.py` | Resolves every compose image and Dockerfile base to its index digest; `--check` is an offline gate | 33 references pinned; unpinning any one reference fails it |
| `bin/image-assembly-check.py` | Reads the PE header of a shipped entry assembly and fails unless it is IL-only — the property VULN-19 fixed | all four .NET images `0x014c`; a DLL patched to `0x8664` fails |

Run: `just sec` (report), `just sec-strict` (exit 1 while anything is open),
`just sec-proofs` (pytest only). **Added 2026-12-24:** VULN-81 (any customer
could act on any ticket), VULN-82 (hidden ticket fields
trusted from customers), VULN-83 (agent approval gate sidestepped) and VULN-84 (ingestion
accepted ticket.resolved), found and closed, so the count is now 1 open, 83 closed across 84. Report snapshot (2026-12-14): **1 open, 79 closed**
across 80 findings — VULN-01 needs an owner-authorised key revocation and history
rewrite. A live re-run on 2026-12-23 flagged two newly published advisories (VULN-09
`parse5` in `masala-web`, VULN-10 `YamlDotNet` 16.3.0); both were fixed the same day
(`parse5` 8.1.1, `YamlDotNet` 18.1.2; `npm audit` 0, OSV 0, 29 masala-web tests and
596 .NET tests pass). Docker-dependent VULN-58 could not be re-verified on 2026-12-23
without the Docker daemon (its row reads OPEN on this host; the 2026-12-14 snapshot
records it CLOSED with promtool output).
The scorecard is deliberately inverted from a
test suite — a green run means the vulnerability is present, because that is the
measured baseline; after remediation the same script must print `open=0`.

### AI / agentic chapter (course module 3)

`ai-agentic-findings.md` is a self-contained pass over everything where untrusted
text meets a model and where a model's proposal meets the backend. Nine findings
(AI-01…AI-09), each with a row in its own scorecard. Baseline **9 of 9 open**;
current state **9 closed, 0 open, 0 skipped** — every closed row is a positive
check that was mutation-tested, which is what removed the five `SKIP` rows the
baseline produced once the vulnerable code had been deleted.

| Artifact | Purpose | Baseline (2026-11-30) |
|---|---|---|
| `ai-agentic-findings.md` | Findings, OWASP LLM/ASI + STRIDE mapping, weak-vs-strong fixes, remediation order | 2 Critical, 4 High, 3 Medium |
| `proofs/ai_self_approval.py` | Exercises real approval handlers and interceptor with a fake resolution handler and stub invoice service; no real mutation or model call | exits 0 — interceptor bypass demonstrated |
| `proofs/test_ai_real_path.py` | Regression test through real `LangGraphAdapter`, `resolve_ticket` handler, `GaramaticService`, and `ApprovalStore(":memory:")` with an `AsyncMock` ticket port | 1 passed (11/11 via `just sec-proofs`) — self-approval & unbound grant reach ticket port |
| `proofs/ai_scorecard.sh` | Positive check per AI finding (fails when the defect returns), plus a live `node` execution of the shipped `marked` bundle | `open=9 closed=0 skipped=0` → **`open=0 closed=9 skipped=0`** |
| `proofs/AI-RESULTS.md` | Verbatim captured output, versions, and the explicit not-attempted list | — |

Run: `just ai-sec`, `just ai-sec-strict`, `just ai-sec-approval`.

The AI scorecard detects baseline indicators; it does **not** verify fixes. A
changed or unavailable indicator is `SKIP`, not proof of closure. Strict mode
fails on either `OPEN` or `SKIP`; it cannot pass until the heuristics are
replaced with tests that establish remediation. Test the scorecard itself with
`python3 -m unittest discover -s security-review/proofs -p test_ai_scorecard.py`.

A scorecard whose checks mis-read their own evidence is worse than none, so two
instrument defects found during the baseline run are recorded in `RESULTS.md` §5
rather than silently patched away.

## 6b. Threat model and DAST

| Artifact | Purpose |
|---|---|
| `threat-model/README.md` | DFD Level 0 / 1a / 1b, trust boundaries, element and flow catalogue, STRIDE per element, 91-threat register with status |
| `dast/README.md` | OWASP ZAP + targeted HTTP checks against a local agentic-service; findings DAST-01..06 |

## 7. Tooling used

`semgrep`, `gitleaks` 8.30.1, `npm audit` 11.19.1 (Node 24.22), OSV batch API,
`pip-audit` 2.10 against the exported `uv.lock`, `trivy` (image + config) and
`syft` from `nixpkgs`, .NET 10 SDK (`dotnet build`, `dotnet test`,
`dotnet list package --vulnerable`), `jq`, `git` 2.x, Docker 29 via colima for the
runtime waves, `nuclei` 3.11.1 + templates v10.5.4 from `nixpkgs` against the live
stack (4,824 signed templates per endpoint, nine endpoints, `-no-interactsh`). ZAP
runs from its container image; the active scan was run through the Automation
Framework because `zap-full-scan.py` never writes its report on this host.

Gates, all of which are recipes: `just sec` (findings), `just ai-sec` (AI),
`just sec-proofs`, `just dast` / `dast-quick`, `just sca-images`, `just sca-python`,
`just sca-iac`, `just report`.
