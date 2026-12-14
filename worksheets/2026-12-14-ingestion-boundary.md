# Worksheet: the ingestion boundary, and a harness that had not started

## Session
date: 2026-12-14
branch: main
services: ticket-masala (GatekeeperApi, PortalsApi-not-touched), portal, demo (compose, rabbitmq grants, docs), integration-tests (harness), security-review tooling

## Done

- **VULN-73 (High)** — `portal/nginx.conf` proxied `/api/` to the gatekeeper and injected
  `X-Api-Key`, so an anonymous `POST :8093/api/ingest` published any event the caller named and
  mailing-service delivered `payment.received` to the address in the payload. Removed the proxy
  and the key (`NGINX_ENVSUBST_FILTER` is now `^PORTAL_SECRET$`), added `location ^~ /api/` →
  404 so the SPA fallback cannot answer a refused path with `index.html`, updated
  `demo/docs/DEMO-FLOW.md` to post on `:8086` with the machine key.
- **VULN-74 (Medium)** — the ingestion endpoint republished any `event_type`. Added
  `Gatekeeper:AllowedEventTypes` (absent = intake contract, present-but-empty = refuse all),
  gated the legacy `template`+`data` path on `ticket.created`, widened the demo and integration
  profiles explicitly, and narrowed the gatekeeper's broker topic permission to the exact
  alternation of that list.
- **VULN-75 (Medium)** — the integration harness could not start: `odoo` healthcheck used
  `wget` (absent from `odoo:17`), and `ticket-masala`/`gatekeeper-api` had a broker host and no
  credentials. Both fixed; the suite ran for the first time in this review.
- **VULN-76 (Medium, OPEN)** — 13 of 125 assertions encode pre-hardening behaviour (shared key
  no longer reads tickets, antiforgery now required, agentic needs a delegated subject). Left
  open deliberately: the fix is to teach the harness the current contracts, not to relax
  assertions.
- **VULN-77 (Medium)** — `odoo-bridge`'s grant omitted `event_exchange.dlx`, which a queue
  declaration needs write on, so a **cold** broker left the worker dead and `make up` failed.
  Added the dead-letter and retry exchanges to its write pattern.

New files: `bin/check-ingestion-boundary.py`, `bin/check-integration-harness.py`,
`security-review/proofs/ingestion_boundary.sh`, `security-review/proofs/mutation-vuln-73-74.sh`,
`security-review/proofs/mutation-vuln-75.sh`.

## Decisions

- The demo and integration profiles **declare** a wider accepted set rather than the code
  defaulting wide: this stack has no payment provider or ERP producing events, so `demo/seeding`
  stands in for them, and the breadth belongs in configuration where a reviewer can see it.
- VULN-76 is registered as open rather than fixed by editing test expectations. A green suite
  that asserts the pre-hardening behaviour is worse than a red one.
- `bin/risk-matrix.py` now reads its expected totals from the register's totals line instead of
  a hardcoded dict; the literal had drifted twice and demanded a hand edit per wave.

## Next

- **Update the harness to the hardened contracts** (VULN-76): mint a delegated identity for the
  agentic/ticket API assertions, send antiforgery tokens on the update step, and re-derive the
  three endpoint-shape assertions. This is the only open finding besides VULN-01.
- **VULN-01** still needs the owner: revoke the OpenAI key, then `just sec-rewrite-plan`.
- Standing partials: T-22 (DPA), T-40 (deploy a scanner), T-07 (inherent), T-72 (per-service
  broker accounts are done; the ingestion relay is now bounded by the declared contract).

## Blocker

None. The demo stack was taken down to run the integration suite (the two cannot coexist — they
publish the same ports) and is back up: `make up` exit 0, 27 containers, none unhealthy.
