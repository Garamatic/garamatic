#!/usr/bin/env bash
# End-to-end proof of agent delegation (AI-03 / T-03).
#
# What it demonstrates, in one run:
#
#   1. The shared API key on its own is a *service* credential: it can read one
#      work item by id and cannot list them.
#   2. A correctly signed delegation token naming a staff member is accepted, and
#      the staff-only actions work for it.
#   3. The real staff chat page still works end to end, which means the proxy's
#      token, the agent's forwarding and the handler's verification all line up.
#   4. The chat POST refuses a request with no antiforgery token, and refuses one
#      with no session.
#
# Usage: ./security-review/proofs/agent_delegation_e2e.sh
# Requires the demo stack running (`make up`) and `.env` generated (`make secrets`).
#
# Each run signs in once, and the login attempt budget is 5 per 15 minutes per
# address, so at most five runs in a window. Exceeding it exits 3 with a message
# rather than reporting a proof failure.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BASE="http://localhost:8085"
PASS=0
FAIL=0

check() {
    local name="$1" expected="$2" actual="$3"
    if [ "$expected" = "$actual" ]; then
        printf 'PASS %-52s %s\n' "$name" "$actual"
        PASS=$((PASS + 1))
    else
        printf 'FAIL %-52s expected %s, got %s\n' "$name" "$expected" "$actual"
        FAIL=$((FAIL + 1))
    fi
}

[ -f "$REPO/.env" ] || { echo "❌ .env not found — make secrets first" >&2; exit 2; }
set -a; . "$REPO/.env"; set +a
[ -n "${AGENTIC_API_KEY:-}" ] || { echo "❌ AGENTIC_API_KEY not set" >&2; exit 2; }
[ -n "${AGENTIC_DELEGATION_KEY:-}" ] || { echo "❌ AGENTIC_DELEGATION_KEY not set" >&2; exit 2; }
[ -n "${MASALA_SEEDED_ADMIN_PASSWORD:-}" ] || { echo "❌ MASALA_SEEDED_ADMIN_PASSWORD not set" >&2; exit 2; }

JAR="$(mktemp)"
trap 'rm -f "$JAR"' EXIT

STATUS=$(curl -s -o /dev/null -w '%{http_code}' "$BASE/health" 2>/dev/null)
[ "$STATUS" = "200" ] || { echo "❌ ticket-masala is not answering on $BASE (got $STATUS)" >&2; exit 2; }

echo "── 1. The key alone ─────────────────────────────────────────────────────"
KEY_ONLY_LIST=$(curl -s -o /dev/null -w '%{http_code}' \
    -H "Authorization: Bearer $AGENTIC_API_KEY" "$BASE/api/v1/work-items")
check "key only, list every work item" 403 "$KEY_ONLY_LIST"

KEY_ONLY_GET=$(curl -s -o /dev/null -w '%{http_code}' \
    -H "Authorization: Bearer $AGENTIC_API_KEY" \
    "$BASE/api/v1/work-items/$(uuidgen | tr '[:upper:]' '[:lower:]')")
check "key only, read a full work item by id" 403 "$KEY_ONLY_GET"

NOTIFICATION_READ=$(curl -s -o /dev/null -w '%{http_code}' \
    -H "Authorization: Bearer $AGENTIC_API_KEY" \
    "$BASE/api/v1/work-items/$(uuidgen | tr '[:upper:]' '[:lower:]')/notification-recipient")
check "key only, notification-only read of unknown id" 404 "$NOTIFICATION_READ"

KEY_ONLY_CREATE=$(curl -s -o /dev/null -w '%{http_code}' -X POST \
    -H "Authorization: Bearer $AGENTIC_API_KEY" -H 'Content-Type: application/json' \
    -d '{"title":"x","description":"y","status":"New","domainId":"IT"}' \
    "$BASE/api/v1/work-items")
check "key only, create a work item" 403 "$KEY_ONLY_CREATE"

WRONG_KEY=$(curl -s -o /dev/null -w '%{http_code}' \
    -H "Authorization: Bearer definitely-not-the-key" \
    "$BASE/api/v1/work-items/$(uuidgen | tr '[:upper:]' '[:lower:]')")
