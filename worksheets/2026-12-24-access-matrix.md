# Worksheet: access-control matrix (VULN-82)

## Session
date: 2026-12-24
branch: fix/access-matrix in both repos, on top of the VULN-81 fix (PR #2)
services: ticket-masala, meta-repo review documents

## Done
- `access-matrix.tsv` declares who may call each of 164 actions; `AccessMatrixTests` compares
  it with the running app. A new or changed route fails until it is declared.
- Read all 80 actions open to customers or anonymous visitors. Fixed what that found; see
  VULN-82 in the register.
- The integration suite failed on `main` since 69a1113: the test stack lacked
  `ODOO_BRIDGE_API_KEY`, so the bridge answered 503. Added to both services.

## Decisions
- Matrix access is computed from endpoint metadata and the real policies, not by calling
  every action, because many of them write or delete.

## Next
- Owner decision: should customers choose a project's manager and stakeholders?
- The same matrix for agentic-service, gatekeeper, mailing-service and odoo-integration.
- Clean up any ticket whose owner a customer edit has already blanked (`CustomerId = ''`).
