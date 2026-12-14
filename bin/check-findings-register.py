#!/usr/bin/env python3
"""Check that the findings register and the scorecard describe the same findings.

`scorecard.sh` claims "one row per finding in ../findings-register.md". That
claim was false the moment a finding was added behind a shared row or a row was
forgotten: seven ids lived in the scorecard with no register row at all, and the
prose count drifted from the table twice. Neither is visible by reading.

Deterministic and offline. Checked:

  1. every id the scorecard emits has a row in the register table
  2. every row in the register table has a scorecard row
  3. every id has a `## VULN-xx —` detail section
  4. the severity in the scorecard's row matches the register table
  5. the register's stated "N open, M closed" matches its own table

The scorecard emits one row per id or per group of ids (`VULN-02\\,06`), so the
group form is parsed rather than counted as a single opaque token.

Usage: python3 bin/check-findings-register.py
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
REGISTER = ROOT / "security-review/findings-register.md"
SCORECARD = ROOT / "security-review/proofs/scorecard.sh"

# `closed VULN-12 Medium "..."` and `open VULN-02\,06 Critical/High "..."`.
ROW = re.compile(r"^\s*(?:open|closed|skip)\s+((?:VULN-\d\d)(?:\\,\d\d)*)\s+(\S+)", re.M)
REGISTER_ROW = re.compile(
    r"^\|\s*(VULN-\d\d)\s*\|\s*([A-Za-z]+)\s*\|\s*[0-9.]+\s*\|(.*)$", re.M
)
SECTION = re.compile(r"^##\s+(VULN-\d\d)\s+—", re.M)


def expand(group: str, first: str) -> list[str]:
    """`VULN-02\\,06` → ['VULN-02', 'VULN-06']."""
    prefix = first.rsplit("-", 1)[0]
    out = [first]
    for tail in group.split("\\,")[1:]:
        out.append(f"{prefix}-{tail}")
    return out


def scorecard_rows() -> tuple[dict[str, str], list[str]]:
    out: dict[str, str] = {}
    problems: list[str] = []
    for group, severity in ROW.findall(SCORECARD.read_text()):
        first = re.match(r"VULN-\d\d", group).group(0)
        for tid in expand(group, first):
            if tid in out and out[tid] != severity:
                problems.append(f"{tid}: scorecard rows disagree on severity ({out[tid]!r} vs {severity!r})")
            out[tid] = severity
    return out, problems


def main() -> int:
    text = REGISTER.read_text()
    scored, problems = scorecard_rows()

    table: dict[str, tuple[str, str]] = {}
    for tid, severity, rest in REGISTER_ROW.findall(text):
        # The state is the last cell only: a finding's own wording can contain
        # "fail **open**" (VULN-06), which whole-row matching reads as a state.
        state_cell = rest.rstrip().rstrip("|").rsplit("|", 1)[-1].strip()
        state = "open" if state_cell.startswith("**open**") else "closed"
        table[tid] = (severity, state)
    sections = set(SECTION.findall(text))

    if not scored:
        problems.append("scorecard: parsed 0 rows")
    if not table:
        problems.append("register: parsed 0 table rows")

    for tid in sorted(set(scored) - set(table)):
        problems.append(f"{tid}: a scorecard row with no register table row")
    for tid in sorted(set(table) - set(scored)):
        problems.append(f"{tid}: a register table row with no scorecard row")
    for tid in sorted(set(table) - sections):
        problems.append(f"{tid}: listed in the table but has no detail section")

    for tid in sorted(set(table) & set(scored)):
        want, got = table[tid][0], scored[tid]
        if "/" in got:            # a shared row spanning two severities
            continue
        if want != got:
            problems.append(f"{tid}: scorecard severity {got!r}, register table {want!r}")

    stated = re.search(r"\*\*(\d+) open, (\d+) closed\*\*", text)
    if not stated:
        problems.append("register: no 'N open, M closed' state line")
    else:
        open_n = sum(1 for _, state in table.values() if state == "open")
        closed_n = len(table) - open_n
        if (int(stated.group(1)), int(stated.group(2))) != (open_n, closed_n):
            problems.append(
                f"register says {stated.group(1)} open / {stated.group(2)} closed, "
                f"its table gives {open_n} open / {closed_n} closed"
            )

    if problems:
        print("\n".join(f"FAIL {p}" for p in problems))
        return 1
    print(f"ok: {len(table)} findings, scorecard = register = detail sections")
    return 0


if __name__ == "__main__":
    sys.exit(main())
