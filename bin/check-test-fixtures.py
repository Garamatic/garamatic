#!/usr/bin/env python3
"""Structural gates for the two functional test fixtures in ticket-masala.

Both fixtures run as `WebApplicationFactory<Program>` in the `Testing` environment, which
pins every one of them to a single in-memory database named `MasalaInMemoryDb`. Their
setup therefore depends on EF internals that nothing in the tests states:

  VULN-80  a fixture seeds data it later asserts on, and it must seed it *by name*. The
           condition used to be "if the database is empty", so any other test that had
           already written to the shared store silently suppressed the seed — and the
           suite still passed, because an empty list is a valid answer. A guard test now
           asserts the seeded row is visible through the API, and this checker keeps
           that guard and the name-scoped condition in place.

Coverage assertion: the checker fails if it did not find the fixtures, the seed sites, or
the guard test. A parser that silently matches nothing must never read as "closed" — that
mistake has already produced three false PASSes in this review.

Usage: python3 bin/check-test-fixtures.py --id VULN-80
"""

from __future__ import annotations

import argparse
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
FUNCTIONAL = ROOT / "ticket-masala/src/TicketMasala.Tests/Functional"
CONTAINERS = FUNCTIONAL / "WorkContainersApiFunctionalTests.cs"
ITEMS = FUNCTIONAL / "WorkItemsApiFunctionalTests.cs"


def read(path: pathlib.Path) -> str:
    return path.read_text(encoding="utf-8") if path.is_file() else ""


def strip_comments(text: str) -> str:
    """Drop // and /// comments so an explanatory comment cannot satisfy a check."""
    kept = []
    for line in text.splitlines():
        stripped = line.lstrip()
        if stripped.startswith("//"):
            continue
        kept.append(line)
    return "\n".join(kept)


def check_vuln_80() -> list[str]:
    problems: list[str] = []

    fixtures = sorted(p for p in FUNCTIONAL.glob("*.cs"))
    if len(fixtures) < 2:
        return [f"coverage: expected at least 2 functional fixtures, found {len(fixtures)}"]

    code = {p.name: strip_comments(read(p)) for p in fixtures}

    # Coverage: both known fixtures must be present and must still create a client, or this
    # check is looking at the wrong files.
    for path in (CONTAINERS, ITEMS):
        if path.name not in code:
            problems.append(f"coverage: {path.name} is missing from {FUNCTIONAL}")
    if not problems and "CreateClient()" not in code.get(CONTAINERS.name, ""):
        problems.append(f"coverage: {CONTAINERS.name} no longer creates a client; the parser is looking at the wrong file")

    # Property 1: every seed of the shared store is name-scoped, never "the table is empty".
    seed_sites = 0
    empty_condition = re.compile(r"if\s*\(\s*!\s*(db|context)\.\w+\.Any\(\s*\)\s*\)")
    for name, text in code.items():
        seed_sites += len(re.findall(r"if\s*\(\s*!\s*(db|context)\.\w+\.Any\(", text))
        for match in empty_condition.finditer(text):
            line = text[: match.start()].count("\n") + 1
            problems.append(
                f"{name}:{line}: seed is conditional on the whole table being empty; "
                f"seed the row this suite asserts on by name instead (VULN-80)"
            )
    if seed_sites == 0:
        problems.append("coverage: no seed site found in any functional fixture; the parser matched nothing")

    # Property 2: the guard that makes the seed observable exists and asserts on the row.
    tests = code.get(CONTAINERS.name, "")
    if "Seeded_Project_Is_Visible_Through_The_Api" not in tests:
        problems.append(f"{CONTAINERS.name}: the seed-visibility guard test is gone (VULN-80)")
    elif not re.search(r'Assert\.Contains\(\s*"Seeded Project"', tests):
        problems.append(
            f"{CONTAINERS.name}: the guard test no longer asserts the seeded project is "
            f"visible through the API, so a silent seed failure would go unnoticed"
        )

    return problems


CHECKS = {
    "VULN-80": (
        check_vuln_80,
        "a functional fixture seeds the row its guard asserts on by name, and a test fails when the shared in-memory store hides it",
    ),
}


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--id", required=True, choices=sorted(CHECKS))
    args = parser.parse_args()
    check, description = CHECKS[args.id]
    problems = check()
    if problems:
        for problem in problems:
            print(f"FAIL {args.id}: {problem}")
        return 1
    print(f"ok: {description}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
