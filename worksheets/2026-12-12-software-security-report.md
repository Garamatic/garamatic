# Worksheet: Software Security assignment report

## Session
date: 2026-12-12
branch: main (nothing committed)
services: none changed — `security-review/` and `bin/` only, plus 3 report docs

## Done
- Assembled `security-review/report/report.md` (the deliverable) in the assignment's
  own structure: summary, introduction, DFD, STRIDE, risk assessment, secure
  coding, SAST/DAST, SCA, secrets, logging/monitoring, conclusion, contributions,
  references, two appendices.
- `security-review/report/build.sh` builds `report.pdf` (26 pages) with
  pandoc + weasyprint; `just report` runs it; `report.html` is gitignored.
- Fixed an ID-scheme split: the report had invented `T1–T14` / `I1–I14` while the
  register used `T-01…T-29`. The 14 core-application threats are now registered as
  `T-30…T-43` (matching the claim check: draft T1 = T-30), so one sequence spans
  the report, the register and the matrix. Register totals: 43 threats —
  9 fixed, 10 partial, 23 open, 1 N/A; STRIDE coverage S 11 · T 13 · R 4 · I 11 ·
  D 4 · E 10 (script-computed).
- `bin/risk-matrix.py` is the single source for `security-review/risk-matrix.md`
  and `report/risk-matrix.png`; it refuses to write if the register disagrees.
- `bin/check-threat-model.py` verifies register = risk matrix = report (IDs,
  statuses, totals, STRIDE counts, every §4 rating cell, no unknown IDs).
  Mutation-tested: a wrong `1×4=3` and a wrong status both fail the check.
- Report layout fixes: landscape pages for the two detailed DFDs and the matrix;
  explicit pipe-table column widths (pandoc markdown dash counts); repeating table
  headers; replaced `↔` and `≥`, which the PDF font stack cannot render.
- Figure 5 and Appendix A outputs added: real ZAP screenshot plus verbatim
  scorecard output from this session's runs.

