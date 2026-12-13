# Worksheet: `make up` in one shot, and two scorecard rows that were lying

## Session
date: 2026-12-13
branch: main (still nothing committed — 56 paths plus dirty submodules)
services: agentic-service, ticket-masala, demo (compose + scripts), Makefile

## Done

- Ran `make up` as a single documented command for the first time. Every earlier
  wave assembled the stack from service lists, so the documented path had never
  been executed end to end. It failed in three places, and each failure was
  invisible to every static pass.
- **VULN-34 (Medium, 5.9)** — the three agentic containers could not create their
  approval store: the images run as `USER app` (VULN-27) while the tmpfs data
  mounts stayed root-owned, so two of three crash-looped on
  `unable to open database file`. Fixed with `uid=10001,gid=10001,mode=0700` on
  every agentic data mount. All three healthy.
- **VULN-35 (Medium, 5.9)** — removing `guest` (VULN-07) left the agentic trio
  and the seeding orchestrator authenticating as the deleted account. Fixed by
  binding the credentials; `proofs/amqp-credential-check.py` was extended to the
  pydantic-settings and management-API spellings, so a global grep cannot pass
  while one consumer is unauthenticated.
- **VULN-36 (Low, 3.3)** — the seeder created `/app/data` as its own non-root
  user, failed with EACCES under `set -e`, and reported a healthy seed as failed.
  The directory now belongs to the container that owns it.
- **VULN-37 (Medium, 5.3)** — making the fallback policy unconditional (VULN-31)
  put an authorisation challenge in front of `/metrics`, so a valid scrape token
  got a 302 and Prometheus lost the target. `MapMetrics()` now opts out and the
  token guard decides. Verified live: 401 / 200 / 401 on all five endpoints and
  all eight Prometheus targets `up`.
- **VULN-38 (Low, 3.3)** — a make banner could reach a credential value. The row
  that measured it was the wrong instrument *and* the wrong syntax (see below).
- Re-seeded the demo (the scan-era data was stale): seeder exit 0, `Failed: 0`,
  26 containers up, none unhealthy or restarting.

## The two instrument defects, which matter more than the findings

- **VULN-37's row was vacuous.** It iterated
  `grep -rl FallbackPolicy */src | grep 'Program.cs$'` — but the policy is set in
  `WebApplicationBuilderExtensions.cs`, never in `Program.cs`, so the list was
  always empty and the row reported CLOSED unconditionally. It was green *while
  the source had no `.AllowAnonymous()` at all*: the comment above `MapMetrics()`
  asserted the call was required, and the call was not there. A row that cannot
  see the code it measures is worse than no row.
- **VULN-38's row measured the wrong spelling, with the wrong instrument.** It
  grepped for `$$VAR`, and a `make -n` dry-run cannot see shell expansion at all.
  Measured properly: `@echo "... $(ODOO_ADMIN_PASSWORD)"` prints the value
  because the Makefile `include`s and `export`s `.env`; `@echo "...
  $$ODOO_ADMIN_PASSWORD"` prints it in the shell; naming the variable without
  expanding it prints only the name. The row now runs every echo recipe line
  through make itself with a canary in each credential and `-e` so the
  environment beats `.env`. Both spellings flip it to OPEN.

## Decisions

- Rewrote both rows instead of adding a second check beside them: a vacuous row
  and a correct row measuring the same property is worse, because the next reader
  cannot tell which one is authoritative.
- Kept `AGENT_DB_PATH` and the mount ownership as two separate properties (count
  of owned mounts against count of agentic containers), so a fourth agentic
  service cannot be added with neither.
- Did not add `.AllowAnonymous()` to `gatekeeper-api` or `mailing-service`: they
  set no fallback policy, so the check derives from each project's own policy and
  adding it there would be speculative.
- `bin/risk-matrix.py`'s expected totals are hardcoded per wave on purpose. The
  per-ID comparison catches a status change; the totals catch a row added to one
  file and forgotten in the other.

## Next

- VULN-01 remains the only open finding: revoke the OpenAI key, then the rehearsed
  `git filter-repo`. Owner decision.
- Nothing is committed.
- Still unverified: x86-64, a browser driving either UI, `llama`-backed agent
  behaviour under load.

## Addendum — the browser wave

The gap named in six previous waves ("no browser drove either UI") was closed
with `terminal-browser` against the running portal. Two defects that no HTTP
check could produce:

- **VULN-39 (Medium, 5.3)** — the portal bound `WorkItemType` and `Submit` never
  read it, so a "Voirie" road-defect report reached the dashboard as "Demande
  générale". Type drives routing and the SLA display. Fixed and re-verified in the
  same browser: "Demande F6A944EA — Propreté".
- **VULN-40 (Low, 3.1)** — the login page and email claimed the link "ne
  fonctionne qu'une seule fois"; the same token verified three times
  (`302, 302, 302`). Copy now claims only the 15-minute expiry. Single use needs a
  consumption store and stays a recorded gap.

Both got scorecard rows, both rows mutation-tested
(`proofs/mutation-vuln-39-40.log`). One self-inflicted lesson: my first
instrumentation (a `fetch` wrapper that called `.slice()` on a `FormData` body)
broke the very submission it was measuring, which surfaced as "Submission error"
in the app. The probe was at fault, not the app.

Rebuilding `ticket-masala` re-creates its SQLite volume, so the demo was re-seeded
(`docker compose run --rm seeder` → exit 0).

## Addendum 2 — the staff UI, and the agent chat repaired

Driving the staff UI found a port-label error of mine (8086 is gatekeeper, not
ticket-masala) which had produced a false "not reproducible" for VULN-37 — the
302 reproduces on 8085 and the finding stands as fixed.

It also led to the open item the threat model had carried since VULN-02:
`AgentChat.cshtml` called the agent from the browser with no credential, so the
page rendered and every action 401'd. Repaired properly:

- **VULN-41** — `AgentProxyController` at `/api/agent/*`, role-gated by the staff
  Identity session, adds the agent key server-side and streams SSE through.
  `connect-src` narrowed to `'self'`; `window.__AGENTIC_URL__` removed from the
  layout.
- **VULN-42** — with requests reaching the agent, every message returned
  `400 Model override is not allowed`: the page always sends the model and the
  allowlist was empty. `ALLOWED_LLM_MODELS` now carries exactly the configured
  model.

Verified in the browser: a streamed French answer with a `get_customer_context`
tool call over the seeded data. `dotnet build` 0 errors, `dotnet test` 452 passed,
both rows mutation-tested (`proofs/mutation-vuln-41-42.log`).


## Addendum 3 — architecture, and what "verified" means

Split a blurred question in two:

- **Is the shipped assembly neutral?** Yes, proved from the images:
  `bin/image-assembly-check.py` reads the PE header of each entry assembly and all
  four .NET images are `0x014c` (IL-only), where the pre-fix binary was `0x8664`.
  A copy patched to `0x8664` makes the script exit 1, so it discriminates.
- **Does it run on x86-64?** Not answered. `docker buildx --platform linux/amd64`
  dies at `dotnet restore` with exit 139 under QEMU; `alpine` runs fine under the
  same emulation, so it is the SDK, not the repo. Recorded as an environment
  limit with the exact error (report §6.8, RUNTIME §18).
