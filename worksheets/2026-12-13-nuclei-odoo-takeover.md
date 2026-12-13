# Worksheet: nuclei scan and the Odoo database-manager takeover

## Session
date: 2026-12-13
branch: main (nothing committed)
services: ticket-masala (Odoo config), meta-repo (scripts, compose, docs)

## Done
- Ran **nuclei 3.11.1** (templates v10.5.4) via `nix run nixpkgs#nuclei` against
  nine published endpoints: 4,824 signed templates each, `-no-interactsh`.
  Transcript: `security-review/dast/results/nuclei-live.txt`.
- **VULN-28 / T-51 (Critical, 9.3)** — Odoo's master password was left at the
  image default. The unauthenticated `/web/database/{backup,drop,restore}`
  controllers install the posted password as the master password and then verify
  against it, so any non-empty value authorises a full dump. Reproduced on a
  throwaway container: 9.5 MB `dump.sql` returned to an unauthenticated POST.
  Fixed in `scripts/odoo-init.sh` (require `ODOO_MASTER_PASSWORD`, pin
  `admin_passwd`, `list_db = False`, `dbfilter = ^odoo$`), `demo/docker-compose.yml`
  and `Makefile` (`make secrets`), plus `security-review/scorecard.sh` guard.
- **VULN-29 / T-52 (Medium, 5.3, open by choice)** — `/metrics` unauthenticated on
  five back-end services published on `0.0.0.0`. No PII. Fix is a scrape token
  across five services plus Prometheus; recommendation recorded rather than
  half-implemented.
- Register/risk matrix/report synced: 52 threats, 29 fixed / 11 partial / 11 open
  / 1 N/A; `check-threat-model.py` green; PDF rebuilt.

## Decisions
- Proved the Odoo behaviour on a **throwaway** container, not the demo. The first
  probe was run against the demo container and rotated its master password to a
  guessable value — recorded as an incident in the register and rotated to the
  generated secret. State-changing endpoints are not read-only to probe.
- Did not bind `/metrics` ports to loopback: it would silence the scan without
  reducing what an attacker on the host can read.
- Kept nuclei's false negatives visible: it did not flag the SRI gap, the
  seeded-password policy failure, or the bundle-inlined secret.
- Mutation-tested the new VULN-28 check three ways (compose guard, env binding,
  fails-closed guard). The first version passed when the fix was deleted because
  it matched a fallback line; tightened to require the literal binding.

## Caught in my own instrument
- While adding the VULN-28/29 rows I replaced the scorecard's tail and **deleted
  the `--strict` exit block** with it. The gate then printed `open=2` and exited
  **0** — a green light over two open findings, which is the exact failure mode
  this review has been criticising in other people's CI. Restored, and verified
  both branches by observation: report mode `exit=0`, `--strict` with two open
  `exit=1`.

## Wave 2 — the first active (attack) scans
- Ran ZAP's **active** rule set (not just baseline) against `portal` and
  `ticket-masala` through the container's Automation Framework. Result: **0 High**;
  no SQL injection, XSS, command injection, SSTI, traversal, XXE or open redirect on
  the reachable surface. Portal 6 URLs / 2 Medium, ticket-masala 10 URLs / 5 Medium,
  all previously triaged (CSP `unsafe-inline`, SRI, cross-domain JS).
- Two re-raised alerts tested and dismissed: `Bypassing 403` on `/assets%20/` is the
  SPA `try_files` fallback; `Insecure HTTP Method — DELETE` is the citizen logout
  (204, clears a cookie).
- **Authenticated active scan did not work** and is recorded as a gap, not a pass:
  a `replacer` job cannot add a `Cookie` header the spider never sends, and a
  form-auth context with a `{%token%}` antiforgery placeholder still stopped at the
  login wall (10 URLs, all unauthenticated).
- Three driver failures before a working run: `zap-full-scan.py` never writes its
  report on this host (dies at `pre_exit`); absolute report paths double up to
  `/zap/wrk/zap/wrk/…`; `zap-baseline.py` with a *relative* name writes fine.
- Added `just dast-active` / `dast-active-portal` and `dast/active-scan.md`.
- Side effect recorded: concurrent ZAP scans OOM-killed `llama` (exit 137); restarted.

## Next
- VULN-01 still needs the key revoked and history rewritten (owner decision).
- VULN-29 needs the scrape-token design.
- Nothing is committed: 53 paths in the meta-repo, five dirty submodules.
