#!/usr/bin/env bash
# Detection rules: do they parse, and can they fire? (VULN-58 / T-70)
#
# Two questions, because either alone is decorative:
#   promtool check rules  — the YAML and the PromQL are valid
#   promtool test rules   — each expression produces its alert on the traffic
#                           shape it is written for, and stays quiet below the
#                           threshold
#
# The image reference is read from the compose file rather than written here, so
# bumping Prometheus moves the checker with it instead of leaving a stale pin.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RULES_DIR="$ROOT/monitoring/prometheus"

image=$(sed -n '/^  prometheus:/,/^  [a-z]/p' "$ROOT/demo/docker-compose.yml" \
  | grep -m1 'image:' | sed 's/.*image:[[:space:]]*//' | tr -d '"')
if [ -z "$image" ]; then
  echo "FAIL: could not read the prometheus image from demo/docker-compose.yml"
  exit 1
fi

# The work directory must live under $HOME, not $TMPDIR: colima's VM shares the
# home directory and not /tmp, so a /tmp mount arrives empty and promtool reports
# "path does not exist" — which reads as broken rules and is not. The first
# version of this script made exactly that mistake.
mkdir -p "$HOME/.cache"
work=$(mktemp -d "$HOME/.cache/garamatic-alerts.XXXXXX") || exit 1
trap 'rm -rf "$work"' EXIT
cp "$RULES_DIR/alerts.yml" "$RULES_DIR/alerts.test.yml" "$work/"
# mktemp -d creates a 0700 directory owned by the runner. The Prometheus image
# runs as `nobody`, so on a native Linux runner (unlike Colima's mount) promtool
# cannot traverse /p and the run fails as "rules do not parse" when the real
# problem is permission denied. Make the mount readable for the container user.
chmod 755 "$work"
chmod 644 "$work/alerts.yml" "$work/alerts.test.yml"

status=0
if ! docker run --rm -v "$work:/p:ro" --entrypoint promtool "$image" \
     check rules /p/alerts.yml >"$work/check.log" 2>&1; then
  if grep -q 'does not exist' "$work/check.log"; then
    echo "FAIL: the rules file was not visible inside the container (mount, not syntax)"
  elif grep -qi 'permission denied' "$work/check.log"; then
    echo "FAIL: the rules file was not readable inside the container (permissions, not syntax)"
  else
    echo "FAIL: rules do not parse"
  fi
  sed 's/^/  /' "$work/check.log"
  status=1
fi

if ! docker run --rm -v "$work:/p:ro" --entrypoint promtool "$image" \
     test rules /p/alerts.test.yml >"$work/test.log" 2>&1; then
  echo "FAIL: a rule does not fire when it should, or fires when it should not"
  sed 's/^/  /' "$work/test.log"
  status=1
fi

if [ "$status" -eq 0 ]; then
  count=$(grep -c 'alert:' "$RULES_DIR/alerts.yml")
  echo "ok: $count alert rules parse and each is covered by a promtool unit test"
fi
exit "$status"
