#!/usr/bin/env bash
# Prove the harness checker fails when the harness cannot run.
#
# Usage: security-review/proofs/mutation-vuln-75.sh
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."

FILE=integration-tests/docker/docker-compose.test.yml
BACKUP="$(mktemp)"
cp "$FILE" "$BACKUP"
fail=0

check() {
  if python3 bin/check-integration-harness.py >/dev/null 2>&1; then
    echo "  FAIL $1 — VULN-75 stayed CLOSED"
    fail=1
  else
    echo "  ok   $1 -> $(python3 bin/check-integration-harness.py 2>&1 | head -1 | cut -c1-110)"
  fi
}

restore() {
  cp "$BACKUP" "$FILE"
  cmp -s "$BACKUP" "$FILE" || { echo "  RESTORE MISMATCH"; fail=1; }
}

echo "== VULN-75: the harness must be able to start =="
python3 - "$FILE" 1 <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
new = s.replace(
    'test: ["CMD-SHELL", "curl -sf http://localhost:8069/web > /dev/null 2>&1"]',
    'test: ["CMD", "wget", "-qO-", "http://localhost:8069/"]',
)
assert new != s
open(p, "w").write(new)
PY
check "M1 the odoo healthcheck goes back to a binary the image lacks"
restore

python3 - "$FILE" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
needle = '      - RabbitMQ__UserName=${RABBITMQ_USER:?RABBITMQ_USER must be set (run \'make secrets\')}\n      - RabbitMQ__Password=${RABBITMQ_PASSWORD:?RABBITMQ_PASSWORD must be set (run \'make secrets\')}\n      # The suite injects synthetic events'
assert needle in s
s = s.replace(needle, '      # The suite injects synthetic events')
open(p, "w").write(s)
PY
check "M2 the gatekeeper loses its broker credentials"
restore

echo
if python3 bin/check-integration-harness.py >/dev/null 2>&1; then
  echo "  ok   the restored harness passes again"
else
  echo "  FAIL the restored harness does not pass"; fail=1
fi

rm -f "$BACKUP"
exit "$fail"
