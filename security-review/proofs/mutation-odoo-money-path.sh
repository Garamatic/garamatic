#!/usr/bin/env bash
# Mutation log for the odoo-integration money path (VULN-65 … VULN-68) — 2026-12-14.
#
# Each defect is reintroduced; the test suite and/or the gate must fail; the tree is
# restored from a backup and verified byte-identical. `git checkout -- <file>` is
# deliberately not used: it restores HEAD, and the change under test is the working tree.
#
#   bash security-review/proofs/mutation-odoo-money-path.sh
set -u

cd "$(dirname "$0")/../.." || exit 1

TESTDIR=odoo-integration/tests/OdooIntegration.Worker.Tests
SM=odoo-integration/src/OdooIntegration.Worker/Services/InvoiceStateMachine.cs
SVC=odoo-integration/src/OdooIntegration.Infrastructure/Odoo/OdooInvoiceService.cs
VAL=odoo-integration/src/OdooIntegration.Infrastructure/Odoo/InvoiceRequestValidation.cs
FAKE=$TESTDIR/Fakes/FakeInvoiceRepository.cs

BAK=$(mktemp -d)
for f in "$SM" "$SVC" "$VAL" "$FAKE"; do cp "$f" "$BAK/$(basename "$f")"; done
restore() {
  cp "$BAK/InvoiceStateMachine.cs" "$SM"
  cp "$BAK/OdooInvoiceService.cs" "$SVC"
  cp "$BAK/InvoiceRequestValidation.cs" "$VAL"
  cp "$BAK/FakeInvoiceRepository.cs" "$FAKE"
}
trap 'restore; rm -rf "$BAK"' EXIT

suite() {
  ( cd odoo-integration && dotnet test tests/OdooIntegration.Worker.Tests/OdooIntegration.Worker.Tests.csproj --nologo 2>&1 \
    | grep -E '^(Passed!|Failed!)|^  Failed ' | sed 's/^/        /' )
}

# The gate each scorecard row delegates to, so a mutation has to move both.
gate() { python3 bin/check-odoo-money-path.py --id "$1" 2>&1 | head -3 | sed 's/^/        /'; }
build_gate() { bash bin/check-odoo-tests-build.sh 2>&1 | head -3 | sed 's/^/        /'; }

echo "# Mutation log — odoo-integration money path — $(date -u +%Y-%m-%d)"
echo
echo "M0  baseline"
suite; gate VULN-65; gate VULN-67; gate VULN-68

echo
echo "M1  the per-ticket gate removed (concurrent redelivery)"
python3 - "$SM" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1]); s = p.read_text()
s = s.replace("        using var lease = await _tickets.EnterAsync(ticket.TicketId, ct);\n", "", 1)
p.write_text(s)
PY
suite; gate VULN-65; restore

echo
echo "M2  the exact-zero test widened to '<=' (a negative amount swallowed as nothing to bill)"
python3 - "$SM" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1]); s = p.read_text()
s = s.replace("            if (ticket.Amount == 0m)", "            if (ticket.Amount <= 0m)", 1)
p.write_text(s)
PY
suite; gate VULN-67; restore

echo
echo "M3  the boundary check removed from CreateInvoiceAsync"
python3 - "$SVC" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1]); s = p.read_text()
s = s.replace("        InvoiceRequestValidation.EnsureValid(request, _options.MaxInvoiceAmount);\n", "", 1)
p.write_text(s)
PY
suite; gate VULN-67; restore

echo
echo "M4  the ceiling check removed"
python3 - "$VAL" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1]); s = p.read_text()
s = s.replace("""        if (total > maxAmount)
            problems.Add($"invoice total {total} exceeds the configured ceiling {maxAmount}");
""", "", 1)
p.write_text(s)
PY
suite; gate VULN-67; restore

echo
echo "M5  retryability decided by words again"
python3 - "$SM" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1]); s = p.read_text()
s = s.replace("        return ex.Retryable;",
              '        var message = ex.Message.ToLowerInvariant();\n'
              '        return message.Contains("timeout") || message.Contains("connection")\n'
              '            || message.Contains("temporarily unavailable") || message.Contains("circuit breaker");', 1)
p.write_text(s)
PY
suite; gate VULN-68; restore

echo
echo "M6  the June breakage restored: the fake loses a member the store interface requires"
python3 - "$FAKE" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1]); s = p.read_text()
start = s.find("    public Task<PendingInvoice?> FindPendingInvoiceByTicketIdAsync")
if start != -1:
    end = s.find("    public Task<List<PendingInvoice>> FindPendingInvoicesByCustomerEmailAsync", start)
    s = s[:start] + s[end:]
p.write_text(s)
PY
build_gate; restore

echo
echo "# What each mutation proves, read from this transcript:"
echo "#   M1  three concurrent deliveries produce three invoices without the gate."
echo "#   M2  '<=' hides malformed money: a negative amount is filed as 'nothing to bill'."
echo "#   M3  without the boundary call a negative price reaches Odoo and is created."
echo "#   M4  without the ceiling an absurd total is accepted."
echo "#   M5  word matching makes a deterministic rejection retryable and a real timeout"
echo "#       terminal, purely because of the text in the message."
echo "#   M6  the June breakage restored: the suite stops compiling, which is exactly how"
echo "#       these defects stayed invisible for six months."
echo
echo "R   restored"
suite
cmp "$SM" "$BAK/InvoiceStateMachine.cs" \
  && cmp "$SVC" "$BAK/OdooInvoiceService.cs" \
  && cmp "$VAL" "$BAK/InvoiceRequestValidation.cs" \
  && cmp "$FAKE" "$BAK/FakeInvoiceRepository.cs" \
  && echo "        tree restored byte-identical"
