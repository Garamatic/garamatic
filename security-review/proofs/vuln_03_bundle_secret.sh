#!/usr/bin/env bash
# Proof for VULN-03: VITE_-prefixed secrets are inlined into the public bundle.
#
# The portal reads `import.meta.env.VITE_PORTAL_SECRET` (DashboardPage.tsx:93) and
# sends it as the `X-Portal-Secret` header (:198). Vite substitutes every
# VITE_-prefixed variable at build time, so the value ends up in a static asset
# that any visitor can download.
#
# This script builds the portal with a *canary* value and shows it in dist/.
# It never touches a real credential, and it does not run the app.
#
# Usage: ./security-review/proofs/vuln_03_bundle_secret.sh
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PORTAL="$REPO/portal"
CANARY="canary-portal-secret-do-not-use-$(date +%s)"
STATUS=0

echo "== VULN-03: client-bundled secret =="
echo "canary: $CANARY"

if [ ! -d "$PORTAL/node_modules" ]; then
  echo "-- installing portal deps (npm ci) --"
  ( cd "$PORTAL" && npm ci --silent ) || { echo "npm ci failed"; exit 2; }
fi

echo "-- building portal with the canary in the environment --"
( cd "$PORTAL" && VITE_PORTAL_SECRET="$CANARY" npm run build --silent ) >/dev/null 2>&1
if [ ! -d "$PORTAL/dist" ]; then
  echo "build produced no dist/ — cannot conclude"; exit 2
fi

echo "-- grepping the built assets for the canary --"
HIT=$(grep -rl "$CANARY" "$PORTAL/dist" 2>/dev/null | head -5)
if [ -n "$HIT" ]; then
  echo "OPEN: the secret is present in the shipped bundle:"
  # shellcheck disable=SC2086
  echo "$HIT" | sed "s|$PORTAL/||"
  echo "anyone can read it:"
  echo "  grep -ro '$CANARY' dist/"
  STATUS=0
else
  echo "CLOSED: canary not found in dist/ (secret no longer inlined)"
  STATUS=1
fi

# Also show the header literal, which identifies the call site in the bundle.
if grep -rq "X-Portal-Secret" "$PORTAL/dist" 2>/dev/null; then
  echo "note: the 'X-Portal-Secret' header name is itself shipped in the bundle"
fi

# Leave the worktree as we found it.
( cd "$PORTAL" && rm -rf dist )
exit $STATUS
