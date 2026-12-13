# Worksheet: anonymous CRUD on the project API

## Session
date: 2026-12-13
branch: main (nothing committed)
services: ticket-masala (C# + tests), demo compose, Makefile, scripts/

## Done

Found the most serious defect of the whole review by asking routes directly, with no
credential, instead of fighting the scanner's authentication.

- **VULN-31 (Critical 9.1)** — `WorkContainersController` carried no `[Authorize]`, and
  the global fallback policy was installed only outside Development, which is the
  environment the demo runs in. Result: anonymous `GET 200` (7 project records),
  `POST 201`, `PUT 204`, `DELETE 204`. The read leaks `managerId`/`customerId`, which
  are exactly the keys the create requires, so it is one chain. Fixed in two places:
  fallback policy unconditional, explicit `[Authorize(Roles = "Admin,Employee")]`.
- **VULN-32 (Medium 5.3)** — the same failing request returned the developer exception
  page (type names, method names, call order) to an unauthenticated caller, on a stack
  `docker-compose.tunnel.yml` publishes. Fixed: `ASPNETCORE_ENVIRONMENT` overridable
  (`${ASPNETCORE_ENVIRONMENT:-Development}`) and `scripts/tunnel-preflight.sh` refuses
  to publish a Development stack; `make tunnel-up` runs it first.
- **VULN-33 (Low 3.1)** — the functional suite covering that controller registers an
  `IAuthenticationService` stub that answers every scheme, making authorization inert
  host-wide. `/Employee`, role-protected for months, returns `200` to a Customer through
  it. New suite registers no mock; mutation-tested.

Files changed:
- `ticket-masala/src/TicketMasala.Web/Controllers/Api/V1/WorkContainersController.cs`
- `ticket-masala/src/TicketMasala.Web/Extensions/WebApplicationBuilderExtensions.cs`
- `ticket-masala/src/TicketMasala.Tests/Functional/WorkContainersApiFunctionalTests.cs`
- `demo/docker-compose.yml` (environment overridable)
- `scripts/tunnel-preflight.sh` (new), `Makefile` (`tunnel-up` calls it)
- `security-review/`: findings register, threat model, risk matrix, report (§3/§4/§6.4,
  appendix), `proofs/scorecard.sh` (+3 rows), `proofs/RUNTIME.md` §13,
  `proofs/RUNTIME-2026-12-13-anonymous-crud.md` (new)

## Decisions

- **Fixed the authorization hole at two layers** rather than one. The environment gate
  was the cause; the missing attribute was the reason single-layer protection was not
  enough. Either fix alone would have prevented the finding.
- **Did not flip the demo's default environment to Staging.** It changes seeding,
  cookie policy, Swagger and the documented reset flow, none of which I can verify end
  to end in one pass. Instead the *exposure path* is gated, and Staging is verified to
  work (login, staff API, anonymous refusal, clean error body) so the gate's advice is
  actionable.
- **Deleted my first attempt at the regression test.** It asserted a Customer gets
  `403`, which failed — and investigating why revealed VULN-33: the harness cannot test
  authorization at all. A test that passes for the wrong reason is worse than none, so
  the replacement uses the real pipeline.
- **Left the stack running in Staging**, matching the recommendation; `make up` without
  the override still produces Development.

## Next

- **VULN-01 is the only open finding**, and it needs the owner: revoke the leaked OpenAI
  key in the provider console, then run the rehearsed `git filter-repo` plan in
  `proofs/vuln_01_rewrite_plan.sh`. Nothing has been force-pushed.
- **Nothing is committed** — 56 paths in the meta-repo plus dirty submodules.
  `ticket-masala` now carries the VULN-31/32/33 changes and the new test class.
- **Not verified**: the tunnel itself (no Cloudflare credentials on this host), so the
  preflight is proven by running the script, not by publishing. `make up` in one shot
  still not run. x86-64 untested. No browser drove either UI.
- Worth doing next: extend the authorization probe across every controller
  (`DomainController` has no attribute either, though it only sets a cookie), and make
  `IAuthenticationService` mocking in the test suite a reviewed pattern rather than a
  default.

## Addendum — authenticated staff DAST (same session)

Closed the last named DAST gap without making ZAP understand the login form: a small
reverse proxy (`security-review/dast/auth-proxy.py`) on `garamatic_app` injects the
`Identity.Application` cookie into every upstream request and publishes no port. ZAP
scans the proxy.

- Reach: **1,375 URLs** behind authentication (unauthenticated passes reached 5–10).
- Result: no SQLi, XSS, command injection, SSTI, XXE or open redirect on the staff
  surface.
- **Both High alerts were false positives, and both were tested rather than argued:**
  `40014` "persistent XSS" is a `text/csv` download with `attachment` + `nosniff` and
  no payload in the body; `6` "path traversal" gets `404` on every payload because
  `{id}` binds to a `Guid`.
- **The scan destroyed the demo data** — 812 work items created, all 7 projects
  deleted — because an active scan must send writes. Restored by recreating the
  container (SQLite lives in the container layer, so startup seeding rebuilds it) and
  verified back at 22 items / 7 projects. The recipe now warns and prints the re-seed
  command.
- That accident is also the impact statement for VULN-31: the scanner needed a session
  to destroy the dataset; before the fix, none of those four verbs required one.

Files: `dast/auth-proxy.py`, `dast/run-staff-scan.sh`, `dast/zap-active-auth-staff.yaml`,
`dast/results/zap-staff-active/` (JSON kept, HTML gitignored), `just dast-active-staff`,
`dast/active-scan.md`, report §6.2, `proofs/RUNTIME.md` §14.

## Still open

- **VULN-01** only, and it needs the owner.
- Nothing committed; 56 paths.
- The agentic authenticated routes have their own scan; this one does not overlap them.

### The recipe was then executed on its own

`just dast-active-staff` run end to end (not the hand-typed sequence): 1,357 URLs,
identical alert set, cleanup trap verified, data re-seeded. It also found a defect in
the script itself — the files were created `600`, so the first invocation died with
`PermissionError`; now `755`. A syntax-checked-only recipe would have failed for the next
person to try it.

Confirmed while re-seeding: the shared agent key reads `/api/v1/work-items` (200, 22
records) with role `System` and no tenant scoping, while `/api/v1/work-containers`
refuses it. That is T-03's mechanism, now measured; recorded in `proofs/RUNTIME.md` §14
rather than filed as a new finding.
