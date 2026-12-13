# Worksheet: AI / agentic risk audit (course module 3)

## Session
date: 2026-11-30
branch: main (working tree dirty — nothing committed)
services: ticket-masala, agentic-service

## Done
- Audited every model boundary per the supplied audit brief: ingress
  (ticket prose, comments, IMAP email, project descriptions, chat), model
  (LangGraph tool binding, `summarize`/`roadmap` operations), egress
  (tool execution, markdown → DOM).
- Wrote `security-review/ai-agentic-findings.md`: 9 findings (AI-01…AI-09),
  OWASP LLM/ASI + STRIDE mapping, weak-vs-strong remediation, ordered fix list.
- Wrote `security-review/proofs/ai_scorecard.sh` — 9 deterministic rows, one per
  finding, offline. Baseline `open=9 closed=0 skipped=0`.
- Wrote `security-review/proofs/ai_self_approval.py` — drives the **real**
  registry, `request_human_approval`, `approve_request`, `ApprovalStore` and
  `with_approval`: a €5000 action clears a €500 gate with no human, and a €600
  grant authorises €5 000 000.
- Wrote and verified `security-review/proofs/test_ai_real_path.py` — drives the
  real `LangGraphAdapter`, `resolve_ticket` handler, `GaramaticService`, and
  `ApprovalStore(":memory:")` with an `AsyncMock` ticket port (`just sec-proofs`:
  11 passed in 2.29s).
- Captured `security-review/proofs/AI-RESULTS.md` verbatim, incl. node execution
  of the shipped `marked` bundle proving `sanitize: true` is a no-op.
- Wired it in: `security-review/README.md` §6, `findings-register.md` header,
  `just ai-sec`, `just ai-sec-strict`, `just ai-sec-approval`.

Files changed:
- `security-review/ai-agentic-findings.md` (new)
- `security-review/proofs/ai_scorecard.sh` (new, executable)
- `security-review/proofs/ai_self_approval.py` (new)
- `security-review/proofs/test_ai_real_path.py` (new)
- `security-review/proofs/AI-RESULTS.md` (new)
- `security-review/README.md`, `security-review/findings-register.md` (cross-refs)
- `justfile` (+3 recipes)

## Decisions
- **Separate AI-xx chapter, not new VULN rows.** VULN ids are stable and the
  scorecard is 1:1 with them; appending would break both. Cross-referenced
  instead.
- **Prove the mechanism, skip the theatre.** The stack was down (no docker
  daemon) and no LLM key existed, so instead of staging a fake injection
  transcript I executed the real approval handlers — AI-02 needs no model to be
  demonstrated — and marked the model-compliance hop of AI-01 as unproven in
  `AI-RESULTS.md` §5.
- **Per-finding CVSS, non-additive.** AI-02 scores 8.6 (corrected from 8.5 on
  pass 2 via FIRST.org CVSS v3.1 formula) on unauthorised financial mutation
  alone; its Critical character comes from AI-03/AI-06 supplying reachability.
  Said so in the chapter rather than inflating the vector.
- **Second pass (2026-11-30):** Found a third bypass in AI-02
  (`create_invoice`, `post_invoice`, `register_payment`, `send_email` have
  `approval_threshold=None`, proven in `ai_self_approval.py` step 5), a
  `ticket-masala` sibling IDOR in `ProjectsController.GenerateAiRoadmap`
  (no ownership check for `Customer` role, added to AI-03), caller-chosen
  `ChatRequest.model` override + per-turn duplicate `SystemMessage` accumulation
  + un-rate-limited `ProjectsApiController.GenerateRoadmap` (AI-07), MCP
  resources/prompts + `CORS_ORIGINS: "*"` + exposed `llama` port `11434` (AI-06),
  SSE raw exception leak in `/agent/chat/stream` (AI-09), and fixed AI-02/AI-06
  severity drift between `ai_scorecard.sh` and `ai-agentic-findings.md`.
- Denylist kept as evidence, not as a control: the scorecard models the exact
  C# predicate and shows four passing payloads plus one false positive.
- Not fixed any code. This is a review deliverable; remediation order is §5 of
  the chapter, and `just ai-sec-strict` is the gate for "done".

## Next
- Nothing committed. Decide whether to commit `security-review/` (untracked) and
  the `justfile` recipes — `justfile` also carries earlier uncommitted sec
  recipes from the module 2 pass.
- AI-02 requires both removing `approve_request` from the model's tool set AND
  gating `create_invoice`, `post_invoice`, `register_payment`, and `send_email`
  (with action+amount binding) — removing `approve_request` alone leaves the
  ungated invoice/payment tools open. Worth doing before the next demo.
- Live PoC still owed for the todo's original ask (transcript against
  `POST /agent/chat`): needs `make up` + an LLM credential or the local llama
  model. Then re-run `just ai-sec`.
- `AI:Operations` templates are unconfigured in every appsettings file, so the
  generic "You are a helpful assistant." fallback is what runs. Wiring real
  templates is not a security fix but it is a prerequisite for a tool-free
  JSON-schema extraction step (AI-05's strong remediation).
