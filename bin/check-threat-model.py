#!/usr/bin/env python3
"""Check that the threat model, the risk matrix and the report agree.

Three sources of truth have to stay consistent or the report contradicts its own
appendix:

  1. security-review/threat-model/README.md      — the register (IDs, STRIDE, status)
  2. bin/risk-matrix.py                          — ratings per ID (L x I)
  3. security-review/report/report.md            — the §3 tables the reader sees

The check is deterministic and offline. Exit 1 lists every disagreement.

Usage: python3 bin/check-threat-model.py
"""

from __future__ import annotations

import importlib.util
import re
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
REGISTER = ROOT / "security-review/threat-model/README.md"
REPORT = ROOT / "security-review/report/report.md"
MATRIX = ROOT / "bin/risk-matrix.py"

ID = re.compile(r"^T-\d\d$")
STATUS_WORDS = {"Fixed", "Partial", "Open", "N/A"}
SCORE_LIKE = re.compile(r"^\d\s*[x\u00d7]\s*\d\s*=")
BANDS = {"Low", "Medium", "High", "Critical"}


def first_word(cell: str) -> str:
    token = re.match(r"[A-Za-z/]+", cell.replace("*", "").strip())
    return token.group(0) if token else ""


def register() -> dict[str, dict[str, str]]:
    rows: dict[str, dict[str, str]] = {}
    for line in REGISTER.read_text().splitlines():
        if not line.startswith("| T-"):
            continue
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        if not ID.match(cells[0]) or len(cells) < 6:
            continue
        rows[cells[0]] = {"stride": cells[1], "status": first_word(cells[-1])}
    return rows


def report_rows() -> dict[str, str]:
    """Status per ID as printed in the report's §3 threat tables.

    Scoped to §3 on purpose: if a threat disappears from the primary table but
    survives elsewhere (an appendix), a whole-file scan would still pass.
    """
    text = REPORT.read_text()
    start = text.index("# 3. Threat modeling")
    end = text.index("# 4. Risk assessment")
    out = {}
    for line in text[start:end].splitlines():
        if not line.startswith("| T-"):
            continue
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        if not ID.match(cells[0]):
            continue
        status = first_word(cells[-1])
        if status not in STATUS_WORDS:
            continue  # a rating table (§4) rather than a threat table
        out[cells[0]] = status
    return out


def report_ratings() -> tuple[dict[str, tuple[str, str, str, str, str]], list[str]]:
    """Inherent / current / target and the two bands, from the report's §4 table.

    Cells are located by content, not position, so adding a column cannot
    silently disable this check. A row whose score cell is malformed is reported
    as a problem rather than skipped: skipping is how a broken scoreboard reports
    itself as healthy.
    """
    out, problems = {}, []
    for line in REPORT.read_text().splitlines():
        if not line.startswith("| T-"):
            continue
        cells = [c.strip().replace("*", "") for c in line.strip().strip("|").split("|")]
        if not ID.match(cells[0]):
            continue
        tid = cells[0]
        candidates = [(i, c) for i, c in enumerate(cells) if SCORE_LIKE.match(c)]
        if len(candidates) >= 2 and cells[-1] not in BANDS:
            problems.append(f"{tid}: §4 row does not end in a rating band (last cell {cells[-1]!r})")
            continue
        if not candidates or cells[-1] not in BANDS:
            continue
        if len(candidates) != 3:
            problems.append(f"{tid}: expected 3 score cells in §4, found {len(candidates)}")
            continue
        for i, cell in candidates:
            if parse_score(cell) is None:
                problems.append(f"{tid}: §4 score cell {cell!r} is malformed or inconsistent")
        if any(parse_score(c) is None for _, c in candidates):
            continue
        (_, inherent), (i_cur, current), (i_tgt, target) = candidates
        out[tid] = (inherent, current, cells[i_cur + 1], target, cells[i_tgt + 1])
    return out, problems


def parse_score(cell: str) -> tuple[int, int] | None:
    m = re.match(r"^(\d)[x\u00d7](\d)=(\d+)$", cell)
    if not m or int(m.group(1)) * int(m.group(2)) != int(m.group(3)):
        return None
    return int(m.group(1)), int(m.group(2))


def load_matrix():
    """Import bin/risk-matrix.py (its main() only runs under __main__)."""
    spec = importlib.util.spec_from_file_location("risk_matrix", MATRIX)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def prose_totals() -> tuple[str, str]:
    text = REGISTER.read_text()
    totals = re.search(r"Totals \(script-checked\):.*", text)
    letters = re.search(r"\((S \d+, T \d+, R \d+, I \d+, D \d+, E \d+)", text)
    return (totals.group(0) if totals else "", letters.group(1) if letters else "")


# Paths named in the report that deliberately do not exist: VULN-01's key lived
# in `LocalCache.cs`, which was removed from HEAD and now exists only in history.
MISSING_BY_DESIGN = {
    "LocalCache.cs",       # VULN-01's key: removed from HEAD, present in history
    "zap-full-scan.py",    # shipped inside the ZAP image, not this repo
    "zap-baseline.py",
}


