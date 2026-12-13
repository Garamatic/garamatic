# Worksheet: scrape token verified live, and the setup path repaired

## Session
date: 2026-12-13
branch: main (nothing committed)
services: agentic-service (config restored after a mutation probe), demo compose,
ticket-masala / mailing-service / odoo-integration (images rebuilt only)

## Done

- **VULN-29 / T-52 verified live, then fixed for real.** The published ports
  answered `200` with no credential while the scorecard read CLOSED: the images on
  the host were built at 13:21, `api.py` gained the gate at 16:06. Rebuilt and
  recreated the five guarded services; now `401` / `200` / `401` (no token / token
  / wrong token) on 3001, 8085, 8086, 8087, 8089. Prometheus scrapes through the
  gate from the mounted credentials file — all five guarded targets `up`.
- **VULN-30 / T-53 — `make secrets` could not run.** Three `#` comments inside a
  `{ …; } >> .env` group; make joins continued lines and the comment eats the
  closing braces (`syntax error: unexpected end of file`). Behind it, an
  all-or-nothing guard never repaired a `.env` written before `METRICS_TOKEN`
  existed — the actual state of this checkout.
- Moved the logic to **`scripts/ensure-secrets.sh`**: reconciles per variable,
  preserves existing values, projects `.secrets/metrics_token` from `.env`.
  Makefile target is now one line.
- **`bin/setup-check.py`** (`just setup-check`) runs `make secrets` in a temp copy
  twice: clean `.env`, and a partial `.env` with a stale token file. Mutation-tested
  both ways.
- Strengthened the **VULN-29 scorecard row**: it now requires the token wired into
  all five services *and* referenced in each of the four source trees. Previously
  it grepped compose only, so it asserted the fix rather than the behaviour.
- `.env.example` gained a section explaining that these values come from
  `make secrets`, not from copying the example file.

## Files changed

- `scripts/ensure-secrets.sh` (new), `Makefile` (secrets recipe + comment)
- `bin/setup-check.py` (new), `justfile` (`setup-check`)
- `security-review/proofs/scorecard.sh` (VULN-29 row, VULN-30 row)
- `security-review/findings-register.md` (VULN-29 rewritten, VULN-30 added)
- `security-review/threat-model/README.md` (T-52 → Fixed, T-53 added, totals)
- `bin/risk-matrix.py` (T-52 rating, T-53 data), regenerated `risk-matrix.{md,png,svg}`
- `security-review/report/report.md` (§3, §4, §6.3, Appendix A, summary counts)
  and the rebuilt `report.pdf`
- `security-review/proofs/RUNTIME.md` §12, `security-review/README.md`
- `.env.example`, `FEEDBACK.md`

## Decisions

- **The setup path gets a check that executes, not one that parses.** `make -n
  secrets | sh -n` reports success against the broken recipe; the defect only
  exists in the shell make builds. Verified by reconstructing the defective
  recipe and watching that check pass.
- **`.env` is the source of truth for `METRICS_TOKEN`.** The token file is a
  projection of it, written on every run, so a stale file cannot outlive the
  value Prometheus presents.
- **Per-tree enforcement instead of a total count.** Counting files across trees
  stayed satisfied at 6 while a single service could lose the gate.

## Checks run (output read)

- `just setup-check` — clean and partial path both ok
- `./security-review/proofs/scorecard.sh` — `open=1 closed=28 skipped=0`
- `--strict` — exit 1
- `just sec-proofs` — 12 passed
- `python3 bin/check-threat-model.py` — 53 threats, register = matrix = report
- `just report` — PDF rebuilt, TOC stable
- live: five `/metrics` endpoints 401/200/401, Prometheus targets `up`,
  13 containers healthy, portal 200

## Next

- **VULN-01** remains the only open finding: revoke the OpenAI key, then run the
  rehearsed `git filter-repo` plan. Needs the owner's explicit go-ahead.
- **Nothing is committed** (~55 paths in the meta-repo, `agentic-service` dirty).
- Not covered: `llama`-backed agent behaviour, authenticated DAST on staff pages,
  x86-64, and a one-shot `make up`.
