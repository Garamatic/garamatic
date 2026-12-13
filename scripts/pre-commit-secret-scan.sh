#!/usr/bin/env bash
# ═══════════════════════════════════════════════════════════════════════════
# Pre-commit hook: secret scan
# ═══════════════════════════════════════════════════════════════════════════
# VULN-01 in the security review was an OpenAI key committed to ticket-masala
# and left in history after the file was deleted from HEAD. Removing a file does
# not remove a secret; only a scan at the point of commit does.
#
# Scope: the staged diff of the root repo and of every submodule. The scanner
# reads staged blobs, so a secret is caught before it becomes a commit — the one
# moment where the history is still clean.
#
# `gitleaks` is optional: if it is not installed the hook says so and passes,
# rather than silently claiming protection it did not provide.
# ═══════════════════════════════════════════════════════════════════════════
set -uo pipefail

if ! command -v gitleaks >/dev/null 2>&1; then
  echo "⚠️  gitleaks not installed — secret scan skipped."
  echo "    Install it (brew install gitleaks) to get VULN-01 protection."
  exit 0
fi

ROOT="$(git rev-parse --show-toplevel 2>/dev/null || echo .)"
FAILED=0
SCANNED=0

scan() {
  local dir="$1" label="$2"
  # `gitleaks git --staged` only works inside a repository with an index.
  [ -d "$dir/.git" ] || [ -f "$dir/.git" ] || return 0
  if ! ( cd "$dir" && git diff --cached --quiet 2>/dev/null ); then
    SCANNED=$((SCANNED + 1))
    if ( cd "$dir" && gitleaks git --staged --redact --no-banner --verbose . >/dev/null 2>&1 ); then
      :
    else
      echo "❌ Secret detected in staged changes: $label"
      ( cd "$dir" && gitleaks git --staged --redact --no-banner --verbose . 2>&1 | sed 's/^/    /' | head -20 )
      FAILED=1
    fi
  fi
}

scan "$ROOT" "root"

for sub in ticket-masala agentic-service garamatic-web masala-web mailing-service \
          odoo-integration integration-contracts; do
  [ -e "$ROOT/$sub/.git" ] && scan "$ROOT/$sub" "$sub"
done

if [ "$FAILED" -ne 0 ]; then
  cat <<'MSG'

A staged change contains a credential.

  1. Rotate the credential first — a commit is not the only copy.
  2. Remove it from the change, and use an environment variable instead.
  3. If it was already committed, the history needs rewriting
     (security-review/proofs/vuln_01_rewrite_plan.sh explains how).
MSG
  exit 1
fi

[ "$SCANNED" -eq 0 ] && echo "✓ secret scan: nothing staged" || echo "✓ secret scan: $SCANNED repo(s) clean"
exit 0
