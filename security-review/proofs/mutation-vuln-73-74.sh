#!/usr/bin/env bash
# Prove each ingestion-boundary assertion can fail.
#
# A check that has never failed is not evidence, and this review has shipped
# three rows that were green because they matched a *name* rather than a
# binding. Every mutation below removes the property the row claims, and the row
# must go red for the stated reason.
#
# Restores from a byte-copy, never `git checkout --`: an earlier wave used the
# latter and silently discarded the uncommitted change under test, which then
# looked like a defect in the code.
#
# Usage: security-review/proofs/mutation-vuln-73-74.sh
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."

CHECK="python3 bin/check-ingestion-boundary.py"
BACKUP_DIR="$(mktemp -d)"
fail=0

backup() { cp "$1" "$BACKUP_DIR/$(echo "$1" | tr '/' '_')"; }
restore() {
  local src="$1" copy="$BACKUP_DIR/$(echo "$1" | tr '/' '_')"
  cp "$copy" "$src"
  cmp -s "$copy" "$src" || { echo "  RESTORE MISMATCH for $src"; fail=1; }
}

expect_fail() {
  local id="$1" label="$2"
  local out
  out=$($CHECK --id "$id" 2>&1)
  if [ $? -eq 0 ]; then
    echo "  FAIL $label — $id stayed CLOSED"
    fail=1
  else
    echo "  ok   $label -> $(printf '%s' "$out" | head -1 | cut -c1-110)"
  fi
}

mutate() {  # mutate <file> <python-substitution-expr>
  python3 - "$1" "$2" <<'PY'
import sys
path, expr = sys.argv[1], sys.argv[2]
s = open(path).read()
new = eval(expr, {}, {"s": s})
assert new != s, "mutation changed nothing"
open(path, "w").write(new)
PY
}

for f in portal/nginx.conf demo/docker-compose.yml ticket-masala/src/GatekeeperApi/Program.cs demo/rabbitmq/init-permissions.sh; do
  backup "$f"
done

echo "== VULN-73: the portal must not hold or forward the machine credential =="
mutate portal/nginx.conf 's.replace("    location ^~ /api/ {\n        return 404;\n    }", "    location /api/ {\n        set \$gatekeeper http://gatekeeper-api:8080;\n        proxy_pass \$gatekeeper;\n        proxy_set_header X-Api-Key \"\${GATEKEEPER_API_KEY}\";\n    }")'
expect_fail VULN-73 "M1 the portal proxies /api/ and injects the key again"
restore portal/nginx.conf

mutate portal/nginx.conf 's.replace("location ^~ /api/ {\n        return 404;", "location ^~ /api/ {\n        return 200;")'
expect_fail VULN-73 "M2 /api/ answers 200 instead of 404"
restore portal/nginx.conf

mutate demo/docker-compose.yml 's.replace("      # No gatekeeper key here on purpose: the portal is a public web server and\n      # must not hold a credential that can publish events (VULN-73).\n", "      - GATEKEEPER_API_KEY=\${GATEKEEPER_API_KEY:?x}\n")'
expect_fail VULN-73 "M3 the portal is handed the gatekeeper key again"
restore demo/docker-compose.yml

echo
echo "== VULN-74: the ingestion contract is declared and enforced =="
mutate ticket-masala/src/GatekeeperApi/Program.cs 's.replace("                        return Results.BadRequest(new\n                        {\n                            error = $\"event_type", "                        return Results.Accepted(new\n                        {\n                            error = $\"event_type")'
expect_fail VULN-74 "M4 a refused event type answers 202 instead of 400"
restore ticket-masala/src/GatekeeperApi/Program.cs

mutate ticket-masala/src/GatekeeperApi/Program.cs 's.replace("new HashSet<string>([\"ticket.created\", \"ticket.resolved\"], StringComparer.OrdinalIgnoreCase)", "new HashSet<string>([\"ticket.created\", \"ticket.resolved\", \"payment.received\"], StringComparer.OrdinalIgnoreCase)")'
expect_fail VULN-74 "M5 the default set grows a financial event type"
restore ticket-masala/src/GatekeeperApi/Program.cs

mutate ticket-masala/src/GatekeeperApi/Program.cs 's.replace("var configuredEventTypes = builder.Configuration[\"Gatekeeper:AllowedEventTypes\"];", "var configuredEventTypes = builder.Configuration[\"Gatekeeper:AllowedEventTypes\"] ?? \"\";")'
expect_fail VULN-74 "M6 absent and empty configuration are merged"
restore ticket-masala/src/GatekeeperApi/Program.cs

mutate demo/rabbitmq/init-permissions.sh 's.replace("^event\\.(email\\.send|invoice\\.create_requested|invoice\\.created|invoice\\.overdue|payment\\.received|ticket\\.assigned|ticket\\.created|ticket\\.resolved|user\\.created)$", "^event\\.(ticket|invoice|payment)\\..*$")'
expect_fail VULN-74 "M7 the broker grant widens past the declared contract"
restore demo/rabbitmq/init-permissions.sh

echo
echo "== the unmutated tree must be green again =="
if $CHECK >/dev/null 2>&1; then echo "  ok   both properties hold after restore"; else echo "  FAIL tree did not return to green"; fail=1; fi

rm -rf "$BACKUP_DIR"
exit "$fail"
