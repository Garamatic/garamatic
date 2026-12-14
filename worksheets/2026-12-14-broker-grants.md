# Worksheet: the broker as an authorisation boundary

## Session
date: 2026-12-14
branch: main
services: demo (compose), rabbitmq, ticket-masala, gatekeeper-api, mailing-service,
odoo-integration, agentic-service, heartbeat-monitor

## Done

- Closed **VULN-72** (High) — every service authenticated to RabbitMQ as `garamatic`, so
  any holder of that one credential could publish `email.send` (arbitrary mail from the
  transactional sender) or forge `event.invoice.create_requested` (a posted invoice).
- `demo/rabbitmq/init-permissions.sh`: one account per service, `configure`/`write`/`read`
  plus **topic permissions** pinning publish keys per exchange; the seeder gets the
  `monitoring` tag and deny-all; the broker executes the script on boot.
- Seven new generated passwords in `scripts/ensure-secrets.sh`; compose hands each service
  its own; `.env.example` documents it.
- `bin/check-broker-grants.py` (offline gate) + `security-review/proofs/broker_grants_live.sh`
  (live proof) + scorecard row `VULN-72`.
- T-72 moved Partial → Fixed; register 72 findings (1 open, 71 closed); threats 80
  (74 fixed, 4 partial, 1 open, 1 N/A); report §6.25 + PDF.

## Decisions

- Single vhost with per-service permissions, not per-service vhosts: cross-vhost flows need
  shovels, and the authority question is about routing keys, which topic permissions answer.
- The agentic trio shares one account (one Python codebase, three containers).
- The gatekeeper keeps `^event\.(ticket|invoice|payment)\..*$` because it is an ingestion
  relay that maps an arbitrary `eventType` onto `event.{type}`. Recorded as residual: it can
  still forge those three namespaces, and can no longer touch mail.

## Next

- VULN-01 remains the only open finding (revoke the OpenAI key, then `just sec-rewrite-plan`).
- Partials left: T-22 (DPA), T-40 (deploy a scanner), T-31 (name the tunnel proxy), T-07
  (inherent). T-72's gatekeeper depth needs a fixed ingestion contract per template.
