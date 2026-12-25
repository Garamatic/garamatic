# Worksheet: acerpepe deployment and Desgoffe strategy fix

## Session
date: 2026-12-24 → 2026-12-25
branch: dev (via PRs #6–#24)
services: ticket-masala (config), odoo-integration (test fake), deploy scripts

## Done
- Promoted the security fixes (VULN-16, 81–84) dev → test → acc → main; full CI incl. integration green.
- Deployed the core stack on acerpepe at `~/apps/garamatic/current` with `~/apps/garamatic/compose.override.yml`
  (Production, loopback ports, Caddy on Tailscale :8082 ticket-masala, :8083 portal).
- Added `scripts/redeploy-acerpepe.sh`; AGENTS.md deployment section rewritten (PR #9).
- Fixed Desgoffe tenant config (`demo/tenants/desgoffe/config/masala_domains.yaml`): ranking `CitizenPriority` → `WSJF`,
  estimating `ComplexityScoring` → `CategoryLookup`. Startup now logs "strategies validated".
- Redeploy script: build and `up -d --force-recreate` are separate (combined, compose skipped recreation).
- odoo-integration `cfb4d32`: FakeOdooInvoiceService uses Interlocked ids + ConcurrentDictionary (flaky
  `Different_tickets_still_run_in_parallel` on main run 51691858700).
- Verified: login 200, portal 200, register 404; 22 tickets / 22 distinct after re-seed (no duplicates).

## Decisions
- Did not use the shared `register-project` hook: it would deploy this meta-repo as a static site.
- Omitted Odoo/Postgres, llama + agentic-service, observability on acerpepe (3.7 GB RAM).
- RabbitMQ in prod override: default command, 1 GiB / 1.5 CPU (0.5 CPU made boot and health checks time out).

## Next
- liedelpi offline in Tailscale (last seen 3 days); deploy when back.
- Revoke the OpenAI key (VULN-01).
- Owner decisions: approval policy (per-call €500 split, self-approval, approval UI), gatekeeper event lists,
  Odoo bridge amount cap.
- Manual browser pass of ticket forms; one real AI chat (not deployed on acerpepe).
