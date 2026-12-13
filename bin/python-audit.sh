#!/usr/bin/env bash
# Python dependency audit for agentic-service, from the lockfile.
#
# `uv.lock` pins the tree but nothing checked it: the review reported "pinned, no
# scanner" for four waves. First run found 23 of 141 packages carrying 97
# advisories — starlette, mcp, pyjwt, python-multipart, cryptography, urllib3
# among them.
#
# Auditing the *lockfile* rather than an installed venv means this works in CI
# with nothing but uv, and cannot drift from what ships. `--no-emit-project`
# drops the `-e .` editable line and `--no-dev` the test-only packages; the
# `--hash` continuations are stripped because pip-audit cannot audit a file with
# hashes and an editable requirement together.
#
# Exit codes: 0 = clean, 1 = advisories found, 2 = tooling/export unavailable.
#
# Usage: bin/python-audit.sh [service-dir]      (default agentic-service)
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SERVICE="${1:-agentic-service}"
DIR="$REPO/$SERVICE"

[ -f "$DIR/uv.lock" ] || { echo "no uv.lock in $SERVICE"; exit 2; }

if ! command -v pip-audit >/dev/null 2>&1; then
  cat >&2 <<'MSG'
pip-audit not found.

The nixpkgs build is broken on this host (its bundled pip-api shells out to
`python -m pip`, which the nix python does not provide), so install it into a
user prefix instead:

  uv tool install pip-audit
MSG
  exit 2
fi

command -v uv >/dev/null 2>&1 || { echo "uv is required to export the lockfile"; exit 2; }

REQ="$(mktemp)"
trap 'rm -f "$REQ"' EXIT

( cd "$DIR" && uv export --frozen --no-dev --no-emit-project --format requirements-txt ) \
  | grep -v '^    --hash' | grep -v '^#' | grep -v '^$' > "$REQ"

if [ ! -s "$REQ" ]; then
  echo "could not export requirements from $SERVICE/uv.lock"
  exit 2
fi

echo "== pip-audit against $SERVICE/uv.lock ($(grep -c '==' "$REQ") pinned packages) =="
if pip-audit -r "$REQ" --progress-spinner off "$@"; then
  exit 0
fi
echo
echo "Fix with: (cd $SERVICE && uv lock --upgrade && uv sync --extra dev && pytest)"
echo "Then re-run this script. If an upgrade breaks the API, pin a constraint in"
echo "pyproject.toml with a comment naming the break — see the mcp<2 pin."
exit 1
