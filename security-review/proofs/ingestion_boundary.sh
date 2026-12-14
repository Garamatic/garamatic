#!/usr/bin/env bash
# Prove the event-ingestion boundary is closed at both ends.
#
# Two independent defects are covered (VULN-73, VULN-74):
#
#   VULN-73 — the portal proxied /api/ to the gatekeeper *and* injected the
#             machine key. Anonymous internet -> publish anything. Asserted here:
#             the public portal port answers 404 for /api/ingest, and no mail
#             reaches the address a probe payload named.
#   VULN-74 — the gatekeeper republished any `event_type` it was handed, so a
#             key holder could assert `payment.received` (a financial fact
#             nothing there can verify) and mailing-service would deliver it.
#             Asserted here: an invented type is refused with the accepted list.
#
# The boundary is only credible if the *permitted* path still works, so this
# script also drives one allowed event through and requires it to be accepted.
#
# Usage: security-review/proofs/ingestion_boundary.sh
#   Exit 0 when every assertion holds, 1 otherwise, 2 when the stack is absent.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."

ENV_FILE=.env
[ -f "$ENV_FILE" ] || { echo "no $ENV_FILE — run 'make secrets'"; exit 2; }
val() { grep -m1 "^$1=" "$ENV_FILE" | cut -d= -f2-; }

KEY="$(val GATEKEEPER_API_KEY)"
PORTAL="http://127.0.0.1:8093"
GATE="http://127.0.0.1:8086"
MAILHOG="http://127.0.0.1:8025"
PROBE="ingest-probe-$RANDOM@elsewhere.example"

fail=0
say() { printf '%s\n' "$*"; }
status() { curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$@"; }

curl -sf --max-time 5 "$PORTAL" >/dev/null 2>&1 || { echo "portal not reachable on $PORTAL"; exit 2; }
curl -sf --max-time 5 "$GATE/health" >/dev/null 2>&1 || { echo "gatekeeper not reachable on $GATE"; exit 2; }

say "== VULN-73: the portal is not a credential elevator =="
code=$(status -X POST "$PORTAL/api/ingest" -H 'Content-Type: application/json' \
  -d "{\"event_type\":\"payment.received\",\"invoice_id\":\"PROBE\",\"customer_email\":\"$PROBE\",\"amount\":1}")
if [ "$code" = "404" ]; then say "ok   anonymous POST $PORTAL/api/ingest -> 404"
else say "FAIL anonymous POST $PORTAL/api/ingest -> $code, expected 404"; fail=1; fi

say
say "== VULN-74: the ingestion contract is declared, not open =="
code=$(status -X POST "$GATE/api/ingest" -H 'Content-Type: application/json' \
  -d '{"event_type":"ticket.created","ticket_id":"x","customer_email":"y@z","customer_name":"n"}')
if [ "$code" = "401" ]; then say "ok   no credential -> 401"
else say "FAIL no credential -> $code, expected 401"; fail=1; fi

body=$(curl -s --max-time 10 -X POST "$GATE/api/ingest" -H "X-Api-Key: $KEY" \
  -H 'Content-Type: application/json' \
  -d '{"event_type":"payment.refunded","invoice_id":"x","customer_email":"y@z"}')
code=$(status -X POST "$GATE/api/ingest" -H "X-Api-Key: $KEY" \
  -H 'Content-Type: application/json' \
  -d '{"event_type":"payment.refunded","invoice_id":"x","customer_email":"y@z"}')
if [ "$code" = "400" ] && printf '%s' "$body" | grep -q "not accepted"; then
  say "ok   invented event_type -> 400 and names the accepted set"
else
  say "FAIL invented event_type -> $code ($body), expected 400"; fail=1
fi

say
say "== the permitted path still works =="
code=$(status -X POST "$GATE/api/ingest" -H "X-Api-Key: $KEY" \
  -H 'Content-Type: application/json' \
  -d "{\"event_type\":\"ticket.created\",\"ticket_id\":\"$(uuidgen)\",\"customer_email\":\"$PROBE\",\"customer_name\":\"Probe\",\"description\":\"ingestion boundary probe\"}")
if [ "$code" = "202" ]; then say "ok   allowlisted ticket.created -> 202"
else say "FAIL allowlisted ticket.created -> $code, expected 202"; fail=1; fi

say
say "== the probe address received nothing it should not have =="
# The refused probe named $PROBE for a payment event. Give mailing a moment to
# have delivered it if the boundary were open, then require silence for the
# payment subject specifically (the allowed ticket probe does address it).
sleep 5
hits=$(curl -s --max-time 10 "$MAILHOG/api/v2/messages?limit=100" | PROBE="$PROBE" python3 -c '
import json, os, sys
probe = os.environ["PROBE"]
try:
    items = json.load(sys.stdin).get("items", [])
except Exception:
    print("mailhog-unparseable"); raise SystemExit(0)
n = 0
for m in items:
    h = m.get("Content", {}).get("Headers", {})
    subject = " ".join(h.get("Subject", []))
    to = ",".join(h.get("To", []))
    if probe in to and "payment" in subject.lower():
        n += 1
print(n)')
if [ "$hits" = "0" ]; then say "ok   no payment mail to $PROBE"
else say "FAIL $hits payment mail(s) reached $PROBE"; fail=1; fi

say
if [ "$fail" = "0" ]; then say "PASS: ingestion boundary holds"; else say "FAILED"; fi
exit "$fail"
