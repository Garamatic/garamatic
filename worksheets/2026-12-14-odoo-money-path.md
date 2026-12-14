# Worksheet: the odoo-integration money path

## Session
date: 2026-12-14
branch: main
services: odoo-integration (money path + first working tests), demo

## Done
- Read `odoo-integration`'s consumers and invoice state machine.
- **VULN-66 (Medium 4.8, T-75)** — the test project had not compiled since June:
  `IPendingInvoiceStore` gained two members (commit `4eb28e6`) and the fake that implements
  three store interfaces was never updated, so `dotnet test` failed at *build* time and no
  test in the project has run for six months. Confirmed against unmodified `HEAD` in a
  throwaway worktree. Fixed the fake; three metadata tests that had gone stale then failed
  and were fixed too (they predate the income-account lookup).
- **VULN-65 (High 7.1, T-74)** — concurrent redelivery of one resolved ticket created
  duplicate posted invoices. `TicketGate` (refcounted per-ticket lock) now covers the
  deduplication check and the create. Measured: 3 concurrent deliveries → 3 invoices
  without it, 1 with it. Residual: per process; a unique constraint on `ref` is the real
  boundary.
- **VULN-67 (Medium 6.5, T-76)** — unvalidated money. `InvoiceRequestValidation` refuses
  negative prices, non-positive quantities, VAT outside 0..1, non-positive totals and a
  total above `Odoo:MaxInvoiceAmount`, before any RPC. Zero is a distinct
  `NothingToInvoice` outcome, not a €0 posting (the demo seeder publishes `amount: 0`) and
  not a dead letter. Verified live: 0 → nothing, 150 → posted invoice 25, −75 → refused +
  DLQ.
- **VULN-68 (Medium 4.3, T-77)** — retryability was decided by substring-matching the
  exception message, which interpolates Odoo's own error text. `OdooException.Retryable`
  is set by the thrower.
- Gates: `bin/check-odoo-money-path.py --id VULN-65|67|68`, `bin/check-odoo-tests-build.sh`,
  four scorecard rows, six mutations (`proofs/mutation-odoo-money-path.sh`).
- Docs: register 68 findings (1 open), threats 77 (70 fixed / 5 partial / 1 open / 1 N/A),
  matrix + dot/png/svg, report §6.23 + tables + counts, `proofs/odoo-money-path-live.txt`,
  `RUNTIME.md` §25, README proof and gap tables, PDF rebuilt.

## Decisions
- Zero and negative are different outcomes: zero is "nothing to bill" (ack, no invoice),
  negative is malformed (dead-letter where a person sees it). A first version used `<= 0`
  and swallowed negatives — a new test caught it.
- `AutoPostInvoices` stays `true` (it is a deployment choice) but every other guard is in
  place; the register records the residual that a shared broker credential could still
  craft a well-formed fraudulent invoice.
- The metadata test failures were fixed in the tests, not by padding production code to
  satisfy a mock; the port's "never null" contract is now written down instead.

## Next
- **VULN-01** — revoke the OpenAI key, then `just sec-rewrite-plan`. Owner decision.
- A unique constraint on `odoo-integration`'s `ref` field (or a lease) would close T-74's
  cross-process residual.
- `just ci` runs no .NET test project except by explicit invocation; a per-service CI step
  would have caught the June breakage (T-75 residual).
- `masala-web` and `garamatic-web` have had no equivalent read; their payload handling
  is still unexamined.
