#!/usr/bin/env bash
# Prove the broker is an authorisation boundary, not just an authenticated one.
#
# Runs against the live demo stack. Two halves, both required:
#   positive — every consumer is connected under its own account (management API)
#   negative — a service cannot publish outside its granted routing keys, nor read
#              another service's queue
#
# `basic_publish` is fire-and-forget: a 403 arrives after the call returns, so the
# publisher-confirm channel is what makes these assertions mean anything. The first
# version of this check printed "ALLOWED" for every publish, including the seeder
# (whose grants are deny-all) — the test was wrong, not the broker.
#
# Usage: security-review/proofs/broker_grants_live.sh
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."

ENV_FILE=.env
[ -f "$ENV_FILE" ] || { echo "no $ENV_FILE"; exit 2; }
val() { grep -m1 "^$1=" "$ENV_FILE" | cut -d= -f2-; }

OP_USER="$(val RABBITMQ_USER)"; OP_PASS="$(val RABBITMQ_PASSWORD)"
MGMT="http://127.0.0.1:15672"

fail=0
say() { printf '%s\n' "$*"; }

say "== consumers are connected under their own accounts =="
# queue -> the account that must be consuming it
expected="
agentic_consumer:agentic
mailing.queue:mailing
odoo-bridge:odoo-bridge
ticketmasala.ticket.created:ticket-masala
"
consumers=$(curl -sS -u "$OP_USER:$OP_PASS" "$MGMT/api/consumers")
for pair in $expected; do
  q="${pair%%:*}"; want="${pair##*:}"
  got=$(printf '%s' "$consumers" | python3 -c "
import json,sys
rows=json.load(sys.stdin)
for r in rows:
    if r['queue']['name']=='$q':
        print(r['channel_details'].get('user') or '<none>'); break
else: print('<absent>')")
  if [ "$got" = "$want" ]; then say "ok   $q consumed by '$got'"
  else say "FAIL $q consumed by '$got', expected '$want'"; fail=1; fi
done

say
say "== a service cannot act outside its grants =="
cat > /tmp/broker-denials.py <<'PY'
import os, pika
def attempt(label, user, pw, act):
    try:
        conn = pika.BlockingConnection(pika.ConnectionParameters(
            "rabbitmq", 5672, "/", pika.PlainCredentials(user, pw), connection_attempts=1))
    except Exception as e:
        print(f"{label}: CONNECT-FAILED {type(e).__name__}"); return
    try:
        ch = conn.channel(); ch.confirm_delivery()
        if act == "publish":
            ch.basic_publish("event_exchange", os.environ["TEST_KEY"], b"x")
        elif act == "publish_email":
            ch.basic_publish("event_exchange", "email.send", b"x")
        else:
            ch.queue_declare(queue="mailing.queue", passive=True)
            ch.basic_get("mailing.queue", auto_ack=True)
        print(f"{label}: ALLOWED")
    except Exception as e:
        print(f"{label}: DENIED")
    finally:
        try: conn.close()
        except Exception: pass
attempt("heartbeat publishes event.ticket.created", "heartbeat", os.environ["P_HB"], "publish")
attempt("ticket-masala publishes email.send", "ticket-masala", os.environ["P_TM"], "publish_email")
attempt("ticket-masala reads mailing.queue", "ticket-masala", os.environ["P_TM"], "consume")
attempt("seeder publishes event.ticket.created", "seeder", os.environ["P_SD"], "publish")
PY

if ! docker cp /tmp/broker-denials.py garamatic_heartbeat_monitor:/tmp/broker-denials.py; then
  say "FAIL could not copy the probe into the heartbeat container"
  exit 2
fi

out=$(docker exec \
  -e TEST_KEY="event.ticket.created" \
  -e P_HB="$(val RABBITMQ_HEARTBEAT_PASSWORD)" \
  -e P_TM="$(val RABBITMQ_TICKETMASALA_PASSWORD)" \
  -e P_SD="$(val RABBITMQ_SEEDER_PASSWORD)" \
  garamatic_heartbeat_monitor python /tmp/broker-denials.py 2>/dev/null)

if [ -z "$out" ]; then
  say "FAIL the probe produced no output"
  exit 2
fi

# Deliberately not `printf | while read`: that runs the loop in a subshell, so
# `fail=1` never reached the exit status — the script printed FAIL and exited 0.
while IFS= read -r line; do
  case "$line" in
    *DENIED) say "ok   ${line%: DENIED} -> denied" ;;
    *ALLOWED) say "FAIL ${line%: ALLOWED} -> allowed"; fail=1 ;;
    *) say "FAIL unexpected probe output: $line"; fail=1 ;;
  esac
done <<<"$out"

say
[ "$fail" -eq 0 ] && say "PASS: per-service accounts, and the denials hold" || say "FAIL"
exit "$fail"
