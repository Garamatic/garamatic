# Worksheet: thread ownership (AI-04)

## Session
date: 2026-12-14
branch: main
services: agentic-service, ticket-masala

## Done

Closed the last open AI finding. AI-04 was blocked on AI-03 for a real reason: a
conversation cannot belong to a person until the system knows who is talking.

- **`GET /api/v1/agent/identity`** (ticket-masala, new
  `AgentIdentityController`) — the issuer answers "who is this delegation token
  for?". Staff token only: the shared key alone is a `Service` principal and gets
  403, so it can never be exchanged for an identity.
- **`delegation.py`** — `scoped_thread_id` / `client_thread_id` /
  `validate_thread_id`, plus `resolve_subject()`, which asks the issuer once per
  token (bounded cache) because this service holds no signing key.
- **`thread_store.py`** — `owner` and `client_thread_id` columns with an in-place
  `ALTER TABLE` migration; `list_threads(owner=…)` filters; owner is immutable on
  conflict, so a write cannot claim an existing thread; legacy unowned rows are
  visible to nobody.
- **`api.py`** — chat, chat/stream, list, get and delete all resolve the subject
  and refuse a caller without one (`403`); the scoped key namespaces the
  LangGraph checkpoint, the agent cache and the metadata row; a client id
  containing `:` is refused (`400`); a cross-subject read is `404`, not `403`.
- **`get_messages`** no longer raises when a thread has metadata but no
  checkpoint (an aborted stream is a real state, not a 500).
- Tests: `agentic-service/tests/test_thread_ownership.py` (15),
  `TicketMasala.Tests/Security/AgentIdentityEndpointTests.cs` (4).
- Scorecard row AI-04 rewritten (it was a coarse `absent` grep) and
  mutation-tested three ways; docs synced (register, threat model T-09 → Fixed,
  risk matrix 57/7/4/1, report §3/§4/§5/§6.13, README, AI-RESULTS §8).

## Decisions

- **404 for another subject's thread, not 403.** A 403 would confirm that a
  conversation exists under that name; the scoped key already makes it
  unreachable, so there is nothing to gain by being specific.
- **Refuse a key-only caller instead of listing nothing.** A `Service` caller
  has no conversations; an empty list would look like a working feature.
- **Old rows stay unowned.** A pre-AI-04 thread belongs to nobody rather than to
  whoever asks first. Losing demo history is cheaper than a silent takeover.
- **The client keeps its own thread id.** The prefix is added server-side and
  stripped on the way out, so the UI is unchanged and the namespace is still
  unforgeable.

## Next

- Live proof: rebuild `agentic-service` and `ticket-masala`, run
  `proofs/agent_delegation_e2e.sh` — the chat must still answer through the
  proxy now that a subject is mandatory.
- Not attempted: two subjects racing on the same client id under concurrency.
- Still owner-blocked: VULN-01 (revoke the key, then the prepared rewrite);
  T-40's malware-scanning residual; naming the tunnel proxy in
  `ForwardedHeaders:KnownProxies`.
