#!/usr/bin/env python3
"""Structural gates for the odoo-integration money path.

Three properties, each of which was absent in the shipped code and each of which can be
removed again by a later edit:

  VULN-65  a per-ticket gate, taken before the deduplication check and the creation,
           registered once per process — otherwise two concurrent deliveries of one
           ticket both pass "not processed yet" and both create an invoice.
  VULN-67  the invoice boundary validates the monetary fields *before* anything reaches
           Odoo, and a zero amount is a distinct outcome from a malformed one.
  VULN-68  retryability is read from the exception, not guessed from its message.

Usage: python3 bin/check-odoo-money-path.py --id VULN-65|VULN-67|VULN-68
"""

from __future__ import annotations

import argparse
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
STATE_MACHINE = ROOT / "odoo-integration/src/OdooIntegration.Worker/Services/InvoiceStateMachine.cs"
PROGRAM = ROOT / "odoo-integration/src/OdooIntegration.Worker/Program.cs"
GATE = ROOT / "odoo-integration/src/OdooIntegration.Worker/Services/TicketGate.cs"
INVOICE_SERVICE = ROOT / "odoo-integration/src/OdooIntegration.Infrastructure/Odoo/OdooInvoiceService.cs"
VALIDATION = ROOT / "odoo-integration/src/OdooIntegration.Infrastructure/Odoo/InvoiceRequestValidation.cs"
EXCEPTION = ROOT / "odoo-integration/src/OdooIntegration.Domain/Exceptions/OdooException.cs"
RACE_TESTS = ROOT / "odoo-integration/tests/OdooIntegration.Worker.Tests/Concurrency/DuplicateInvoiceRaceTests.cs"
RETRY_TESTS = ROOT / "odoo-integration/tests/OdooIntegration.Worker.Tests/Invoicing/RetryClassificationTests.cs"
VALIDATION_TESTS = ROOT / "odoo-integration/tests/OdooIntegration.Worker.Tests/Invoicing/InvoiceRequestValidationTests.cs"


def read(path: pathlib.Path) -> str:
    return path.read_text(encoding="utf-8") if path.is_file() else ""


def method_body(text: str, signature: str) -> str:
    """The body of the method whose signature starts with `signature`."""
    start = text.find(signature)
    if start == -1:
        return ""
    depth = 0
    i = text.find("{", start)
    while i < len(text):
        if text[i] == "{":
            depth += 1
        elif text[i] == "}":
            depth -= 1
            if depth == 0:
                return text[start : i + 1]
        i += 1
    return ""


def check_vuln_65() -> list[str]:
    problems: list[str] = []
    body = method_body(read(STATE_MACHINE), "public async Task<InvoiceWorkflowReceipt> StartForResolvedTicketAsync")

    if not body:
        return ["StartForResolvedTicketAsync not found"]
    if "EnterAsync" not in body:
        problems.append("the ticket gate is not taken by StartForResolvedTicketAsync")
    else:
        lease = body.index("EnterAsync")
        execute = body.find("ExecuteTicketResolvedAsync", lease)
        if execute == -1:
            problems.append("the gate is taken but the work is not called after it")
        elif lease > execute:
            problems.append("the gate is taken after the work, so it serialises nothing")

    if not GATE.is_file():
        problems.append("TicketGate.cs is missing")
    if "AddSingleton<TicketGate>" not in read(PROGRAM):
        problems.append("the gate is not registered as one instance per process")
    if not RACE_TESTS.is_file():
        problems.append("no regression test for concurrent redelivery")
    return problems


def check_vuln_67() -> list[str]:
    problems: list[str] = []
    service = read(INVOICE_SERVICE)
    body = method_body(service, "public async Task<InvoiceCreationResult> CreateInvoiceAsync")

    if not body:
        return ["CreateInvoiceAsync not found"]
    if "InvoiceRequestValidation.EnsureValid" not in body:
        problems.append("the invoice boundary does not validate the request")
    else:
        guard = body.index("InvoiceRequestValidation.EnsureValid")
        create = body.find('"create"', guard)
        if create != -1 and guard > create:
            problems.append("validation runs after the create call")

    validation = read(VALIDATION)
    for rule, why in (
        ("line.UnitPrice < 0", "negative unit price"),
        ("line.Quantity <= 0", "non-positive quantity"),
        ("line.VatRate < 0 || line.VatRate > MaxVatRate", "VAT rate range"),
        ("total > maxAmount", "amount ceiling"),
        ("total <= 0", "non-positive total"),
    ):
        if rule not in validation:
            problems.append(f"missing rule: {why}")

    # Zero is "nothing to bill"; anything else malformed must fall through to the
    # boundary. An inequality here swallows negative amounts as an ordinary outcome.
    if "if (ticket.Amount == 0m)" not in read(STATE_MACHINE):
        problems.append("the nothing-to-bill branch is not an exact-zero test")
    if not VALIDATION_TESTS.is_file():
        problems.append("no tests for the monetary rules")
    return problems


def check_vuln_68() -> list[str]:
    problems: list[str] = []
    state = read(STATE_MACHINE)
    body = method_body(state, "private static bool IsRetryableError")

    if not body:
        return ["IsRetryableError not found"]
    if "ex.Retryable" not in body:
        problems.append("retryability is not read from the exception")
    for phrase in ("ToLowerInvariant", "Contains(\"timeout\")", "Contains(\"connection\")"):
        if phrase in body:
            problems.append(f"the decision still matches prose ({phrase})")

    if "public bool Retryable" not in read(EXCEPTION):
        problems.append("OdooException carries no Retryable flag")
    if not RETRY_TESTS.is_file():
        problems.append("no tests for retry classification")
    return problems


CHECKS = {
    "VULN-65": check_vuln_65,
    "VULN-67": check_vuln_67,
    "VULN-68": check_vuln_68,
}

MESSAGES = {
    "VULN-65": "a per-ticket gate serialises the deduplication check and the invoice creation",
    "VULN-67": "the invoice boundary refuses malformed money before Odoo sees it, and zero is distinct from negative",
    "VULN-68": "retryability is read from the exception's flag, not matched against the message",
}


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--id", choices=sorted(CHECKS), required=True)
    args = parser.parse_args()

    problems = CHECKS[args.id]()
    if problems:
        print(f"FAIL {args.id}", file=sys.stderr)
        for problem in problems:
            print(f"  - {problem}", file=sys.stderr)
        return 1

    print(f"ok: {MESSAGES[args.id]}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
