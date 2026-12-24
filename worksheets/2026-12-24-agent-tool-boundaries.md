# Worksheet: agent tool boundaries (VULN-83)

## Session
date: 2026-12-24
branch: fix/agent-tool-boundaries in both repos; meta-repo branch sits on top of PR #3
services: agentic-service, meta-repo review documents

## Done
- Identifiers and amounts are validated before the approval step; email grants are bound to
  the exact message; `GET /approvals/{id}` shows the approver what they decide on; the
  invoice lookup needs a staff identity. Tests: `tests/test_tool_boundaries.py`.

## Decisions
- Payment splitting, four-eyes approval and an approval screen are policy or product choices,
  so they are recorded as residuals in VULN-83 rather than changed.

## Next
- Owner decisions listed under VULN-83.
- Not run: a live model or a live Odoo against the fixed tools; the integration suite.
- Remaining services for the same review: gatekeeper, mailing-service, odoo-integration.
