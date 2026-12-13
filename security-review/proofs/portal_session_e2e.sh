#!/usr/bin/env bash
# End-to-end proof for VULN-04: the portal identity is a server-signed session.
#
# This starts the real `ticket-masala` web app (no Docker, no RabbitMQ — the
# consumer gives up and the app carries on), then drives the whole flow over
# HTTP:
#
#   1. POST /api/portal/session/request mails a link  (SMTP unset ⇒ the body is
#      logged, which is how we read the link without a mail server);
#   2. the link is followed and must set an HttpOnly session cookie;
#   3. GET /api/portal/tickets must be 401 without that cookie — including when
#      the caller supplies `?email=` — and not-401 with it;
#   4. a wrong portal secret and a tampered token are both rejected.
#
# Requires the .NET SDK (`dotnet build` on the solution first). Nothing here
# touches a shared environment: a throwaway SQLite file in $TMPDIR is used and
# the process is killed on exit.
#
# Usage: ./security-review/proofs/portal_session_e2e.sh
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PORT="${PORT:-5199}"
BASE="http://127.0.0.1:${PORT}"
SECRET="e2e-portal-secret"
SESSION_KEY="00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff"
TMPDIR_RUN="$(mktemp -d)"
LOG="$TMPDIR_RUN/app.log"
DB="$TMPDIR_RUN/e2e.db"
COOKIE_JAR="$TMPDIR_RUN/cookies.txt"
PID=""

cleanup() {
  [ -n "$PID" ] && kill "$PID" 2>/dev/null
  [ -n "$PID" ] && wait "$PID" 2>/dev/null
  rm -rf "$TMPDIR_RUN"
}
trap cleanup EXIT

fails=0
pass() { printf '  ok   %s\n' "$1"; }
fail() { printf '  FAIL %s\n' "$1"; fails=$((fails + 1)); }

echo "== VULN-04 end-to-end: portal session =="

export PATH="$HOME/.dotnet:$PATH"
if ! command -v dotnet >/dev/null 2>&1; then
  echo "  skip: dotnet not on PATH"; exit 2
fi

echo "-- building (quiet) --"
if ! ( cd "$REPO/ticket-masala" && dotnet build -v q --nologo >"$TMPDIR_RUN/build.log" 2>&1 ); then
  echo "  build failed — run 'dotnet build ticket-masala' and read the output"; exit 2
fi

echo "-- starting the app on $BASE --"
# `exec` in a subshell makes $! the dotnet process itself, so cleanup kills the
# server and not a wrapper. (macOS has no setsid.)
(
  cd "$REPO/ticket-masala/src/TicketMasala.Web" || exit 1
  exec env \
    ASPNETCORE_ENVIRONMENT=Development \
    ConnectionStrings__DefaultConnection="Data Source=$DB" \
    Portal__Secret="$SECRET" \
    Portal__SessionKey="$SESSION_KEY" \
    Portal__PublicBaseUrl="$BASE" \
    dotnet run --project . --no-build --urls "$BASE"
) >"$LOG" 2>&1 &
PID=$!
[ -z "$PID" ] && { echo "  could not start the app"; exit 2; }

for _ in $(seq 1 60); do
  code="$(curl -s -m 2 -o /dev/null -w '%{http_code}' "$BASE/api/portal/health" 2>/dev/null)"
  [ "$code" = "200" ] && break
  sleep 2
done
if [ "${code:-}" != "200" ]; then
  echo "  app never became healthy; tail of the log:"; tail -5 "$LOG"; exit 2
fi
pass "app is healthy"

echo "-- 1. login request mails a link --"
code="$(curl -s -m 10 -o /dev/null -w '%{http_code}' -X POST "$BASE/api/portal/session/request" \
  -H "X-Portal-Secret: $SECRET" -H 'Content-Type: application/json' \
  -d '{"email":"jean.dupont@citoyen.be"}')"
[ "$code" = "202" ] && pass "POST session/request → 202" || fail "POST session/request → $code (expected 202)"