def check_report_references() -> list[str]:
    """Sections, figures and file paths the report cites must exist."""
    problems = []
    text = REPORT.read_text()
    root = REPORT.parent.parent.parent          # repository root
    here = REPORT.parent

    # headings outside fenced code blocks
    body, fenced = [], False
    for line in text.splitlines():
        if line.startswith("```"):
            fenced = not fenced
            continue
        if not fenced:
            body.append(line)
    prose = "\n".join(body)

    sections = {int(m.group(1)) for m in re.finditer(r"^# (\d+)\. ", prose, re.M)}
    for ref in sorted({int(m.group(1)) for m in re.finditer(r"§(\d+)", prose)}):
        if ref not in sections:
            problems.append(f"report cites §{ref}, which does not exist")

    captions = {int(m.group(1)) for m in re.finditer(r"Figure (\d+) —", text)}
    for ref in sorted({int(m.group(1)) for m in re.finditer(r"Figure (\d+)", text)}):
        if ref not in captions:
            problems.append(f"report cites Figure {ref} with no caption")

    paths = set(re.findall(r"`([A-Za-z0-9_./-]+\.(?:md|py|sh|cs|cshtml|json|yml|yaml|png|html|txt))`", text))
    service = root / "ticket-masala/src/TicketMasala.Web"
    for path in sorted(paths - MISSING_BY_DESIGN):
        if not any((base / path).exists() for base in (root, here, service)):
            problems.append(f"report cites path that does not resolve: {path}")
    return problems


# The report is written in British English (analyse, behaviour, defence). Code
# identifiers keep their spelling; only prose is checked.
AMERICANISMS = ("artifact", "authorization", "behavior", "organization", "analyze",
                "defense", "summarize", "prioritize")


def check_prose_style() -> list[str]:
    """Flag American spellings in prose, ignoring inline code and code blocks."""
    text = REPORT.read_text()
    prose, fenced = [], False
    for line in text.splitlines():
        if line.startswith("```"):
            fenced = not fenced
            continue
        if fenced:
            continue
        prose.append(re.sub(r"`[^`]*`", "", line))
    body = "\n".join(prose).lower()
    # prefix match, so plurals and inflections ("artifacts", "analyzed") count too
    return [f"report prose uses {word!r} (British spelling elsewhere)"
            for word in AMERICANISMS if re.search(rf"\b{word}", body)]


def main() -> int:
    risk = load_matrix()
    reg, rep = register(), report_rows()
    mat = {t[0]: t[4] for t in risk.THREATS}
    problems: list[str] = []

    if not reg:
        problems.append("register: parsed 0 threats")
    if set(reg) != set(mat):
        problems.append(
            "register vs risk-matrix IDs differ: "
            f"register-only {sorted(set(reg) - set(mat))}, matrix-only {sorted(set(mat) - set(reg))}"
        )
    for tid in sorted(set(reg) & set(mat)):
        if reg[tid]["status"] != mat[tid]:
            problems.append(f"{tid}: register says {reg[tid]['status']!r}, matrix {mat[tid]!r}")
    if set(reg) != set(rep):
        problems.append(
            "report tables vs register differ: "
            f"missing from report {sorted(set(reg) - set(rep))}, unknown in report {sorted(set(rep) - set(reg))}"
        )
    for tid in sorted(set(reg) & set(rep)):
        if reg[tid]["status"] != rep[tid]:
            problems.append(f"{tid}: register says {reg[tid]['status']!r}, report {rep[tid]!r}")

    counts = Counter(r["status"] for r in reg.values())
    for status, n in counts.items():
        if status not in STATUS_WORDS:
            problems.append(f"unrecognised status {status!r} in register")
    words = {"Fixed": "fixed", "Partial": "partial", "Open": "open", "N/A": "not applicable"}
    expected = ", ".join(f"**{counts[s]} {words[s]}**" for s in ("Fixed", "Partial", "Open") if counts[s])
    if counts["N/A"]:
        expected += f", **{counts['N/A']} not applicable**"
    totals_line, letters_line = prose_totals()
    if f"{len(reg)} threats" not in totals_line:
        problems.append(f"totals line does not say '{len(reg)} threats': {totals_line!r}")
    for fragment in f"{counts['Fixed']} fixed", f"{counts['Partial']} partial", f"{counts['Open']} open":
        if fragment not in totals_line:
            problems.append(f"totals line lacks '{fragment}': {totals_line!r}")

    per_letter = Counter()
    for row in reg.values():
        for letter in re.split(r"[,\s]+", row["stride"]):
            if letter:
                per_letter[letter] += 1
    actual_letters = ", ".join(f"{k} {per_letter[k]}" for k in ("S", "T", "R", "I", "D", "E"))
    if letters_line != actual_letters:
        problems.append(f"STRIDE counts say {letters_line!r}, register gives {actual_letters!r}")

    rated, rating_problems = report_ratings()
    problems.extend(rating_problems)
    if not rated:
        problems.append("report §4: parsed no rating rows")
    for tid, (inh, cur, cur_band, tgt, tgt_band) in sorted(rated.items()):
        row = next((t for t in risk.THREATS if t[0] == tid), None)
        if row is None:
            problems.append(f"{tid}: rated in §4 but not in the risk matrix data")
            continue
        want_pairs = (row[5], row[6], row[7])
        for name, cell, pair in zip(("inherent", "current", "target"), (inh, cur, tgt), want_pairs):
            if parse_score(cell) != pair:
                problems.append(f"{tid}: §4 {name} says {cell!r}, matrix data says {pair}")
        for name, stated, pair in (("current", cur_band, row[6]), ("target", tgt_band, row[7])):
            want = risk.band(pair[0] * pair[1])[0]
            if stated != want:
                problems.append(f"{tid}: §4 {name} band {stated!r}, score {pair[0]}x{pair[1]} is {want}")

    unknown = {
        m for m in re.findall(r"T-\d\d", REPORT.read_text()) if m not in reg
    }
    if unknown:
        problems.append(f"report cites IDs not in the register: {sorted(unknown)}")

    problems.extend(check_report_references())
    problems.extend(check_prose_style())

    if problems:
        print("\n".join(f"FAIL {p}" for p in problems))
        return 1
    print(f"ok: {len(reg)} threats, {expected}")
    print(f"ok: STRIDE coverage {actual_letters}")
    print("ok: register = risk matrix = report")
    return 0


if __name__ == "__main__":
    sys.exit(main())
