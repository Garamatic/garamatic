# Worksheet: first end-to-end runtime verification

## Session
date: 2026-12-13
branch: main (nothing committed — the whole review is still uncommitted)
services: ticket-masala, gatekeeper-api, portal, mailing-service, odoo-integration (Dockerfiles only)

## Done
- Started a Docker daemon (colima VM, arm64, 4 CPU / 8 GiB) and ran the stack
  end to end for the first time. `security-review/proofs/RUNTIME.md` holds the
  transcript; `report.md` §6.3 summarises it.
- **VULN-19 (new, Medium)** — `ticket-masala`, `gatekeeper-api`,
  `mailing-service` and `odoo-integration` all published `-r linux-x64`, so every
  .NET container died at startup on arm64 with `FileLoadException: The assembly
  architecture is not compatible`. Reproduced, fixed with a portable publish, and
  `ticket-masala` now reaches `healthy`.
- **VULN-20 (new, High)** — `EmailService.cs:76` forced `SecureSocketOptions.StartTls`
  against a plain Mailhog relay; every send threw `NotSupportedException` inside a
  `try/catch`, so the API answered `202` and no mail was sent. Now configurable,
  default `Auto`. The magic-link mail arrives.
- **VULN-07 regression (mine)** — removing `guest:guest` left `ticket-masala` and
  `gatekeeper-api` without `RabbitMQ__UserName`/`Password`; `RabbitMqPublisher`
  fell back to the deleted account (`ACCESS_REFUSED`). Credentials now supplied
  from the environment; 0 auth failures after.
- Proven over HTTP through the real containers: submit → mailed link → verify →
  `portal_session` (HttpOnly, 2 h) → own tickets only; no cookie → 401;
  `?email=<other>` → 401; another citizen's session → `[]`.
- Segmentation proven behaviourally with a passing control: peer on `data`
  reached the listener, peer on `edge` did not.
- Portal image: no credential literal in any layer, no `Portal-Secret` in the
  shipped bundle, template rendered with `$host` intact, CSP/HSTS/Permissions-Policy
  served. Added `portal/05-validate-env.sh` so a missing secret fails with a
  readable message instead of nginx's `unknown "gatekeeper_api_key" variable`
  crash-loop.
- Scorecard extended (`VULN-19`, `VULN-20`, structural AMQP credential check in
  `VULN-07` via `proofs/amqp-credential-check.py`); each new check mutation-tested
  by reintroducing the defect. Final: **open=1 closed=18** (VULN-01 only).
- `dotnet test` (376 passed), `just report` (43 threats — 20 fixed / 11 partial /
  11 open / 1 N/A, register = matrix = report, PDF 1.43 MB).

- **Second wave** — started `mailing-service`, `masala-web`, `odoo`, `odoo-db`,
  `odoo-integration` and `agentic-service` (the last with `--no-deps`, since
  `llama` would pull a ~1.5 GB model for no benefit to the claims under test).
  All are healthy; ten containers in total.
- **`masala-web` did not build** — another VULN-19-class defect, this time caused
  by my own VULN-09 fix: raising the app to `vite 8` left the builder on
  `node:18-alpine`, and rolldown imports `styleText` from `node:util`
  (`SyntaxError: … does not provide an export named 'styleText'`). `npm run build`
  passed on Node 24 locally and failed in the image. Builder moved to
  `node:22-alpine`, runtime pinned to `nginx:1.27-alpine`.
- **VULN-02/VULN-06 verified in a container**, previously only in-process:
  `/tickets`, `/agent/threads`, `/customers/{e}/context`, `POST /agent/chat` and
  `DELETE /agent/threads/{id}` all `401` without a key and `200` with it;
  `/health` and `/metrics` public by design (DAST-01).
- **`odoo-integration` really reaches Odoo**: `Using cached Odoo UID: 2`, all
  three health checks pass, ERP metadata loaded. Odoo's admin port is published on
  `127.0.0.1` only, which is VULN-07 holding at runtime.
- **VULN-19 generalised** from "pinned RID" to "build inputs contradict the image"
  and now checks both conditions (RID, and image Node >= what the declared bundler
  needs). Mutation-tested by reverting each one; the Node check flipped to OPEN
  with `{masala-web(vite 8 on node:18)}`.
- `report.md` §6.3 updated with the second wave and a corrected limits paragraph;
  `proofs/RUNTIME.md` §8/§9 rewritten. PDF rebuilt, consistency checker green.

- **Third wave — DAST against the live container.** ZAP could not run (no Java on
  this host), but the 15 targeted checks could, and had never been pointed at a
  container: 8 pass / 5 fail / 2 info, the same five as 2026-12-12. Fixed four:
  security headers, `Server: uvicorn` banner, `X-Request-ID` reflection, public
  docs/schema (now key-protected); `/metrics` restricted to RFC1918/loopback.
  Re-run: **10 pass, 0 fail, 4 info** (`security-review/dast/results/http-checks-live.txt`).
