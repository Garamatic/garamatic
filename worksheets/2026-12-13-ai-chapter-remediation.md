# Worksheet: AI chapter remediation

## Session
date: 2026-12-13
branch: main
services: ticket-masala (views, AI, enrichment, portal API), agentic-service (verification only)

## Done

The security register was at `open=1` (VULN-01, owner-blocked), so this wave took
the second scorecard — the AI/agentic chapter — which was at **4 open, 5 skipped**.
The skips were the real problem: they said "baseline indicator changed;
remediation not verified", which cannot distinguish *fixed* from *moved*.

- `security-review/proofs/ai_scorecard.sh` — added a `close()` reporter and
  replaced five baseline-indicator rows with **positive** checks that fail when
  the defect returns. Result: `open=3 closed=6 skipped=0`.
- **AI-01 (High, closed)** — three model-output sinks (ticket summary, project
  roadmap, agent chat) now render through `wwwroot/js/ai-render.js`
  (`marked` → DOMPurify allowlist, escaped-text fallback). DOMPurify 3.5.1 is
  vendored with its licence; the chat page's unversioned CDN `marked` is gone.
  The old chat "sanitizer" was a blocklist that `<iframe srcdoc>` and an
  entity-encoded `javascript:` href walked straight past.
- **AI-05 (High, closed)** — the five-literal injection denylist is removed from
  both adapters. New `AI/UntrustedContent.cs` frames captured text in
  `<untrusted_ticket_data>`, strips the delimiters from the payload, and states
  in the system prompt that the block is data. No claim that injection is
  prevented: T-07 stays Partial.
- **AI-08 (Medium → Low, closed)** — prose-derived priority is capped at the
  Medium band and written through `SetPriorityScore` (the direct field write also
  bypassed the entity's 0–100 invariant).
- **VULN-43 (Medium, new, closed)** — `PortalSubmissionViewModel.PriorityScore`
  was bound and `Submit` filed the ticket with it, so a crafted POST set its own
  priority while the form never sent one. Field unbound; the controller uses
  `DefaultPortalPriorityScore = 5`.
- **AI-02 / AI-06 / AI-09** — verified remediated by earlier waves and converted
  to positive checks.
- **AI-04 → Medium, AI-07 → Low** — rescoped to what is actually still true.

Files changed: `Views/{Ticket/Detail,Projects/Details,Home/AgentChat}.cshtml`,
`Views/Shared/_Layout.cshtml`, `AI/{UntrustedContent.cs,OpenAiService.cs,OpenAIGenerationAdapter.cs}`,
`Engine/Enrichment/EnrichmentBackgroundService.cs`,
`Controllers/PortalsApiController.cs`, `ViewModels/Portal/PortalSubmissionViewModel.cs`,
`wwwroot/js/ai-render.js`, `wwwroot/lib/dompurify/{purify.min.js,LICENSE}`,
`Tests/Security/UntrustedContentTests.cs`, `security-review/**`, `bin/risk-matrix.py`.

## Decisions

- **Vendor DOMPurify rather than render as text.** The findings doc recommended
  `textContent` as the strong fix because no sanitizer was shipped. Once one is
  vendored, markdown output keeps its formatting and the fix is uniform across
  three sinks. Both are defensible; this one avoids throwing away the UI.
- **Remove the denylist instead of tightening it.** A filter that rejects
  "please disregard the earlier invoice" and passes a zero-width space is worse
  than no filter: it invites the belief that the input is handled.
- **File the portal priority as VULN-43, not as part of AI-08.** Same field,
  different channel; closing one would not have closed the other.
- **AI-03 stays open.** Closing it needs per-caller delegation the backend does
  not have; a half-built one would read as fixed and leak.

## Next

- AI-03: carry a subject from `AgentProxyController` into the agent, and mint a
  scoped credential in ticket-masala instead of one `System`-role key.
- AI-04: thread ownership, blocked on AI-03.
- AI-07: rate-limit `/Ticket/Summary` and `/Projects/GenerateAiRoadmap`; the
  policy infrastructure exists (`login`, `ExternalSubmission`).
- VULN-01 still needs the owner: revoke the OpenAI key, then the rehearsed
  `git filter-repo`.
- Nothing is committed.
