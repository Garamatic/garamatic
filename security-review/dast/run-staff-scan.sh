#!/usr/bin/env bash
# Authenticated active scan of the ticket-masala STAFF surface.
#
# Why a proxy: ZAP's own authentication failed twice against this app (documented in
# active-scan.md). A `replacer` job only replaces headers that are already present, and
# the spider never sends `Cookie`; the form-authentication job needs the antiforgery
# field substituted from the login page. Rather than keep fighting that, the session is
# injected on the wire by `auth-proxy.py`, which sits on the compose network next to
# the app and adds the cookie to every upstream request. ZAP then scans the proxy and
# never has to understand the login form at all.
#
# Safety: the cookie is written under ~/.cache (never the repo), mounted read-only into
# the proxy, and never printed. The proxy publishes no port. Both containers are
# removed on exit.
#
# WARNING — this scan WRITES. An active scan sends POST/PUT/DELETE to every endpoint it
# can reach, and against ticket-masala that creates and deletes records: a full run
# created 812 work items and deleted the 7 seeded projects. Only run it against a
# disposable demo database, and re-seed afterwards (the DB lives in the container layer,
# so `docker compose up -d --force-recreate ticket-masala` gives you a fresh seed).
#
# Usage: ./security-review/dast/run-staff-scan.sh
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
DAST="$REPO/security-review/dast"
OUT="$DAST/results/zap-staff-active"
CACHE="$HOME/.cache/garamatic-dast"
BASE="http://localhost:8085"
NETWORK="garamatic_app"
ZAP_IMAGE="ghcr.io/zaproxy/zaproxy:stable"

fail() { echo "❌ $*" >&2; exit 1; }

command -v docker >/dev/null || fail "docker not found"
docker inspect garamatic_demo_ticket_masala >/dev/null 2>&1 || fail "ticket-masala is not running — make up first"
[ -f "$REPO/.env" ] || fail ".env not found — make secrets first"

set -a; . "$REPO/.env"; set +a
[ -n "${MASALA_SEEDED_ADMIN_PASSWORD:-}" ] || fail "MASALA_SEEDED_ADMIN_PASSWORD not set in .env"

mkdir -p "$OUT" "$CACHE"; chmod 700 "$CACHE"

cleanup() {
    docker rm -f dast-authproxy >/dev/null 2>&1
    rm -f "$CACHE/session.cookie"
}
trap cleanup EXIT

echo "→ obtaining a staff session"
JAR="$(mktemp)"
TOKEN=$(curl -s -c "$JAR" "$BASE/Identity/Account/Login" \
    | grep -oE 'name="__RequestVerificationToken"[^>]*value="[^"]*"' \
    | sed -E 's/.*value="([^"]*)"/\1/')
[ -n "$TOKEN" ] || fail "could not read the antiforgery token from the login page"

STATUS=$(curl -s -o /dev/null -w '%{http_code}' -b "$JAR" -c "$JAR" -X POST "$BASE/Identity/Account/Login" \
    --data-urlencode "Input.Email=${MASALA_SEEDED_ADMIN_EMAIL:-gustave@desgoffe.gov}" \
    --data-urlencode "Input.Password=$MASALA_SEEDED_ADMIN_PASSWORD" \
    --data-urlencode "Input.RememberMe=false" \
    --data-urlencode "__RequestVerificationToken=$TOKEN")
[ "$STATUS" = "302" ] || { rm -f "$JAR"; fail "login returned $STATUS (expected 302) — check the seeded credentials"; }

python3 - "$JAR" "$CACHE/session.cookie" <<'PY' || { rm -f "$JAR"; fail "could not extract the session cookie"; }
import sys
value = None
for line in open(sys.argv[1]):
    if ".AspNetCore.Identity.Application" in line:
        parts = line.rstrip("\n").split("\t")
        if len(parts) >= 7:
            value = parts[5] + "=" + parts[6]
if not value:
    sys.exit(1)
open(sys.argv[2], "w").write(value + "\n")
PY
rm -f "$JAR"
chmod 644 "$CACHE/session.cookie"

echo "→ starting the cookie-injecting proxy"
docker rm -f dast-authproxy >/dev/null 2>&1
docker run -d --name dast-authproxy --network "$NETWORK" \
    -v "$DAST/auth-proxy.py:/app/proxy.py:ro" \
    -v "$CACHE:/run/secrets:ro" \
    -e PYTHONUNBUFFERED=1 \
    -e TARGET=http://ticket-masala:8080 \
    -e COOKIE_FILE=/run/secrets/session.cookie \
    python:3.12-slim-bookworm python -u /app/proxy.py >/dev/null || fail "proxy failed to start"

sleep 3
docker logs dast-authproxy 2>&1 | grep -q "listening" || {
    docker logs dast-authproxy >&2
    fail "proxy did not report that it is listening (is the cookie file present?)"
}

echo "→ running the active scan against the proxy (~10 min)"
docker rm -f zap-staff >/dev/null 2>&1
docker run --name zap-staff --network "$NETWORK" \
    -v "$DAST:/zap/plans:ro" \
    -v "$OUT:/zap/wrk:rw" \
    "$ZAP_IMAGE" zap.sh -cmd -autorun /zap/plans/zap-active-auth-staff.yaml

docker rm -f zap-staff >/dev/null 2>&1
[ -f "$OUT/zap-staff-active.json" ] || fail "the scan produced no report"

echo
echo "→ triage"
python3 - "$OUT/zap-staff-active.json" <<'PY'
import collections, json, sys
alerts = [a for s in json.load(open(sys.argv[1])).get("site", []) for a in s.get("alerts", [])]
def risk(a): return (a.get("riskdesc") or "").split(" ")[0]
print("alert types:", len(alerts), "|", dict(collections.Counter(risk(a) for a in alerts)))
for a in alerts:
    if risk(a) in ("High", "Medium"):
        print(f"  {risk(a):<7} {a.get('name')[:60]:<60} x{len(a.get('instances', []))}")
PY
echo
echo "⚠  This scan writes. Re-seed before demoing:"
echo "   docker compose -f demo/docker-compose.yml --env-file .env up -d --force-recreate ticket-masala"