check "wrong key" 401 "$WRONG_KEY"

echo
echo "── 2. A delegated staff identity ────────────────────────────────────────"
# Mirrors AgentDelegationService.CreateToken: v1.<base64url payload>.<base64url hmac>
# payload = agent|<subject>|<roles>|<expiry>
mint_token() {
    python3 - "$1" "$2" "$3" <<'PY'
import base64, hashlib, hmac, os, sys, time
role, lifetime, key_hex = sys.argv[1], int(sys.argv[2]), sys.argv[3]
subject = os.urandom(16).hex()
payload = f"agent|{subject}|{role}|{int(time.time()) + lifetime}".encode()
b64 = lambda b: base64.urlsafe_b64encode(b).decode().rstrip("=")
sig = hmac.new(bytes.fromhex(key_hex), payload, hashlib.sha256).digest()
print(f"v1.{b64(payload)}.{b64(sig)}")
PY
}

GOOD=$(mint_token Employee 900 "$AGENTIC_DELEGATION_KEY")
STAFF_LIST=$(curl -s -o /dev/null -w '%{http_code}' \
    -H "Authorization: Bearer $AGENTIC_API_KEY" -H "X-Agent-Delegation: $GOOD" \
    "$BASE/api/v1/work-items")
check "staff token, list every work item" 200 "$STAFF_LIST"

NO_ROLE=$(mint_token "" 900 "$AGENTIC_DELEGATION_KEY")
NO_ROLE_LIST=$(curl -s -o /dev/null -w '%{http_code}' \
    -H "Authorization: Bearer $AGENTIC_API_KEY" -H "X-Agent-Delegation: $NO_ROLE" \
    "$BASE/api/v1/work-items")
check "token with no roles, list every work item" 403 "$NO_ROLE_LIST"

EXPIRED=$(mint_token Employee -60 "$AGENTIC_DELEGATION_KEY")
EXPIRED_LIST=$(curl -s -o /dev/null -w '%{http_code}' \
    -H "Authorization: Bearer $AGENTIC_API_KEY" -H "X-Agent-Delegation: $EXPIRED" \
    "$BASE/api/v1/work-items")
check "expired token" 401 "$EXPIRED_LIST"

FOREIGN=$(mint_token Employee 900 "$(openssl rand -hex 32)")
FOREIGN_LIST=$(curl -s -o /dev/null -w '%{http_code}' \
    -H "Authorization: Bearer $AGENTIC_API_KEY" -H "X-Agent-Delegation: $FOREIGN" \
    "$BASE/api/v1/work-items")
check "token signed with another key" 401 "$FOREIGN_LIST"

echo
echo "── 3. The real staff chat, end to end ───────────────────────────────────"
LOGIN_PAGE=$(curl -s -w '\n%{http_code}' -c "$JAR" "$BASE/Identity/Account/Login")
LOGIN_CODE=$(tail -n 1 <<<"$LOGIN_PAGE")
if [ "$LOGIN_CODE" = "429" ]; then
    # Not a proof failure: the login attempt budget is 5 per 15 minutes per
    # address and each run of this proof spends one. Reported separately so a
    # spent budget never looks like a broken delegation chain.
    echo "⏸ login page rate-limited (429). The attempt budget is 5 per 15 minutes" >&2
    echo "  per address and each run of this proof spends one. Re-run after the" >&2
    echo "  window; nothing about the delegation chain is in question." >&2
    exit 3
fi
LOGIN_TOKEN=$(sed '$d' <<<"$LOGIN_PAGE" \
    | grep -oE 'name="__RequestVerificationToken"[^>]*value="[^"]*"' \
    | sed -E 's/.*value="([^"]*)"/\1/')
[ -n "$LOGIN_TOKEN" ] || { echo "❌ could not read the login antiforgery token (HTTP $LOGIN_CODE)" >&2; exit 2; }

