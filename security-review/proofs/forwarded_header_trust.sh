#!/usr/bin/env bash
# VULN-62: an empty ForwardedHeaders trust list is not "trust nobody".
#
# The code cleared KnownProxies and KnownIPNetworks and said in a comment that
# this made a caller's X-Forwarded-For inert. Measured, the opposite was true:
# with both lists empty the middleware applies the headers from any peer, so a
# caller chose the client address — and every rate limiter partitions on it.
#
# The observable is the address the application itself logs
# ("Rejected portal login token from …"), which is Connection.RemoteIpAddress
# *after* forwarded-header processing:
#
#   A. no proxy named            + X-Forwarded-For -> app sees its peer      (ignored)
#   B. the peer named            + X-Forwarded-For -> app sees the header    (honoured)
#   C. a different proxy named   + X-Forwarded-For -> app sees its peer      (ignored)
#
# A and C are what make B meaningful: A is the fixed default, C proves the list
# constrains trust rather than being decoration. The Secure-cookie behaviour
# follows from the same middleware (Request.IsHttps), recorded in RUNTIME §23.
#
# Usage: ./security-review/proofs/forwarded_header_trust.sh
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SECRET="forwarded-proof-secret"
SESSION_KEY="00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff"
FORGED="203.0.113.7"
RUN="$(mktemp -d)"
PID=""

cleanup() {
  [ -n "$PID" ] && kill "$PID" 2>/dev/null
  [ -n "$PID" ] && wait "$PID" 2>/dev/null
  rm -rf "$RUN"
}
trap cleanup EXIT

fails=0
pass() { printf '  ok   %s\n' "$1"; }
fail() { printf '  FAIL %s\n' "$1"; fails=$((fails + 1)); }

echo "== VULN-62: does an empty trust list really ignore X-Forwarded-For? =="

export PATH="$HOME/.dotnet:$PATH"
if ! command -v dotnet >/dev/null 2>&1; then
  echo "  skip: dotnet not on PATH"; exit 2
fi

echo "-- building (quiet) --"
if ! ( cd "$REPO/ticket-masala" && dotnet build -v q --nologo >"$RUN/build.log" 2>&1 ); then
  echo "  build failed:"; tail -5 "$RUN/build.log"; exit 2
fi

DLL="$REPO/ticket-masala/src/TicketMasala.Web/bin/Debug/net10.0/TicketMasala.Web.dll"

# $1 = port, $2 = log, rest = extra env assignments. One instance at a time:
# starting two concurrently produced a wrong verdict once, which cost a pass.
seen_address() {
  local label=$1 port=$2; shift 2
  local log="$RUN/$label.log"

  (
    cd "$REPO/ticket-masala/src/TicketMasala.Web" || exit 1
    exec env \
      ASPNETCORE_ENVIRONMENT=Development \
      ConnectionStrings__DefaultConnection="Data Source=$RUN/$label.db" \
      Portal__Secret="$SECRET" \
      Portal__SessionKey="$SESSION_KEY" \
      Portal__PublicBaseUrl="http://127.0.0.1:$port" \
      "$@" \
      dotnet "$DLL" --urls "http://127.0.0.1:$port"
  ) >"$log" 2>&1 &
  PID=$!

  local up=""
  for _ in $(seq 1 60); do
    if [ "$(curl -s -m 2 -o /dev/null -w '%{http_code}' "http://127.0.0.1:$port/api/portal/health" 2>/dev/null)" = "200" ]; then up="yes"; break; fi
    sleep 2
  done
  if [ -z "$up" ]; then echo "no-instance"; tail -3 "$log" >&2; return; fi

  curl -s -m 10 -o /dev/null \
    -H "X-Portal-Secret: $SECRET" -H "X-Forwarded-For: $FORGED" \
    "http://127.0.0.1:$port/api/portal/session/verify?t=bogus" 2>/dev/null
  sleep 1

  grep -o 'Rejected portal login token from .*' "$log" | tail -1 | awk '{print $NF}' | tr -d '\r'
  kill "$PID" 2>/dev/null; wait "$PID" 2>/dev/null; PID=""
}

echo "-- A: no proxy named (the shipped default) --"
a="$(seen_address default 5421)"
[ "$a" = "127.0.0.1" ] \
  && pass "X-Forwarded-For is ignored: the app sees its own peer ($a)" \
  || fail "expected 127.0.0.1, got '${a:-nothing}'"

echo "-- B: the peer named as a proxy --"
b="$(seen_address peer 5422 "ForwardedHeaders__KnownProxies__0=127.0.0.1")"
[ "$b" = "$FORGED" ] \
  && pass "a named proxy's X-Forwarded-For is honoured ($b)" \
  || fail "expected $FORGED, got '${b:-nothing}'"

echo "-- C: a different address named as the proxy --"
c="$(seen_address other 5423 "ForwardedHeaders__KnownProxies__0=192.0.2.9")"
[ "$c" = "127.0.0.1" ] \
  && pass "an unnamed peer is still ignored, so the list constrains trust ($c)" \
  || fail "expected 127.0.0.1, got '${c:-nothing}'"

echo
if [ "$fails" -eq 0 ]; then
  echo "pass: no named proxy means the header is ignored; a named one is honoured"
  exit 0
fi
echo "fail=$fails"
exit 1
