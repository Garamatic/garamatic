# Worksheet: agent delegation — who the agent is acting for

## Session
date: 2026-12-13
branch: main
services: ticket-masala, agentic-service, meta-repo (demo config, security-review)

## Done

Closed the last Critical in the AI track (AI-03, confused deputy) and two
findings found while building it.

- **VULN-50 / AI-03 (Critical) — tool calls carry the staff member.**
  `ApiKeyAuthenticationHandler` used to mint a fixed principal
  (`NameIdentifier = "system"`, role `System`) for every valid key, so every
  caller of the agent shared one identity. Now:
  - `Security/AgentDelegationService.cs` mints and verifies
    `v1.<b64url(agent|subject|roles|expiry)>.<b64url(hmac)>`, HMAC-SHA256, 15
    minutes, kind carried inside the payload so a reset token cannot be replayed
    as a delegation.
  - `AgentProxyController` mints one token per request and sends it as
    `X-Agent-Delegation`; `ChatStream` and `DeleteThread` also gained
    `[ValidateAntiForgeryToken]` and the view now sends the token.
  - The key alone is a **`Service`** principal, allowed exactly one operation:
    `GET /api/v1/work-items/{id}/notification-recipient`, which returns a
    projection (id, customer email/name, title). It is refused for list, the full
    work item, create, update, delete and resolve. An invalid or expired token is a hard 401, never a downgrade to
    `Service`.
  - `WorkItemsController`: five actions now carry
    `[Authorize(Roles = "Admin,Employee")]`.
  - agentic-service: `delegation.py` holds the token in a `ContextVar`; both
    chat handlers bind it from the request; `TicketClient` forwards it through an
    httpx request event hook so retries carry it too, without touching any of the
    14 tool signatures.
- **VULN-51 (Medium) — login page rate limit.** Page loads and login attempts
  shared one partition, so ordinary browsing burned the attempt budget and
  locked real users out. `LoginRateLimitPolicy` splits the partition keys
  (`address:METHOD`) and gives page loads `PermitLimit × 20` while attempts keep
  the strict cap.
- **T-69 — health probe.** 401/403 from ticket-masala now count as "connected"
  (reachable, refusing) rather than an error; only 5xx and network failures are
  errors.

## Decisions

- **Staff only.** The proxy stays `[Authorize(Roles = "Admin,Employee")]`. A
  citizen-facing agent over portal sessions is a product decision, not a security
  fix, and would need the magic-link session in the delegation model.
- **ticket-masala is the sole issuer.** The alternative, an OAuth2 token exchange,
  is defensible on paper and three days of work for a single-tenant demo.
- **Key-only callers get `Service`, not nothing.** The background event consumer
  genuinely needs to read one ticket to compose a notification; refusing outright
  would have broken delivery. So the scope is one endpoint, read-only, by id.
- **Name `Service`, not `system`.** The old string was the defect; keeping it
  would have made the fix invisible to `grep` and to a reader.

## Next

- **AI-04 (Medium)** is now unblocked — the subject exists. Bind `thread_id` to
  it in `thread_store.py`, and key the agent cache by subject too, otherwise one
  caller can resume another's cached run.
- **VULN-01 (High)** still needs owner action: revoke the OpenAI key, then the
  rehearsed rewrite.
- Token is not single-use; replay within 15 minutes is possible by someone who
  can already read the header. Accepted, recorded as a residual.
