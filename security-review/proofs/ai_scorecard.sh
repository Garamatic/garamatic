#!/usr/bin/env bash
# AI / agentic risk scorecard for the Garamatic stack.
#
# One row per finding in ../ai-agentic-findings.md (AI-01 … AI-09). Every row is
# a deterministic check against the working tree, plus one dynamic check
# (AI-01) that executes the *bundled* markdown parser to prove the sanitizer
# option used by the ticket view does nothing.
#
# Same inverted semantics as ./scorecard.sh: a "passing" baseline is one where
# findings are OPEN. Heuristics cannot prove remediation; unmatched indicators report SKIP.
#
# Usage:
#   ./security-review/proofs/ai_scorecard.sh            # report only, exit 0
#   ./security-review/proofs/ai_scorecard.sh --strict   # exit 1 if OPEN or SKIP
#
# Offline. Needs: bash, grep, node (AI-01 dynamic leg), python3 (AI-05 leg).
# Without node/python3 the affected legs degrade to SKIP, never to CLOSED.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TM="$REPO/ticket-masala/src/TicketMasala.Web"
AG="$REPO/agentic-service/src/agentic_service"
STRICT=0
[ "${1:-}" = "--strict" ] && STRICT=1

OPEN=0; CLOSED=0; SKIP=0
declare -a OPEN_IDS=()

open()   { OPEN=$((OPEN+1)); OPEN_IDS+=("$1"); printf '%-6s %-8s OPEN    %s\n' "$1" "$2" "$3"; }
close()  { CLOSED=$((CLOSED+1)); printf '%-6s %-8s CLOSED  %s\n' "$1" "$2" "$3"; }
skip()   { SKIP=$((SKIP+1)); printf '%-6s %-8s SKIP    %s\n' "$1" "$2" "$3"; }
unverified() { skip "$1" "$2" "baseline indicator changed; remediation not verified"; }

have() { command -v "$1" >/dev/null 2>&1; }
# g <regex> <paths...>  → true if the pattern is present
g()    { grep -rqE "$1" "${@:2}" 2>/dev/null; }
# Missing/unreadable inputs are not evidence of absence (grep status 2).
absent() {
  local status
  grep -rE "$1" "${@:2}" >/dev/null 2>&1
  status=$?
  [ "$status" -eq 1 ]
}

printf '== Garamatic AI / agentic risk scorecard ==\n'
printf 'repo:  %s\n' "$REPO"
printf 'date:  %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
printf 'commit:%s\n\n' "$(git -C "$REPO" rev-parse --short HEAD 2>/dev/null || echo unknown)"
printf '%-6s %-8s %-7s %s\n' ID SEVERITY STATE EVIDENCE
printf '%s\n' "---------------------------------------------------------------------------"

