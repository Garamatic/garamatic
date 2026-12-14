#!/usr/bin/env bash
# Secret scan with two scopes, because they answer two different questions.
#
#   range   (default) — did the work being delivered introduce a secret? Scans
#           the commits this branch has that origin/main does not.
#   history — does the whole history contain anything other than the two dead
#           demo literals VULN-01 is open about? Any *other* secret in history
#           is a new reason to rewrite, so it fails.
#
# Neither scope may quietly pass: `--selftest` plants a fake key in a throwaway
# repository and fails unless the scan reports it.
#
# Usage: bin/secret-scan.sh [range|history|--selftest]
# Exit: 0 clean, 1 a secret was found, 2 gitleaks is not installed.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="$REPO/.gitleaks.toml"

# The two literals VULN-01 records: a documented demo key and a companion secret,
# both dead in the tree and alive in older commits. They are why the finding is
# open, so `history` must *see* them and must not tolerate anything else.
KNOWN_LITERALS=("demo-api-key" "garamatic-agentic-secret-key")

command -v gitleaks >/dev/null 2>&1 || {
  echo "gitleaks is not installed; the secret gate cannot run" >&2
  exit 2
}

# No --redact: the history mode has to compare the matched value against the two
# known literals, and a redacted report compares "REDACTED" with everything. The
# script never prints a Secret, only rule, file and line.
scan() {  # scan <log-opts> <output-json>
  local opts="$1" out="$2"
  gitleaks detect --no-banner -c "$CONFIG" -f json -r "$out" \
    --log-opts="$opts" >/dev/null 2>&1 || true
  [ -f "$out" ] || printf '[]' >"$out"
}

mode="${1:-range}"
case "$mode" in
  range)
    out="$(mktemp)"
    scan "origin/main..HEAD" "$out"
    count="$(python3 -c "import json,sys;print(len(json.load(open(sys.argv[1]))))" "$out")"
    if [ "$count" != "0" ]; then
      python3 - "$out" <<'PY'
import json, sys
for finding in json.load(open(sys.argv[1])):
    print(f"  {finding['RuleID']}: {finding['File']}:{finding['StartLine']}")
PY
      echo "FAIL $count secret(s) in commits not yet on origin/main" >&2
      exit 1
    fi
    ahead="$(git -C "$REPO" rev-list --count origin/main..HEAD)"
    if [ "$ahead" = "0" ]; then
      # An empty range scans nothing, and "no secret in 0 commits" reads like a pass over
      # work that was actually checked. The range is empty whenever the branch has already
      # been published — which happens in this checkout, by a route nobody here identified
      # (two pushes on 2026-12-14, 14 and 2 minutes after their commits, with no push in any
      # command this repository runs). Say it plainly and send the reader to the scope that
      # does cover the repository.
      echo "ok: nothing to scan in range scope — HEAD is already on origin/main; run 'bin/secret-scan.sh history' for the committed tree"
    else
      echo "ok: no secret in $ahead deliverable commits"
    fi
    rm -f "$out"
    ;;

  history)
    out="$(mktemp)"
    scan "" "$out"
    python3 - "$out" "${KNOWN_LITERALS[@]}" <<'PY'
import json
import sys

findings = json.load(open(sys.argv[1]))
known = set(sys.argv[2:])
unexpected = [f for f in findings if f.get("Secret") not in known]
for finding in findings:
    tag = "known (VULN-01)" if finding.get("Secret") in known else "UNEXPECTED"
    print(f"  {tag:17} {finding['RuleID']:18} {finding['File']}:{finding['StartLine']}")

if unexpected:
    print(f"FAIL {len(unexpected)} secret(s) in history that VULN-01 does not account for",
          file=sys.stderr)
    sys.exit(1)

print(f"ok: {len(findings)} historical hit(s), all the two dead demo literals VULN-01 "
      f"removes (history rewrite still outstanding)")
PY
    rm -f "$out"
    ;;

  --selftest)
    # A gate nobody has seen fail is a gate nobody knows works. Plant a key the
    # default ruleset knows and require the scan to report it, in a throwaway
    # repository so nothing here is touched.
    tmp="$(mktemp -d)"
    trap 'rm -rf "$tmp"' EXIT
    git -C "$tmp" init -q
    git -C "$tmp" config user.email selftest@example.invalid
    git -C "$tmp" config user.name selftest
    # Assembled at runtime so this file is not itself a finding. Mixed case and
    # digits because the rules' entropy test rejects a run of one character.
    key="sk-$(printf 'A1b2C3d4E5f6G7h8I9j0K1l2M3n4O5p6Q7r8S9t0U1v2')"
    printf 'OPENAI_API_KEY=%s\n' "$key" >"$tmp/app.env"

    out="$tmp/report.json"
    gitleaks detect --no-banner --no-git --source "$tmp" -c "$CONFIG" \
      -f json -r "$out" >/dev/null 2>&1 || true
    hit="$(python3 -c "
import json
print(len(json.load(open('$out'))) if __import__('os').path.getsize('$out') else 0)")"
    if [ "$hit" = "0" ]; then
      echo "FAIL the canary key was not reported: the scan cannot fail" >&2
      exit 1
    fi
    echo "ok: canary planted in a throwaway repo is reported ($hit finding(s))"
    ;;

  *)
    echo "usage: $0 [range|history|--selftest]" >&2
    exit 2
    ;;
esac
