# Worksheet: identity and audit in the agent, and a budget for everything

## Session
date: 2026-12-14
branch: main
services: agentic-service, ticket-masala

## Done

Three findings closed, all in the theme that was left after AI-04: each control
asked the *request* who it was instead of asking the *issuer*.

- **VULN-52 (T-06, Medium 4.3) — an approval was signed with the caller's
  name.** `api_approve` read the approver from `X-Approver-Id` and defaulted to
  `api-operator`; any key holder could attribute a decision to anybody. Approve
  and reject now take the actor from `_current_subject(rid)` and answer `403`
  without one. `approval.py` gained `rejected_by` / `rejected_at` (in-place
  `ALTER TABLE`) and a `get(approval_id)` reader. `X-Approver-Id` is gone.
- **VULN-53 (T-14, Medium 4.3) — successful tool calls left no trace, and the
  existing hook was dead code.** `SafeToolNode` overrode `_run_one(call, config)`;
  the installed LangGraph calls `_arun_one(call, input_type, tool_runtime)` on the
  async path, so malformed-call protection had never run. Both hooks are now
  overridden against the real signature and emit `agent.tool_call` with subject,
  thread, tool, argument *names* (never values), outcome and duration. A test
  asserts the override signature matches the installed `ToolNode`.
- **VULN-54 (T-41, Medium 5.3) — 39 `[HttpPost]` actions had no budget.** New
  `Infrastructure/RateLimiting/GlobalRateLimitPolicy.cs` (`user:<id>` or
  `ip:<addr>`) wired as `options.GlobalLimiter`; the two named limiters that were
  registered and never applied (`api`, `general`) are deleted. `appsettings.Testing.json`
  no longer configures `RateLimit:Api`. 6 tests, including a no-dead-named-limiter
  invariant.
- **Docs truth restored.** The register table was missing seven rows (VULN-46–49,
  VULN-52–54) while the scorecard had rows for all of them, and its prose count had
  drifted. New `bin/check-findings-register.py` checks five ways (scorecard ↔ table
  ↔ detail sections, severity agreement, stated count) and runs inside `just sec`.
  Four mutations flip it.
- Docs synced: threat model T-06/T-14/T-41 → Fixed (**60 fixed, 5 partial, 3 open,
  1 N/A**), risk matrix, register (table rows + three detail sections), report
  §3/§5.2/§6.14/§9, README counts, `proofs/RUNTIME.md` §22.

## Decisions

- **`_current_subject` is the one place a person is decided**, for threads and for
  approvals. A new endpoint that needs an actor reuses it rather than reading a
  header, which is what made VULN-52 possible.
- **The audit line records argument names, not values.** Values carry customer
  data; the reconstruction path is "log → ticket", not "log → everything".
- **A global partition, not a per-endpoint attribute.** Forgetting a decorator is
  how T-41 stayed true for five waves; a default that throttles is worse than an
  annotation that does not.
- **The shared key stays a `Service` principal.** Narrowing it was decided in
  VULN-50; this wave did not widen it back for approvals, which is why a key-only
  approval is refused rather than attributed to `system`.

## Next

- **VULN-01** — owner: revoke the OpenAI key, then the rehearsed rewrite
  (`just sec-rewrite-plan`).
- **T-40 residual** — malware scanning needs a scanner deployed, not code written.
- **`ForwardedHeaders:KnownProxies`** — until the tunnel proxy is named, the global
  budget partitions by proxy address, so per-caller limits are per-tunnel.
- T-38 (stored XSS, `'unsafe-inline'` CSP) and T-13 (digest pinning) remain
  Partial by design; both are recorded with their residual.
