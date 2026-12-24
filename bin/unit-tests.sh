#!/usr/bin/env bash
# Run every service's fast test suite. Used by `just unit` and by the CI
# workflow, so local and pipeline cannot drift into two different gates.
#
# Every suite runs even when an earlier one fails: the point is the whole
# picture, and a CI log that stops at the first failure hides the second.
# Exit status is 0 only if every suite passed.
#
# Why this file exists: `just ci` used to be `pre-commit ... || echo skipped`
# and `make test || echo "requires docker"`. Both halves printed a message and
# exited 0, so the target could never fail — the same defect the security
# review keeps finding in other people's gates. A pipeline that calls it would
# have been decorative.

set -uo pipefail

cd "$(dirname "$0")/.." || exit 2

# dotnet is not on PATH on every machine that has it (the SDK lives in
# ~/.dotnet on macOS here). Resolve it once rather than failing at step 1.
if ! command -v dotnet >/dev/null 2>&1; then
  for candidate in "$HOME/.dotnet" /usr/local/share/dotnet /opt/homebrew/bin; do
    if [ -x "$candidate/dotnet" ]; then
      PATH="$candidate:$PATH"
      export PATH
      break
    fi
  done
fi

have() { command -v "$1" >/dev/null 2>&1; }

failed=()
passed=()
skipped=()

run_suite() {
  local name="$1"
  shift
  printf '\n=== %s ===\n' "$name"
  if "$@"; then
    passed+=("$name")
    printf 'PASS  %s\n' "$name"
  else
    failed+=("$name")
    printf 'FAIL  %s\n' "$name"
  fi
}

# A suite that cannot run at all must not be reported as passing: a missing
# toolchain is a failure of this run, not a reason to stay quiet.
require() {
  local name="$1" tool="$2"
  if have "$tool"; then
    return 0
  fi
  printf '\n=== %s ===\nMISSING: %s is not installed\n' "$name" "$tool"
  failed+=("$name (missing $tool)")
  printf 'FAIL  %s\n' "$name"
  return 1
}

run_dotnet() {
  local name="$1" project="$2"
  if ! require "$name" dotnet; then
    return 0
  fi
  run_suite "$name" dotnet test "$project" --nologo -v quiet
}

run_dotnet "ticket-masala Web"        ticket-masala/src/TicketMasala.Tests/TicketMasala.Tests.csproj
run_dotnet "ticket-masala Gatekeeper"   ticket-masala/src/GatekeeperApi.Tests/GatekeeperApi.Tests.csproj
run_dotnet "ticket-masala Domain"     ticket-masala/src/TicketMasala.Domain.Tests/TicketMasala.Domain.Tests.csproj
run_dotnet "odoo-integration Worker"  odoo-integration/tests/OdooIntegration.Worker.Tests/OdooIntegration.Worker.Tests.csproj
run_dotnet "mailing-service"          mailing-service/tests/MailingService.Tests/MailingService.Tests.csproj

run_python() {
  local name="$1"
  if ! require "$name" uv; then
    return 0
  fi
  run_suite "$name" uv run --directory agentic-service pytest -q
}

run_python "agentic-service"

run_node_tests() {
  local name="$1" dir="$2"
  if ! require "$name" npm; then
    return 0
  fi
  run_suite "$name" npm --prefix "$dir" test
}

run_node_script() {
  local name="$1" dir="$2" script="$3"
  if ! require "$name" npm; then
    return 0
  fi
  run_suite "$name" npm --prefix "$dir" run "$script"
}

run_node_tests  "masala-web tests"  masala-web test
run_node_script "masala-web build"  masala-web build
run_node_script "portal build"      portal     build
run_node_script "portal lint"       portal     lint

printf '\n%s\n' '----------------------------------------------------------------------------'
printf 'passed=%d failed=%d\n' "${#passed[@]}" "${#failed[@]}"
if [ "${#failed[@]}" -gt 0 ]; then
  printf 'failing suites:\n'
  printf '  - %s\n' "${failed[@]}"
  exit 1
fi
printf 'every suite passed\n'
