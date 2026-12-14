#!/usr/bin/env bash
# End-to-end proof for T-05: a forged `From:` cannot become a ticket.
#
# Starts the real `ticket-masala` web app against a throwaway SQLite file and a
# real IMAP server (GreenMail in Docker), then posts three messages over SMTP:
#
#   1. From citoyen@desgoffe.be, no Authentication-Results  → the forged case,
#      must be refused and must create nothing;
#   2. From habitant@desgoffe.be with `dmarc=pass header.from=desgoffe.be`
#      → a receiver vouched for this sender, must become a ticket owned by that
#      address;
#   3. From partenaire@partner.example with `dmarc=pass header.from=partner.example`
#      → authenticated but outside the allow-list, must be refused.
#
# The outcome is read from the app's own log lines (`email.accepted`,
# `email.rejected`) and from the database it wrote, not from the app's opinion of
# itself.
#
# Requires the .NET SDK and Docker. Nothing shared is touched: a temp DB, a
# throwaway container, and both are removed on exit.
#
# Usage: ./security-review/proofs/email_ingestion_e2e.sh
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PORT="${PORT:-5198}"
IMAP_PORT="${IMAP_PORT:-3143}"
SMTP_PORT="${SMTP_PORT:-3025}"
BASE="http://127.0.0.1:${PORT}"
TMPDIR_RUN="$(mktemp -d)"
LOG="$TMPDIR_RUN/app.log"
DB="$TMPDIR_RUN/e2e.db"
APP_PID=""
MAIL_CONTAINER="garamatic-e2e-greenmail-$$"

cleanup() {
  [ -n "$APP_PID" ] && kill "$APP_PID" 2>/dev/null
  [ -n "$APP_PID" ] && wait "$APP_PID" 2>/dev/null
  docker rm -f "$MAIL_CONTAINER" >/dev/null 2>&1
  if [ -n "${KEEP_TMP:-}" ]; then
    echo "  kept: $TMPDIR_RUN (log: $LOG)"
  else
    rm -rf "$TMPDIR_RUN"
  fi
}
trap cleanup EXIT

fails=0
pass() { printf '  ok   %s\n' "$1"; }
fail() { printf '  FAIL %s\n' "$1"; fails=$((fails + 1)); }
check() { # label expected actual
  if [ "$2" = "$3" ]; then pass "$1 ($3)"; else fail "$1: expected $2, got $3"; fi
}

echo "== T-05 end-to-end: a forged sender cannot create a ticket =="

export PATH="$HOME/.dotnet:$PATH"
command -v dotnet >/dev/null 2>&1 || { echo "  skip: dotnet not on PATH"; exit 2; }
command -v docker >/dev/null 2>&1 || { echo "  skip: docker not available"; exit 2; }

echo "-- building (quiet) --"
if ! ( cd "$REPO/ticket-masala" && dotnet build -v q --nologo >"$TMPDIR_RUN/build.log" 2>&1 ); then
  echo "  build failed — run 'dotnet build ticket-masala' and read the output"
  exit 2
fi

echo "-- starting a throwaway IMAP server on 127.0.0.1:$IMAP_PORT --"
if ! docker run -d --rm --name "$MAIL_CONTAINER" \
     -p "127.0.0.1:${IMAP_PORT}:3143" -p "127.0.0.1:${SMTP_PORT}:3025" \
     -e GREENMAIL_OPTS='-Dgreenmail.setup.test.all -Dgreenmail.hostname=0.0.0.0 -Dgreenmail.auth.disabled -Dgreenmail.users=tickets:secret@desgoffe.be' \
     greenmail/standalone:2.1.0 >/dev/null 2>&1; then
  echo "  could not start greenmail (needs the image locally or a network pull)"; exit 2
fi
for _ in $(seq 1 30); do
  python3 - "$IMAP_PORT" <<'PY' && break
import socket, sys
s = socket.socket(); s.settimeout(1)
try:
    s.connect(("127.0.0.1", int(sys.argv[1])))
except OSError:
    raise SystemExit(1)
finally:
    s.close()
PY
  sleep 1
done

echo "-- starting the app on $BASE (ingestion enabled, poll every 2 s) --"
(
  cd "$REPO/ticket-masala/src/TicketMasala.Web" || exit 1
  exec env \
    ASPNETCORE_ENVIRONMENT=Development \
    ConnectionStrings__DefaultConnection="Data Source=$DB" \
    EmailSettings__Enabled=true \
    EmailSettings__Host=127.0.0.1 \
    EmailSettings__Port="$IMAP_PORT" \
    EmailSettings__UseSsl=false \
    EmailSettings__Username=tickets \
    EmailSettings__Password=secret \
    EmailSettings__PollIntervalSeconds=2 \
    EmailSettings__RequireSenderAuthentication=true \
    EmailSettings__AllowedSenderDomains__0=desgoffe.be \
    dotnet run --project . --no-build --urls "$BASE"
) >"$LOG" 2>&1 &
APP_PID=$!
[ -z "$APP_PID" ] && { echo "  could not start the app"; exit 2; }