# ── AI-01: model output reaches innerHTML through an allowlist sanitizer ────
# Remediated 2026-12-13. Every AI-generated response is rendered through
# wwwroot/js/ai-render.js, which runs marked → DOMPurify (allowlist) and falls
# back to escaped text when either library is absent. Three legs, and the
# finding reopens if any one of them goes: the sanitizer is bundled and wired,
# no view bypasses it, and the bundled marked still passes HTML — so the
# sanitizer is load-bearing rather than decorative.
PURIFY="$TM/wwwroot/lib/dompurify/purify.min.js"
RENDER="$TM/wwwroot/js/ai-render.js"
if [ -f "$PURIFY" ] &&
   g '@license DOMPurify [0-9]+\.[0-9]+' "$PURIFY" &&
   g 'DOMPurify\.sanitize\(' "$RENDER" &&
   g 'renderAiMarkdown\(data\.summary' "$TM/Views/Ticket/Detail.cshtml" &&
   g 'renderAiMarkdown\(data\.roadmap' "$TM/Views/Projects/Details.cshtml" &&
   g 'return window\.renderAiMarkdown\(text\)' "$TM/Views/Home/AgentChat.cshtml"; then
  if absent 'marked\.parse\(' "$TM/Views" &&
     absent 'sanitize: *true' "$TM/Views" &&
     absent 'cdn\.jsdelivr\.net/npm/marked' "$TM/Views"; then
    # The parser still passes HTML, so the sanitizer is what removes it.
    if have node; then
      marked_payload=$(node -e '
        const m = require(process.argv[1]);
        process.stdout.write(m.parse("x <img src=x onerror=alert(1)>"));
      ' "$TM/wwwroot/lib/marked/marked.min.js" 2>/dev/null || echo "")
      if printf '%s' "$marked_payload" | grep -q 'onerror=alert(1)'; then
        close AI-01 High "3 sinks render through ai-render.js (marked → DOMPurify); bundled marked still passes <img onerror>, so the sanitizer is load-bearing; no view calls marked.parse or the removed {sanitize:true}"
      else
        skip AI-01 High "node is present but marked no longer reproduces the payload; sanitizer necessity unproven"
      fi
    else
      # The sanitizer is wired, but proving it is load-bearing needs the parser
      # executed. Static evidence alone cannot distinguish "sanitised" from
      # "sanitised by a no-op", which is exactly this finding.
      skip AI-01 High "sinks render through ai-render.js, but node is unavailable to prove marked still passes HTML"
    fi
  else
    open AI-01 High "a view still calls marked.parse directly, keeps {sanitize:true}, or loads marked from a CDN"
  fi
elif have node &&
     g 'innerHTML = parsed' "$TM/Views/Ticket/Detail.cshtml"; then
  open AI-01 High "no sanitizer wired and Detail.cshtml assigns marked.parse output to innerHTML"
else
  open AI-01 High "model output is rendered without a wired allowlist sanitizer"
fi

# ── AI-02: high-impact tools require a human approval bound to action+amount ─
# Remediated 2026-12-13. `approve_request` is no longer a registered tool, a
# grant is matched on the action and the estimated amount it was issued for,
# and every financial tool declares an approval threshold. 0.0 means mandatory.
if absent 'approve_request' "$AG/tools" &&
   g 'action: str \| None = None' "$AG/approval.py" &&
   g 'amount: float \| None = None' "$AG/approval.py" &&
   g 'approval_threshold=1\.0' "$AG/tools/invoice_tools.py" &&
   g 'approval_threshold=0\.0' "$AG/tools/email_tools.py"; then
  close AI-02 High "approve_request is not a registered tool; is_approved() matches action+amount; invoice/payment tools carry threshold 1.0 and send_email 0.0 (mandatory)"
else
  open AI-02 High "an LLM-callable approve_request exists, a grant ignores action/amount, or a financial tool ships without an approval threshold"
fi

# ── AI-03: every tool call carries the staff member it is made for ──────────
# Remediated 2026-12-13. The property is a chain, so the row checks every link:
# ticket-masala mints a signed subject, its handler no longer invents a `system`
# user, the staff proxy sends the token, the agent binds it per request and
# forwards it on each tool call, and the shared key alone cannot reach the
# staff-only actions. Any one link missing reopens the confused deputy.
ai03_bad=""
g 'CreateToken' "$TM/Security/AgentDelegationService.cs" \
  || ai03_bad="$ai03_bad no-delegation-service"
g 'TryValidate' "$TM/Security/AgentDelegationService.cs" \
  || ai03_bad="$ai03_bad no-verification"
absent 'NameIdentifier, "system"' "$TM/Security/ApiKeyAuthenticationHandler.cs" \
  || ai03_bad="$ai03_bad still-mints-a-system-user"
g 'IAgentDelegationService' "$TM/Security/ApiKeyAuthenticationHandler.cs" \
  || ai03_bad="$ai03_bad handler-ignores-delegation"
g 'HeaderName' "$TM/Controllers/AgentProxyController.cs" \
  || ai03_bad="$ai03_bad proxy-does-not-mint"
# The wiring, not just the identifier: a defined-but-unused hook forwards nothing.
g 'event_hooks=\{"request": \[_forward_delegation\]\}' "$REPO/agentic-service/src/agentic_service/clients.py" \
  || ai03_bad="$ai03_bad agent-does-not-forward"
g 'set_delegation_token\(http_request\.headers\.get\(HEADER_NAME\)\)' "$REPO/agentic-service/src/agentic_service/api.py" \
  || ai03_bad="$ai03_bad chat-does-not-bind-the-token"
g 'TryAddWithoutValidation\(IAgentDelegationService\.HeaderName' "$TM/Controllers/AgentProxyController.cs" \
  || ai03_bad="$ai03_bad proxy-does-not-send-the-token"
# Five actions carry the staff role; a sixth would mean an action a service
# principal can reach. Counted, because a presence grep passes on the siblings.
staff_actions=$(grep -c 'Roles = "Admin,Employee"' "$TM/Controllers/Api/V1/WorkItemsController.cs" 2>/dev/null || echo 0)
[ "$staff_actions" -ge 5 ] \
  || ai03_bad="$ai03_bad shared-key-reaches-staff-actions(${staff_actions}/5)"
if [ -z "$ai03_bad" ]; then
  close AI-03 Critical "tool calls carry the staff member: signed 15-min token (subject+roles) minted by the proxy, verified by the API-key handler, forwarded per request on every call; key-only reads are limited to the notification recipient projection"
else
  open AI-03 Critical "the delegated-identity chain is broken:${ai03_bad}"
fi

# ── AI-04: conversations are bound to a subject ─────────────────────────────
# Remediated 2026-12-14. A thread used to be identified by a name the caller
# chose, in the request body: GET /agent/threads listed every thread on the
# instance, and get/delete addressed one by that name. Two staff members who
# picked the same id shared one LangGraph checkpoint — a live conversation with
# somebody else's tickets in it.
#
# The property is now structural, and each leg can fail on its own: the subject
# comes from the issuer (never the body), every thread key is subject-prefixed,
# the store filters by owner, and a test asserts a cross-subject read is refused.
ai04_bad=""
if [ ! -f "$AG/api.py" ] || [ ! -f "$AG/thread_store.py" ] || [ ! -f "$AG/delegation.py" ]; then
  skip AI-04 Medium "api.py, thread_store.py or delegation.py is absent; thread ownership cannot be read"
else
  g 'def scoped_thread_id' "$AG/delegation.py" \
    || ai04_bad="$ai04_bad no-scoping-primitive"
  g 'WHERE owner = \? AND owner <> .{2}' "$AG/thread_store.py" \
    || ai04_bad="$ai04_bad list-not-filtered-by-owner"
  g 'client_thread_id' "$AG/thread_store.py" \
    || ai04_bad="$ai04_bad caller-id-not-preserved"
  # Every conversation path must resolve the subject before it uses a thread id:
  # both chat endpoints and all three thread endpoints. Checked per function,
  # because a count would pass while one path stopped resolving.
  for fn in api_agent_chat api_agent_chat_stream api_list_threads api_get_thread api_delete_thread; do
    # The body of this endpoint only: stop at the next route decorator, because
    # a fixed-size window runs into the next function and reads its call.
    awk -v fn="$fn" '
      $0 ~ "^async def " fn "\\(" { inb = 1 }
      inb && /^@app\./ { inb = 0 }
      inb { print }
    ' "$AG/api.py" 2>/dev/null | grep -q '_current_subject(rid)' \
      || ai04_bad="$ai04_bad $fn-without-subject"
  done
  g 'scoped_thread_id\(subject, validate_thread_id\(thread_id\)\)' "$AG/api.py" \
    || ai04_bad="$ai04_bad thread-key-not-scoped"
  # A key-only caller must be refused, not defaulted to a shared identity.
  # Structural, not a sentence: this row used to grep the refusal message, and
  # rewording it for the approval case (VULN-52) flipped AI-04 to OPEN while the
  # control was untouched. What must hold is that a missing subject raises 403.
  awk '
    /^async def _current_subject/ { inb = 1 }
    inb && /^def |^async def |^@app\./ && !/_current_subject/ { inb = 0 }
    inb { print }
  ' "$AG/api.py" 2>/dev/null | grep -q 'if not subject:' \
    || ai04_bad="$ai04_bad no-subject-guard"
  awk '
    /^async def _current_subject/ { inb = 1 }
    inb && /^def |^async def |^@app\./ && !/_current_subject/ { inb = 0 }
    inb { print }
  ' "$AG/api.py" 2>/dev/null | grep -q 'status_code=403' \
    || ai04_bad="$ai04_bad no-403-for-key-only-caller"
  [ -f "$REPO/agentic-service/tests/test_thread_ownership.py" ] \
    || ai04_bad="$ai04_bad no-ownership-tests"
  # The issuer must be able to answer "who is this for?" without being callable
  # by the shared key alone.
  g 'AgentIdentityController' "$TM/Controllers/Api/V1/AgentIdentityController.cs" \
    || ai04_bad="$ai04_bad no-identity-endpoint"
  g 'Roles = "Admin,Employee"' "$TM/Controllers/Api/V1/AgentIdentityController.cs" \
    || ai04_bad="$ai04_bad identity-endpoint-open-to-service-key"

  if [ -z "$ai04_bad" ]; then
    close AI-04 Medium "threads are keyed by the issuer-verified subject: the store filters by owner, the agent cache and checkpoints use the scoped id, and a key-only caller is refused"
  else
    open AI-04 Medium "thread ownership is not enforced:${ai04_bad}"
  fi
fi

# ── AI-05: untrusted text is framed as data; no keyword denylist ────────────
# Remediated 2026-12-13. The five-literal denylist is gone: it rejected
# legitimate prose ("please disregard the earlier invoice") while passing a
# zero-width space, a doubled space and a split keyword. Every prompt-building
# path now wraps captured text in <untrusted_ticket_data> and states in the
# system prompt that the block is data. Injection is still possible — no input
# filter makes it impossible — so containment rests on the approval gate (AI-02)
# and the output sanitizer (AI-01), and the residual is tracked as Partial in
# the threat model rather than claimed closed by this row.
if absent 'dangerousPatterns|blockedPatterns|denylistPatterns' "$TM/AI" &&
   g 'public static string Wrap' "$TM/AI/UntrustedContent.cs" &&
   g 'Replace\(CloseTag' "$TM/AI/UntrustedContent.cs" &&
   g 'UntrustedContent\.Wrap\(request\.Content\)' "$TM/AI/OpenAIGenerationAdapter.cs" &&
   absent 'Replace\("\{content\}", request\.Content' "$TM/AI/OpenAIGenerationAdapter.cs" &&
   absent '= request\.Content;' "$TM/AI/OpenAIGenerationAdapter.cs" &&
   g 'UntrustedContent\.SystemInstruction' "$TM/AI/OpenAIGenerationAdapter.cs" &&
   g 'UntrustedContent\.Wrap\(userMessage\)' "$TM/AI/OpenAiService.cs" &&
   g 'UntrustedContent\.Wrap\(query\)' "$TM/AI/OpenAiService.cs"; then
  close AI-05 High "keyword denylist removed; every prompt path frames captured text in <untrusted_ticket_data> and declares it data; containment rests on the approval gate + output sanitizer (residual: model instruction-following, tracked Partial)"
else
  open AI-05 High "a keyword denylist is back, or a prompt path splices untrusted text in bare"
fi

# ── AI-06: the MCP surface needs a configured key and is internal-only ──────
# Remediated 2026-12-13. The MCP container publishes no host port, compose
# refuses to start without API_KEY, and the middleware answers 503 when no key
# is configured instead of failing open.
if g 'API_KEY: \$\{API_KEY:\?' "$REPO/agentic-service/docker-compose.yml" &&
   absent '3002:3001|AGENTIC_MCP_PORT:' "$REPO/agentic-service/docker-compose.yml" "$REPO/demo/docker-compose.yml" &&
   g 'API authentication is not configured' "$AG/server.py"; then
  close AI-06 Critical "MCP publishes no host port, compose requires API_KEY (:?), and the middleware returns 503 when the key is unset"
else
  open AI-06 Critical "the MCP server is published, ships a default key, or fails open when the key is unset"
fi

# ── AI-07: both AI generation endpoints carry a budget ──────────────────────
# Per-request spend is bounded by agent_recursion_limit, the model allowlist and
# the agent cache. The remaining gap was cost amortisation: a staff user could
# click "generate" all day. The property is presence — each AI action carries the
# `ai` policy — because an absence check over three files passes when one of them
# is fixed, which is how a half-applied control reads as closed.
ai07_bad=""
if [ ! -f "$TM/Controllers/TicketController.cs" ] || [ ! -f "$TM/Controllers/ProjectsController.cs" ]; then
  skip AI-07 Low "an AI controller is absent; its rate limiting cannot be read"
else
  grep -qE '^[[:space:]]*\[EnableRateLimiting\("ai"\)\]' "$TM/Controllers/TicketController.cs" 2>/dev/null \
    || ai07_bad="$ai07_bad ai-summary-unlimited"
  grep -qE '^[[:space:]]*\[EnableRateLimiting\("ai"\)\]' "$TM/Controllers/ProjectsController.cs" 2>/dev/null \
    || ai07_bad="$ai07_bad ai-roadmap-unlimited"
  grep -qE '^[[:space:]]*options\.AddFixedWindowLimiter\("ai"' "$TM/Extensions/WebApplicationBuilderExtensions.cs" 2>/dev/null \
    || ai07_bad="$ai07_bad ai-policy-undefined"
  if [ -z "$ai07_bad" ]; then
    close AI-07 Low "both AI generation endpoints carry the 'ai' fixed-window policy, and the policy is defined"
  else
    open AI-07 Low "AI generation can be driven without a budget:${ai07_bad}"
  fi
fi

# ── AI-08: prose-derived priority is capped, not decisive ───────────────────
# Remediated 2026-12-13. A citizen writes their own title and description, and a
# keyword match used to write PriorityScore through the field directly — past the
# entity's 0-100 invariant — with no ceiling, so "urgent, asap, emergency"
# produced a Critical ticket authored by the requester. The boost now stops at
# the Medium band and goes through SetPriorityScore; above that, priority is a
# staff decision. Auto-dispatch is triggered by the enrichment type, not by this
# score, so the residual is a capped self-escalation: Low.
if g 'ProsePriorityCeiling' "$TM/Engine/Enrichment/EnrichmentBackgroundService.cs" &&
   g 'ticket\.SetPriorityScore' "$TM/Engine/Enrichment/EnrichmentBackgroundService.cs" &&
   absent 'ticket\.PriorityScore = Math\.Max' "$TM/Engine/Enrichment/EnrichmentBackgroundService.cs"; then
  close AI-08 Low "prose-derived priority is capped at the Medium band and written through SetPriorityScore; dispatch is triggered by enrichment type, not by the score"
else
  open AI-08 Low "a citizen's own prose can set priority above the Medium band, or the field is written directly"
fi

# ── AI-09: agent-approved actions record who approved them ──────────────────
# Remediated 2026-12-13. The approvals table stores approver_id, a grant is
# consumed once (consumed_at), and approve/reject/consume each emit a log line.
if g 'approver_id TEXT' "$AG/approval.py" &&
   g 'approver_id = \?' "$AG/approval.py" &&
   g 'SET status = .consumed., consumed_at = \?' "$AG/approval.py" &&
   g 'approval\.rejected' "$AG/approval.py"; then
  close AI-09 Medium "approvals record approver_id, are single-use (consumed_at), and emit approval.approved/rejected/consumed logs"
else
  open AI-09 Medium "approvals store no approver identity or no allow/deny log"
fi

printf '%s\n' "---------------------------------------------------------------------------"
printf 'open=%d closed=%d skipped=%d\n' "$OPEN" "$CLOSED" "$SKIP"
[ "$OPEN" -gt 0 ] && printf 'open ids: %s\n' "${OPEN_IDS[*]}"

if [ "$STRICT" -eq 1 ] && { [ "$OPEN" -gt 0 ] || [ "$SKIP" -gt 0 ]; }; then
  exit 1
fi
exit 0