## Decisions
- Include the integrations in scope (the team's draft covered only the core app);
  the assignment's "justify what you exclude" clause is satisfied in §1.3 instead.
- Score risk with OWASP likelihood × impact on a 1–4 scale, three ratings per
  threat (inherent / current / target). CVSS stays in the findings register as
  supporting detail; the assignment asks for four levels, so the matrix is the
  primary scale.
- Keep every claim of "fixed" tied to a run in this session. `just dast-quick`
  (8 pass, 5 fail, 2 info) and 245 agentic-service tests + 12 proofs were re-run,
  not quoted from memory.

## Next
- **Team contributions** — group is two (Juan, Charlotte). Maarten Gortz wrote
  part of the *codebase* for an earlier assignment and is not in this audit group;
  he is named in §1.1 and in the contributions note as the code's third author,
  with no claim on this report. The work-item table credits Charlotte only with
  the joint draft, because the draft's docx has no tracked changes and no comments,
  so per-section authorship cannot be evidenced from the file. **Ask her** which
  sections she wrote or reviewed before submitting.
- Proofread pass: standardised British spelling in prose (`artefact`,
  `authorisation`), kept code identifiers as-is, and added a checker rule that
  strips inline code and rejects American spellings in prose — with prefix
  matching, because `\bartifact\b` missed the plural on the first attempt.
- Added a contents page with **real page numbers** and PDF bookmarks. Numbers
  can't be known before rendering, so `bin/report-toc.py` renders, reads each
  heading's page from the text layer and rewrites the block until the mapping is
  stable; `just report` runs it. Two bugs on the way: the block lacked the `.toc`
  wrapper (so its page-break CSS never applied and it shared page 2 with the
  Summary heading), and the heading search then skipped the page it needed.
  Verified independently: 16 entries, 0 mismatches against the rendered PDF.
- Reconciled a cross-document conflict: `findings-register.md` VULN-09 still
  carried the 2026-11-23 `npm audit` counts while report §7 quotes the
  2026-12-12 re-scan (masala-web 3 critical, portal 1 — both from `cross-spawn`).
  The register now shows both scans side by side instead of being overwritten.
- Nothing is committed; `security-review/`, `bin/`, `justfile`, `FEEDBACK.md` and
  the worksheets are all uncommitted, and `agentic-service` shows a dirty
  submodule from the AI-02/AI-06/AI-07 fixes.

## Addendum — remediation pass (later on 2026-12-12)

Closed VULN-07, VULN-09 and VULN-14: scorecard `open=6` → `open=3`.

**Changed**
- `demo/docker-compose.yml` — every credential is `${VAR:?}`; RabbitMQ starts with
  `RABBITMQ_DEFAULT_USER/PASS` (no `guest` account); management/observability ports
  bound to `127.0.0.1`; three networks (`garamatic_edge`, `garamatic_app`,
  `garamatic_data`); seeded Identity passwords required; `:latest` tags pinned.
- `docker-compose.tunnel.yml` — joins edge + app, never data; `cloudflared` pinned.
- `Makefile` — new `secrets` target (random `.env`), `setup` depends on it; tunnel
  target follows the renamed network; stale credential echoes fixed.
- `scripts/odoo-init.sh`, `scripts/odoo-seed.py` — DB password from the
  environment; admin password rotated off the built-in default on first boot.
- `demo/seeding/seed.js`, the two seed scripts, `demo/scripts/verify.sh`,
  `demo/showcase/index.html`, `demo/docs/{ADMIN-PASSWORDS,DEMO-FLOW,SEEDING}.md`,
  `demo/README.md` — no literal credentials.
- `integration-tests/` — compose + three test files + `env.example` read broker
  credentials from the environment.
- `masala-web` — `npm audit fix` then `vite` 5 → 8 (with lockfile). `portal` —
  `npm audit fix`; now zero advisories.
- `agentic-service/src/agentic_service/config.py` — `extra="ignore"` so a `.env`
  shared with the stack cannot refuse to start the service.
- `bin/risk-matrix.py`, `security-review/threat-model/README.md`,
  `security-review/report/report.md`, `findings-register.md`, `proofs/RESULTS.md`,
  `README.md`, `scorecard.sh` — statuses, counts, prose and Appendix A resynced
  (18 fixed / 11 partial / 13 open / 1 N/A).

**Verified:** scorecard `open=3 closed=14`; 12 proof tests; 245 agentic tests;
`npm run build`+`test` (masala-web), `npm run build`+`lint` (portal);
`docker compose config -q` on all three compose files, with and without a
generated `.env`; `bin/osv-dotnet.py` 0 advisories; `just report` rebuilds the PDF
with the consistency checker green.

**Not verified:** anything C# — no .NET SDK. `make up` not run end to end.

### Second addendum — VULN-03 closed (scorecard `open=2`)

- `portal/src/pages/DashboardPage.tsx` — no `VITE_PORTAL_SECRET`, no credential
  header; calls `/api/portal/tickets` bare.
- `portal/nginx.conf` — injects `X-Portal-Secret "${PORTAL_SECRET}"` for
  `/api/portal/`; `portal/Dockerfile` envsubst filter extended to two variables.
- `ticket-masala/.../PortalsApiController.cs` — `ValidatePortalSecret` fails
  closed (was `return true` when unset) and uses `FixedTimeEquals`; portal-created
  customers get 32 random bytes instead of the literal `Portal@123`.
- compose/`.env.example`/`make secrets`/docs — `PORTAL_SECRET` wired through.
- `scorecard.sh` — VULN-03 now checks SPA *and* proxy injection; **VULN-04's check
  reads the controller**, not the SPA, so a front-end-only change cannot make it
  pass. VULN-04 stays open on purpose; the design is in report §5.5.

Verified: scorecard `open=2 closed=15`; portal build + lint; canary bundle proof
(secret absent from `dist/`); `grep -c Portal-Secret dist/assets/*.js` → 0;
`docker compose config`; `just report` with the consistency checker green
(19 fixed / 11 partial / 12 open / 1 N/A).

### Third addendum — .NET SDK installed; VULN-04 fixed (`open=1 closed=16`)

**Toolchain.** .NET 10.0.405 installed to `~/.dotnet` via `dotnet-install.sh`
(no sudo). `dotnet build` → 0 errors; `dotnet test` → 449 passed. The first build
caught `NU1605` package downgrades in four projects (only the Identity package had
been bumped); all 21 EF Core references now move to 10.0.16 together.

**VULN-04 (portal identity).**
- New `src/TicketMasala.Web/Security/PortalSessionService.cs` — HMAC-SHA256 login
  (15 min) and session (2 h) tokens; purpose + expiry inside the signed payload;
  fails closed with no `Portal:SessionKey`.
- `PortalsApiController` — `POST/GET/DELETE /api/portal/session*`, plus
  `GET /api/portal/tickets` rewritten to read the HttpOnly cookie and take **no**
  identity parameter. `ValidatePortalSecret` fails closed, `FixedTimeEquals`.
- Portal SPA — login page mails a link; Header and Dashboard ask the server who is
  signed in; no `sessionStorage` identity anywhere.
- 15 new tests in `src/TicketMasala.Tests/Security/PortalSessionServiceTests.cs`.
- compose/`.env.example`/`make secrets` — `PORTAL_SESSION_KEY`,
  `PORTAL_PUBLIC_BASE_URL`, SMTP pointed at Mailhog.
- `scorecard.sh` — VULN-04 now asserts four properties across controller, service
  and SPA; also excludes `bin/`, `obj/`, `node_modules`, `dist/` from source greps
  (a build left `AllowAnyOrigin` inside a framework DLL and regressed VULN-08).

**Known residual:** tokens are short-lived and purpose-bound but not single-use —
that needs a token table and a migration.

**Next:** VULN-01 only (revoke + `git filter-repo`, owner decision). Then
`make up` + a scripted magic-link walkthrough, and `just sec-strict` as the gate.