LINK="$(grep -oE "${BASE}/api/portal/session/verify\?t=[A-Za-z0-9._-]+" "$LOG" | tail -1)"
[ -n "$LINK" ] && pass "link found in the mailed body" || fail "no verification link in the log"

echo "-- 2. the same request is opaque about unknown addresses --"
body="$(curl -s -m 10 -X POST "$BASE/api/portal/session/request" \
  -H "X-Portal-Secret: $SECRET" -H 'Content-Type: application/json' \
  -d '{"email":"nobody-here@example.org"}')"
case "$body" in
  *"on its way"*) pass "unknown address gets the same answer (no enumeration oracle)" ;;
  *) fail "unknown address answered differently: $body" ;;
esac

echo "-- 3. following the link sets an HttpOnly session cookie --"
headers="$(curl -s -m 10 -o /dev/null -D - "$LINK")"
echo "$headers" | grep -qi '^location: .*/requests' && pass "redirects to /requests" || fail "no redirect to /requests"
echo "$headers" | grep -qi 'set-cookie: *portal_session=' && pass "sets portal_session" || fail "no session cookie"
if echo "$headers" | grep -qi 'set-cookie: *portal_session='; then
  echo "$headers" | grep -i 'set-cookie: *portal_session=' | grep -qi 'httponly' \
    && pass "cookie is HttpOnly" || fail "cookie is not HttpOnly"
  echo "$headers" | grep -i 'set-cookie: *portal_session=' | grep -qi 'samesite=lax' \
    && pass "cookie is SameSite=Lax" || fail "cookie is not SameSite=Lax"
fi

# Re-issue and keep the cookie, so the authenticated calls below use a real one.
curl -s -m 10 -c "$COOKIE_JAR" -o /dev/null "$LINK"

echo "-- 4. tickets: the session is required, the email parameter is ignored --"
code="$(curl -s -m 10 -o /dev/null -w '%{http_code}' "$BASE/api/portal/tickets" \
  -H "X-Portal-Secret: $SECRET")"
[ "$code" = "401" ] && pass "no cookie → 401" || fail "no cookie → $code (expected 401)"

code="$(curl -s -m 10 -o /dev/null -w '%{http_code}' \
  "$BASE/api/portal/tickets?email=jean.dupont@citoyen.be" -H "X-Portal-Secret: $SECRET")"
[ "$code" = "401" ] && pass "?email= without a cookie → 401 (parameter ignored)" \
  || fail "?email= without a cookie → $code (the old exposure is back)"

code="$(curl -s -m 10 -b "$COOKIE_JAR" -o /dev/null -w '%{http_code}' "$BASE/api/portal/tickets" \
  -H "X-Portal-Secret: $SECRET")"
[ "$code" = "200" ] && pass "with the cookie → 200" || fail "with the cookie → $code (expected 200)"

echo "-- 5. the second gate still holds --"
code="$(curl -s -m 10 -b "$COOKIE_JAR" -o /dev/null -w '%{http_code}' "$BASE/api/portal/tickets" \
  -H "X-Portal-Secret: wrong")"
[ "$code" = "401" ] && pass "wrong portal secret → 401" || fail "wrong portal secret → $code (expected 401)"

echo "-- 6. a tampered token is rejected --"
tampered="${LINK%?}X"
location="$(curl -s -m 10 -o /dev/null -D - "$tampered" | grep -i '^location:' | tr -d '\r')"
case "$location" in
  *lien-invalide*) pass "tampered token → error redirect" ;;
  *"/requests"*)   fail "tampered token was accepted" ;;
  *)               fail "tampered token: unexpected response ($location)" ;;
esac

echo "-----------------------------------------------------------------"
if [ "$fails" -eq 0 ]; then
  echo "all checks passed"
  exit 0
fi
echo "$fails check(s) failed"
[ -n "${LINK:-}" ] && echo "(link used: ${LINK:0:80}...)"
exit 1
