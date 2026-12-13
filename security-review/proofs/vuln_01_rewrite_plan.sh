#!/usr/bin/env bash
# VULN-01 — rehearsal for removing the leaked key from git history.
#
# This script is deliberately **non-destructive**: it clones `ticket-masala` into
# a temporary directory, rewrites *that* clone, and proves the key is gone. It
# never touches the working repository, never pushes, and never deletes a ref.
#
# The real rewrite is a repository-owner action. Removing a secret from history
# is irreversible for every clone and every branch: it re-writes commit ids,
# breaks open pull requests, and requires everyone to re-clone. It also does not
# fix the leak — only **revocation** does that. Do this in order:
#
#   1. Revoke the key in the provider console.                        (owner)
#   2. Run this rehearsal and read its output.                        (anyone)
#   3. Run the printed commands on the real clone, then force-push.   (owner)
#   4. Announce: every collaborator re-clones; old clones are stale.  (owner)
#
# Usage: ./security-review/proofs/vuln_01_rewrite_plan.sh
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SOURCE="$REPO/ticket-masala"
LEAK_PATH="IT-Project2526/LocalCache.cs"
WORK="$(mktemp -d)"
CLONE="$WORK/ticket-masala"
trap 'rm -rf "$WORK"' EXIT

fails=0
pass() { printf '  ok   %s\n' "$1"; }
fail() { printf '  FAIL %s\n' "$1"; fails=$((fails + 1)); }

echo "== VULN-01: history-rewrite rehearsal (non-destructive) =="

if ! command -v gitleaks >/dev/null 2>&1; then
  echo "  skip: gitleaks not installed"; exit 2
fi
if ! command -v git-filter-repo >/dev/null 2>&1; then
  echo "  skip: git-filter-repo not installed (pip install git-filter-repo)"; exit 2
fi
[ -d "$SOURCE/.git" ] || [ -f "$SOURCE/.git" ] || { echo "  skip: ticket-masala not checked out"; exit 2; }

echo "-- 1. the key is present in the source history --"
before="$( cd "$SOURCE" && gitleaks git --redact --no-banner -f json -r "$WORK/before.json" . >/dev/null 2>&1; \
           jq '[.[] | select(.RuleID=="openai-api-key")] | length' "$WORK/before.json" 2>/dev/null || echo 0 )"
[ "${before:-0}" -gt 0 ] && pass "$before openai-api-key hit(s) in history" \
  || fail "expected at least one hit; the finding may already be resolved"

echo "-- 2. rewrite a throwaway clone --"
git clone -q --no-hardlinks "$SOURCE" "$CLONE" 2>/dev/null || { echo "  clone failed"; exit 2; }
commits_before="$(git -C "$CLONE" rev-list --count --all)"
( cd "$CLONE" && git filter-repo --force --invert-paths --path "$LEAK_PATH" >/dev/null 2>&1 )
[ -d "$CLONE/.git" ] && pass "clone rewritten ($commits_before commits re-hashed)" || fail "rewrite did not produce a repo"

echo "-- 3. the key is gone from the rewritten history --"
after="$( cd "$CLONE" && gitleaks git --redact --no-banner -f json -r "$WORK/after.json" . >/dev/null 2>&1; \
          jq '[.[] | select(.RuleID=="openai-api-key")] | length' "$WORK/after.json" 2>/dev/null || echo 0 )"
[ "${after:-1}" -eq 0 ] && pass "0 openai-api-key hits after the rewrite" \
  || fail "$after hit(s) still present after the rewrite"

echo "-- 4. the deleted path is gone, the rest of the history is intact --"
if git -C "$CLONE" log --all --oneline -- "$LEAK_PATH" | grep -q .; then
  fail "$LEAK_PATH still reachable in the rewritten history"
else
  pass "$LEAK_PATH no longer reachable"
fi
tree_files="$(git -C "$CLONE" ls-tree -r HEAD --name-only | wc -l | tr -d ' ')"
[ "${tree_files:-0}" -gt 100 ] && pass "HEAD tree still has $tree_files files" \
  || fail "HEAD tree looks damaged ($tree_files files)"

cat <<EOF

-----------------------------------------------------------------
Rehearsal result: ${after:-?} hit(s) after rewrite (expected 0).

The real rewrite, for the repository owner — after revoking the key:

  cd ticket-masala
  git status                     # must be clean; commit or stash first
  git clone --no-local . ../ticket-masala-clean
  cd ../ticket-masala-clean
  git filter-repo --invert-paths --path "$LEAK_PATH"
  gitleaks git --redact .        # must report 0
  git remote add origin <the real remote>
  git push --force --all origin
  git push --force --tags origin

Then tell every collaborator to re-clone, and treat any existing clone as
containing the credential. Force-pushing without step 1 changes nothing: the key
is still live.
EOF

[ "$fails" -eq 0 ] && exit 0
echo "$fails check(s) failed"
exit 1
