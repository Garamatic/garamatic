# Worksheet: detection rules, and two gates that accepted malformed input

## Session
date: 2026-12-14
branch: main
services: none changed in application code; monitoring/, bin/, security-review/

## Done

- **VULN-58 / T-70 (Medium, closed)** — `monitoring/prometheus/prometheus.yml` had
  no `rule_files`, so none of the review's recommended alerts had ever been
  evaluated. Added `monitoring/prometheus/alerts.yml` (7 rules), wired
  `rule_files:` plus a read-only mount in `demo/docker-compose.yml`, and
  `monitoring/prometheus/alerts.test.yml` (10 promtool cases, 3 negative).
  `bin/check-alert-rules.sh` + `just sec-alerts`, and a scorecard row that
  delegates to it. Live: `/api/v1/rules` shows 7 rules all `health=ok`; 40
  unauthenticated requests fired `AuthenticationFailureSpike` (value 36.16).
- **VULN-17 hardening** — `bin/pin-images.py --check` accepted
  `ref@sha256:A@sha256:A` because its regex was end-anchored. Now requires exactly
  one digest; the three doubled references were deduped.
- Report: §6.18 (detection), T-70 rows in §3.4 and the risk table, corrected
  summary counts, corrected known-weakness rows, and a rewritten §11 conclusion
  that still listed six already-fixed items as outstanding.

## Decisions

- **Rules without a receiver are still worth shipping**, because Prometheus
  evaluates them and exposes them (`/api/v1/alerts`, `ALERTS`), so the detection
  is testable — but the register says plainly that nothing pages a human. Adding an
  Alertmanager with a placeholder receiver would have been the decorative option.
- **`promtool test rules` is the gate, not `promtool check rules`.** Parsing proves
  syntax; only a test proves an expression can fire and can stay quiet.
- The scorecard row **delegates** to the checker instead of grepping for
  `rule_files`, so a rule that stops firing cannot leave the row green.

## Next

- Where alerts are delivered is a deployment decision: an Alertmanager receiver
  (webhook, email, or an on-call tool) has to be named by whoever runs this.
- T-40's residual (malware scanning) needs a scanner deployed, not code.
- `ForwardedHeaders:KnownProxies` still needs the tunnel proxy named before rate
  limit partitions are per-caller.
- VULN-01 remains the only open finding: revoke the key, then
  `just sec-rewrite-plan`.