- Three real mistakes on the way, all caught by the code meant to prove the fixes:
  the hardening middleware was registered *inside* the auth middleware so 401s had
  no headers; `ipaddress.is_private` is true for TEST-NET so the metrics gate let
  `203.0.113.9` through; and `docs_url=None` broke the DAST harness's schema import
  (`KeyError: 'paths'`) — routes kept, moved behind the key.
- 258 agentic-service tests (13 new in `tests/test_http_hardening.py`), threat
  register T-15 moved to Fixed, totals now **21 fixed / 11 partial / 10 open / 1 N/A**,
  risk distribution recomputed from the matrix data instead of by hand.

## Decisions
- Portable publish (no `RuntimeIdentifier`) rather than `ARG TARGETARCH`: the
  `TARGETARCH` substitution was tried first and **did not work** — this builder
  does not define it, so the amd64 default rebuilt the same x64 binary (verified
  via the DLL's PE header, `machine=0x8664`).
- Checks were tightened to structural properties, not more string greps: VULN-07
  now asks "does every broker client carry credentials" because the literal check
  reported CLOSED while the messaging layer was dead.
- VULN-19/VULN-20 are registered as findings but deliberately **not** given
  threat IDs. They are build/delivery defects with no residual attacker path, so
  inventing `T-44`/`T-45` would inflate the STRIDE model to no purpose.
- Left VULN-01 open. Revoking the key is the owner's call and the history rewrite
  is irreversible; the scorecard stays red on it deliberately (`just sec-strict`
  exits 1).

## Next
- **Decide on VULN-01**: revoke the OpenAI key (needs the console), then
  `git filter-repo` + force-push and every collaborator re-clones. The rehearsal
  in `proofs/` shows the rewrite yields 1 key → 0 with 996 files intact, but it
  has only ever run in a throwaway clone.
- **Nothing is committed.** The meta-repo has 30+ modified files, four dirty
  submodules (`ticket-masala`, `mailing-service`, `odoo-integration`,
  `agentic-service`, `masala-web`) and untracked `security-review/`, `bin/`,
  `portal/05-validate-env.sh`, `scripts/pre-commit-secret-scan.sh`, `FEEDBACK.md`.
  Committing and pushing needs explicit authorisation.
- **The stack is still running** (containers up, colima VM up) for anyone who
  wants to click through the portal at `localhost:8093`. `.env` holds generated
  dev credentials and is gitignored. Tear down with
  `docker compose -f demo/docker-compose.yml --env-file .env down`, then
  `colima stop`.
- **Still unexercised at runtime**: `llama` (never started, so no LLM-backed agent
  behaviour), the browser UI (both front ends were fetched over HTTP only), Odoo
  beyond authentication and health, and DAST against the live stack. `make up`
  itself was never run in one shot — the stack was assembled from service lists.
- Consider an x86-64 build check in CI so VULN-19 cannot come back the other way.

## Wave 4 — DAST close-out (2026-12-13, later)

### Done
- `agentic-service`: `UpstreamError` gained `upstream_status`/`network`; the API
  layer classifies upstream failures (`api.py` `_gateway_status_for`,
  `_gateway_message_for`, error handler). `/services/base.py::_map_client_error`.
- 5 new tests in `tests/test_api.py::TestErrorHandling` (502 / 400 / 401 / 503 /
  internal-stays-500).
- Server banners removed: `Program.cs` `AddServerHeader = false` (ticket-masala),
  `portal/nginx.conf` `server_tokens off`, agentic already clean.
- `security-review/dast/http_checks.py`: new **D-16** asserting the gateway-status
  rule. Live: **11 pass, 0 fail, 4 info**.
- Evidence: `dast/results/response-headers-live.txt` (new),
  `dast/results/http-checks-live.txt` (regenerated).
- Docs synced: `dast/README.md` (DAST-06 closed, DAST-04 widened), report §6.2 +
  §6.3, `proofs/RUNTIME.md` §10 (new) with §11/§12 renumbered, FEEDBACK.md.

### Decisions
- **DAST-06 is not registered as a threat.** The register holds threats to assets;
  "wrong status code" is a robustness defect with no asset impact, and inventing
  a T-44 would have inflated the totals for no analytical gain. It stays in the
  DAST table, which is where runtime findings live.
- **DAST-04 widened rather than duplicated.** One property ("servers must not
  advertise their stack") now covers three tiers; a second ID for Kestrel would
  have hidden that they are the same class.
- Upstream 4xx is **mirrored**, not turned into 502. My first fix collapsed them
  and made a malformed id look like a gateway outage; measured, then corrected.

- `.gitleaks.toml`: narrow allowlist (generated `.env`, untracked `.vs/`, two
  fixed test signing keys, the `guest:guest` verification command, the
  `RABBITMQ_PASSWORD` variable reference). Tree went 18 hits → 0, all 18
  previously false positives. `demo/scripts/verify.sh` switched to curl `--user`
  rather than adding another exception.

### Verified
- `dotnet build` 0 errors, `dotnet test` 376 + 73 passed
- `pytest` 263 passed; ruff clean apart from one pre-existing E501 (`api.py:687`)
- `scorecard.sh` `open=1 closed=18`; `--strict` exits 1
- `check-threat-model.py` 43 threats, 21/11/10/1, register = matrix = report
- 12 proofs; `just report` rebuilt the PDF (14 s, 1.44 MB, TOC stable)
- live: 400 / 404 / 200 / 503 all as designed; portal `Server: nginx`,
  ticket-masala no Server header, six security headers present
- secret gate: planted `ghp_…` (36 chars) / `glpat-…` / `sk_live_…` each make the
  hook exit 1; clean tree exits 0 with 0 findings

### Probe mistakes (both made the gate look healthy for the wrong reason)
- `AKIAIOSFODNN7EXAMPLE` is allowlisted by gitleaks — it can never exercise a rule.
- My first `ghp_…` probe was **33 characters**; `github-pat` needs 36. It "passed"
  while testing nothing. Both are recorded in the register and report §10.

### Next
- **VULN-01 is the only open finding** and needs the owner: revoke the OpenAI key,
  then `bin/rewrite-history.sh` (rehearsed in a throwaway clone, never pushed).
- **Nothing is committed** — 43 paths in the meta-repo, five dirty submodules.
- ZAP still not re-run (no Java on this host); x86-64 untested; `make up` never
  run in one shot; no browser drove either UI; ticket-masala CSP still allows
  `unsafe-inline`/`unsafe-eval` (T-38, open).

## Wave 5 — ZAP against portal and ticket-masala, and a login that never worked

### What ran
ZAP baseline (official container; the host's `java` is an Apple stub that exits
"Unable to locate a Java Runtime") against `portal:80` and `ticket-masala:8080` —
the first active scan of either. No High/Medium alerts; 0 FAIL on both.

### Findings and fixes
- **VULN-22** — ZAP 10010/10054: `CultureController` wrote a site-wide cookie from
  an unvalidated query value with no flags. Allowlisted + `HttpOnly`/`SameSite`/`Secure`.
- **VULN-23** — nginx does not merge `add_header`: the portal's asset `location`
  dropped every security header, so `/assets/*.js` shipped with no nosniff and no
  CSP. My earlier header sweep measured `/` only and called it clean.
- **VULN-24** — 7 CDN resources from 4 origins, 1 with SRI. All 7 now carry SHA-384,
  verified UA-invariant before use. WebOptimizer's tag helpers strip `integrity`,
  so the tags are emitted via `Html.Raw` (commented, or someone will "fix" it back).
- **VULN-21** — found by trying to log in: `make secrets` generated hex passwords,
  which the app's own Identity policy rejects, so seeding created **zero** users
  while logging "seeded successfully". New `scripts/seeded-password.sh` generates
  against the policy; the seeder now throws instead of reporting success.

### Verified
- fresh volume: 3 admins created, 0 failures, login **302**; demo stack login 302
- `/Home/Demo` renders 5 SRI tags (the login page is `Layout = null` — my first
  check measured that and wrongly reported 0)
- assets now carry nosniff, CSP, XFO, COOP, CORP
- scorecard **open=1 closed=22** (VULN-01 only); threat model 47 threats,
  25/11/10/1, register = matrix = report; 12 proofs; 263 agentic tests;
  dotnet 0 errors, 376 + 73 tests; OSV 0; secret scan clean; PDF rebuilt
- three new checks mutation-tested: hex generator, dropped SRI, removed nosniff each
  flip their VULN to OPEN, and restoring returns CLOSED

### Next
- VULN-01 remains the only open finding (needs the owner: revoke, then rewrite).
- `.env` seeded passwords were regenerated; anything that cached the old demo
  credentials needs the new ones from `.env`.
- Not done: authenticated ZAP scan of staff pages, active (non-baseline) scan,
  browser-rendered UI check, x86-64.

## Wave 6 — image SCA via Nix (trivy + syft)

Nix was available, which removed the "tools are not installed" excuse behind every
earlier SCA gap. `nix run nixpkgs#trivy` / `#syft` need no installs.

### Findings
- **VULN-25** — 218 CRITICAL/HIGH across seven images, **all with a published fix**,
  none from our source: portal 80 (libexpat/libxml2/libssl3/libcrypto3/libpng/curl),
  masala-web 80, agentic 56, four .NET images 1 each (glibc).
- Fixed with `apk upgrade --no-cache` (portal, masala-web) and `apt-get upgrade`
  (agentic): **80 → 0**, **80 → 0**, **56 → 47**.
- Residual, recorded not hidden: agentic's 47 are `util-linux` with no Debian fix
  (`bookworm` measured worse at 87); the .NET `libc6` CVE cannot be patched in a
  chiselled image — `security-review/sca/accepted.tsv`.

### Tooling added
- `bin/image-sca.sh` + `bin/image-findings.py` (three buckets: fixable / accepted /
  unfixable, matched on CVE+package so a broad id cannot mask a new exposure).
- `just sca-images` / `just sca-image <img>`; CycloneDX SBOM per image via syft
  (portal: 1275 components).
- Syft needs `DOCKER_HOST` (it reads the env var, not the docker CLI context):
  resolved from `docker context inspect` inside the script.

### Verified
- `just sca-images` → exit 0, 0 fixable; deleting the accepted entry → exit 1 naming
  the finding.
- scorecard **open=1 closed=23**; VULN-25 check mutation-tested (removing
  `apk upgrade` from the portal Dockerfile flips it OPEN).
- threat model **48 threats, 26/11/10/1**, register = matrix = report; PDF rebuilt.

### Next
- VULN-01 only. Not done: `pip-audit` for the Python tree, `trivy config` (IaC).

## Wave 4 — the two remaining SCA gaps (nix removed the excuse)

### Done
- **VULN-26 / T-49 — Python tree audited.** `pip-audit` against an export of
  `agentic-service/uv.lock`: **97 advisories across 23 packages** (`starlette`,
  `mcp`, `pyjwt`, `cryptography`, `python-multipart`), all with fixes. Lock
  upgraded to **0**. Newest `mcp` is a major that removed `completion()`, so the
  suite failed at collection — took the newest 1.x instead and pinned
  `mcp>=1.30,<2`. 263 tests pass. Gate: `bin/python-audit.sh` / `just sca-python`,
  auditing the lock so CI needs no resolved venv.
- **VULN-27 / T-50 — build input scanned.** `trivy config` over ten Dockerfiles:
  6 × `DS-0002` (no `USER`, images ran as root) + 1 × `DS-0001` (`:latest`).
  Portal and masala-web moved to `nginx-unprivileged` + `USER 101`; test-runner
  gained `USER node`; tag pinned. `just sca-iac`, accepted-list empty.
- **Test-runner actually stopped mutating a submodule.** The script ran
  `npm install` inside the mounted `integration-contracts` checkout on every test
  run. `NODE_PATH=/runner/node_modules` makes the image supply `ajv`, so the
  contracts mount is now **read-only**.
- Both new findings registered (VULN-26/27, T-49/50), measured by the scorecard,
  and synced into the report and threat model.

### Decisions
- **Deleted the existing `accepted.tsv` entry for `DS-0002`.** Its justification
  claimed the runner bind-mounts the Docker socket; it never has. Worse, with the
  entry present a mutation reintroducing the defect reported `ACCEPTED` — the
  gate passed while measuring a regression. Removed, not re-worded.
- Trivy's compose blind spot is recorded as a scope limitation (measured: only
  `dockerfile` targets appear in its JSON) and covered by the scorecard instead
  of claimed.
- Portability of the non-root runner: bind mounts arrive root-owned under
  virtiofs/colima, so the Makefile chowns the two writable paths to uid 1000.
  Verified both ways — write as `node` failed before, succeeded after.

### Verified
- `just sca-python` → `No known vulnerabilities found` (140 pinned packages)
- `just sca-iac` → exit 0, empty accepted-list
- scorecard **open=1 closed=25**, both new rows mutation-tested (removing
  `USER node` → VULN-27 OPEN; unpinning `mcp` → VULN-26 OPEN)
- threat model **50 threats, 28 fixed / 11 partial / 10 open / 1 N/A**,
  register = matrix = report; STRIDE S 12, T 16, R 4, I 12, D 5, E 15
- `just sec-proofs` 12 passed; `dotnet` suite untouched this wave (no C# edits)
- PDF rebuilt (1.47 MB, 37 pages)

### Next
- **VULN-01**: revoke the OpenAI key, then run the rehearsed rewrite. Owner-only.
- `nuclei` is available via nix and still unrun; ZAP active scan still blocked by
  a stub JRE.
- Nothing committed: meta-repo + five dirty submodules.