for _ in $(seq 1 60); do
  code="$(curl -s -m 2 -o /dev/null -w '%{http_code}' "$BASE/api/portal/health" 2>/dev/null)"
  [ "$code" = "200" ] && break
  sleep 2
done
if [ "${code:-}" != "200" ]; then
  echo "  app never became healthy; tail of the log:"; tail -8 "$LOG"; exit 2
fi
pass "app is healthy"

echo "-- /health reports the ingestion state --"
ingest_status="$(curl -s "$BASE/health" | python3 -c '
import json,sys
report = json.load(sys.stdin)
checks = report.get("checks") or []
if isinstance(checks, dict):
    checks = [{"name": k, **(v or {})} for k, v in checks.items()]
entry = next((c for c in checks if c.get("name") == "email-ingestion"), {})
print(entry.get("status", "absent"))
')"
check "email-ingestion health check is registered and healthy" "Healthy" "$ingest_status"

echo "-- posting three messages --"
python3 - "$SMTP_PORT" <<'PY'
import smtplib, sys
port = int(sys.argv[1])

messages = [
    # 1. Forged: the From says desgoffe.be, nothing vouched for it.
    ("citoyen@desgoffe.be", None,
     "Facture urgente", "Virement immediat, merci."),
    # 2. Authenticated by the receiver, aligned with the From domain.
    ("habitant@desgoffe.be", "mx.desgoffe.be; spf=pass smtp.mailfrom=habitant@desgoffe.be; dmarc=pass header.from=desgoffe.be",
     "Probleme de collecte", "Le camion n'est pas passe lundi."),
    # 3. Authenticated, but not a domain this inbox serves.
    ("partenaire@partner.example", "mx.partner.example; dmarc=pass header.from=partner.example",
     "Offre commerciale", "Achetez nos services."),
]

with smtplib.SMTP("127.0.0.1", port, timeout=10) as smtp:
    for sender, auth_results, subject, body in messages:
        lines = [
            f"From: {sender}",
            "To: tickets@desgoffe.be",
            f"Subject: {subject}",
            "MIME-Version: 1.0",
            "Content-Type: text/plain; charset=utf-8",
        ]
        if auth_results:
            lines.append(f"Authentication-Results: {auth_results}")
        lines += ["", body]
        smtp.sendmail(sender, ["tickets@desgoffe.be"], "\r\n".join(lines) + "\r\n")
print("posted", len(messages))
PY

echo "-- waiting for the poller to catch up --"
for _ in $(seq 1 30); do
  accepted="$(grep -c 'email.accepted' "$LOG" 2>/dev/null || true)"
  rejected="$(grep -c 'email.rejected' "$LOG" 2>/dev/null || true)"
  [ "${accepted:-0}" -ge 1 ] 2>/dev/null && [ "${rejected:-0}" -ge 2 ] 2>/dev/null && break
  sleep 2
done

echo "-- the outcomes --"
accepted="$(grep -c 'email.accepted' "$LOG" 2>/dev/null || echo 0)"
rejected="$(grep -c 'email.rejected' "$LOG" 2>/dev/null || echo 0)"
check "exactly one message was accepted" "1" "$accepted"
check "the other two were refused" "2" "$rejected"

grep 'email.rejected' "$LOG" | grep -q 'unauthenticated' \
  && pass "the forged sender is refused for being unauthenticated" \
  || fail "the forged sender was not refused with an authentication reason"

grep 'email.rejected' "$LOG" | grep -q 'domain-not-allowed:partner.example' \
  && pass "the authenticated stranger is refused for being off the allow-list" \
  || fail "the off-list domain was not refused with a domain reason"

grep 'email.accepted' "$LOG" | grep -q 'from=habitant@desgoffe.be mechanism=dmarc verified=True' \
  && pass "the vouched-for message is accepted as verified" \
  || fail "the vouched-for message was not accepted by DMARC"

echo "-- what the database holds --"
python3 - "$DB" <<'PY'
import sqlite3, sys
db = sqlite3.connect(sys.argv[1])
tickets = db.execute('SELECT Title, CustomerId FROM Tickets').fetchall()
customers = dict(db.execute('SELECT Id, Email FROM AspNetUsers').fetchall())
print("tickets:", [(t, customers.get(c, c)) for t, c in tickets])
print("customers:", sorted(customers.values()))
mail_tickets = [(t, c) for t, c in tickets if t and 'collecte' in t.lower()]
ok = (
    len(mail_tickets) == 1
    and customers.get(mail_tickets[0][1]) == 'habitant@desgoffe.be'
    and 'citoyen@desgoffe.be' not in customers.values()
)
raise SystemExit(0 if ok else 1)
PY
if [ $? -eq 0 ]; then
  pass "the ticket exists, is owned by the authenticated sender, and the forged address has no account"
else
  fail "the ticket attribution is wrong (see the dump above)"
fi

echo "----------------------------------------------------------------------------"
if [ "$fails" -eq 0 ]; then
  echo "pass (all checks)"
  exit 0
fi
echo "fail=$fails"
exit 1
