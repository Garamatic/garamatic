# Worksheet: gatekeeper ingestion contract (VULN-84)

## Session
date: 2026-12-24
branch: fix/gatekeeper-resolved-contract (both repos, on top of PR #4)
services: ticket-masala (GatekeeperApi), meta-repo review documents

## Done
- Default ingestion contract is `ticket.created` only; `ticket.resolved` needs an explicit opt-in.
- New `GatekeeperApi.Tests` drives the real handler with a recording publisher; added to the
  solution and to `bin/unit-tests.sh`.
- Boundary and broker-grant checks expect the narrower default.

## Decisions
- Kept explicit opt-in for the demo and test stacks, which allow wider event types for seeding.

## Next
- Owner: the demo and integration stacks allow `email.send`, `invoice.created`, etc.; keep them
  off public hosts or give the seeder its own credential.
- Owner: if an intake partner needs `ticket.resolved`, consider an amount cap or approval in
  the bridge.