LOGIN=$(curl -s -o /dev/null -w '%{http_code}' -b "$JAR" -c "$JAR" -X POST \
    "$BASE/Identity/Account/Login" \
    --data-urlencode "Input.Email=${MASALA_SEEDED_ADMIN_EMAIL:-gustave@desgoffe.gov}" \
    --data-urlencode "Input.Password=$MASALA_SEEDED_ADMIN_PASSWORD" \
    --data-urlencode "Input.RememberMe=false" \
    --data-urlencode "__RequestVerificationToken=$LOGIN_TOKEN")
if [ "$LOGIN" = "429" ]; then
    echo "⏸ the login POST was rate-limited (429): the attempt budget is 5 per" >&2
    echo "  15 minutes per address and each run of this proof spends one." >&2
    echo "  Nothing about the delegation chain is in question; re-run later." >&2
    exit 3
fi
check "staff login" 302 "$LOGIN"

CHAT_TOKEN=$(curl -s -b "$JAR" "$BASE/Home/AgentChat" \
    | grep -oE 'name="__RequestVerificationToken"[^>]*value="[^"]*"' \
    | head -1 | sed -E 's/.*value="([^"]*)"/\1/')
[ -n "$CHAT_TOKEN" ] || { echo "❌ the chat page did not emit an antiforgery token" >&2; exit 2; }

NO_CSRF=$(curl -s -o /dev/null -w '%{http_code}' -b "$JAR" -X POST \
    -H 'Content-Type: application/json' \
    -d '{"message":"hello","thread_id":"proof-no-csrf","model":""}' \
    "$BASE/api/agent/chat/stream")
check "chat POST without an antiforgery token" 400 "$NO_CSRF"

ANON_CHAT=$(curl -s -o /dev/null -w '%{http_code}' -X POST \
    -H 'Content-Type: application/json' -H "RequestVerificationToken: $CHAT_TOKEN" \
    -d '{"message":"hello","thread_id":"proof-anon","model":""}' \
    "$BASE/api/agent/chat/stream")
check "chat POST without a session" 302 "$ANON_CHAT"

# Up to three attempts. The demo model is a 2B quantised Qwen with a 6-step
# recursion limit; it sometimes keeps calling tools and hits the limit instead of
# answering. That is model behaviour, not a property of the delegation chain, so
# the attempt count is printed rather than hidden — a rising number is the signal
# that the demo model is the problem. The security assertions below run on the
# stream regardless of which attempt produced it.
ATTEMPT=0
STREAM=""
while [ "$ATTEMPT" -lt 3 ]; do
    ATTEMPT=$((ATTEMPT + 1))
    THREAD="proof-$(date +%s)-$ATTEMPT"
    STREAM=$(curl -s -N --max-time 120 -b "$JAR" -X POST \
        -H 'Content-Type: application/json' -H "RequestVerificationToken: $CHAT_TOKEN" \
        -d "{\"message\":\"Combien de tickets ouverts avons-nous ?\",\"thread_id\":\"$THREAD\",\"model\":\"\"}" \
        "$BASE/api/agent/chat/stream")
    grep -q 'event: done' <<<"$STREAM" && break
done

if grep -q 'event: done' <<<"$STREAM"; then
    check "delegated chat completed (attempt $ATTEMPT/3)" yes yes
else
    echo "FAIL the chat stream did not complete in 3 attempts; first 400 bytes:"
    head -c 400 <<<"$STREAM"
    FAIL=$((FAIL + 1))
fi

# A tool ran and returned data: the agent's call to ticket-masala was accepted,
# which is only possible with a valid delegation token for a staff principal.
if grep -qE '"tool"[^}]*"name"|get_customer_context|get_ticket_status|list_customer_tickets' <<<"$STREAM"; then
    check "a ticket tool ran under the delegated identity" yes yes
else
    echo "FAIL no tool event in the stream (tool calls would be refused without a token)"
    FAIL=$((FAIL + 1))
fi

if grep -qiE 'delegation|401|not authorized|unauthori[sz]ed' <<<"$STREAM"; then
    echo "FAIL the stream reported an authorisation error"
    FAIL=$((FAIL + 1))
else
    check "no authorisation error in the stream" yes yes
fi

echo
echo "──────────────────────────────────────────────────────────────────────────"
printf 'pass=%d fail=%d\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
