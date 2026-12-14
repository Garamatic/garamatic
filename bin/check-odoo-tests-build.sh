#!/usr/bin/env bash
# VULN-66: does the odoo-integration test suite actually compile and run?
#
# It did not, from June to December: two members were added to IPendingInvoiceStore and
# the fake that implements it was never updated, so `dotnet test` failed at build time
# and none of the suite's tests ran. The money path had no tests of its own either, which
# is how a duplicate-invoice race survived in code that claimed to be idempotent.
#
# This gate compiles the suite and runs it. It reports failure — not success — when the
# SDK is missing, because "could not check" is not evidence of health.
set -u
cd "$(dirname "$0")/.." || exit 1

PROJECT=odoo-integration/tests/OdooIntegration.Worker.Tests/OdooIntegration.Worker.Tests.csproj

if [ ! -f "$PROJECT" ]; then
  echo "FAIL: $PROJECT not found" >&2
  exit 1
fi

DOTNET=$(command -v dotnet || true)
if [ -z "$DOTNET" ] && [ -x "$HOME/.dotnet/dotnet" ]; then
  DOTNET="$HOME/.dotnet/dotnet"
fi

if [ -z "$DOTNET" ]; then
  echo "FAIL: no dotnet SDK, so the suite cannot be shown to compile (install the SDK or set PATH)" >&2
  exit 1
fi

run_suite() {
  out=$("$DOTNET" test "$PROJECT" --nologo 2>&1)
  status=$?
}

run_suite

# A concurrent build (the scorecard runs beside other dotnet invocations) can fail on
# file locks without anything being wrong. A compile error is unambiguous and fails
# immediately; anything else gets one retry, because a gate that flaps is a gate people
# learn to ignore — and this one is what proves the suite still runs at all.
if [ "$status" -ne 0 ] && ! printf '%s' "$out" | grep -q "error CS"; then
  sleep 2
  run_suite
fi

if printf '%s' "$out" | grep -q "error CS"; then
  echo "FAIL: the test project does not compile" >&2
  printf '%s\n' "$out" | grep "error CS" | head -5 >&2
  exit 1
fi

if [ "$status" -ne 0 ]; then
  echo "FAIL: tests did not pass" >&2
  printf '%s\n' "$out" | grep -E "^Failed|^  Failed " | head -5 >&2
  exit 1
fi

summary=$(printf '%s' "$out" | grep -E "^Passed!" | tail -1)
echo "ok: ${summary:-the odoo-integration suite compiles and passes}"
