#!/usr/bin/env python3
"""Insert a table of contents with real page numbers into report.md, then build.

Page numbers cannot be known before rendering, so this runs a fixed-point loop:
render, read each heading's page from the PDF text layer, rewrite the contents
block, render again. The block always occupies the same number of rows, so the
pagination is stable after the first pass; the loop still verifies that.

The contents block lives between `<!-- toc -->` and `<!-- /toc -->` and is
rewritten wholesale, so re-running this is idempotent.

Usage: python3 bin/report-toc.py     (or: just report)
"""

from __future__ import annotations

import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
REPORT = ROOT / "security-review/report/report.md"
BUILD = ROOT / "security-review/report/build.sh"
PDF = ROOT / "security-review/report/report.pdf"

BEGIN, END = "<!-- toc -->", "<!-- /toc -->"
# Long headings wrap in the PDF text layer, so match on a prefix that fits one line.
MATCH_LEN = 24


def headings(text: str) -> list[str]:
    """Top-level headings in document order, outside code fences and the TOC."""
    out, fenced = [], False
    for line in text.splitlines():
        if line.startswith("```"):
            fenced = not fenced
            continue
        if fenced or not line.startswith("# "):
            continue
        title = line[2:].strip()
        if title and title != "Contents":
            out.append(title)
    return out


def page_of_heading(pages: list[str], headings_list: list[str], start: int) -> dict[str, int]:
    """First page at or after `start` whose text contains each heading prefix."""
    found: dict[str, int] = {}
    cursor = start
    for title in headings_list:
        needle = re.sub(r"\s+", " ", title)[:MATCH_LEN]
        while cursor < len(pages):
            if needle in re.sub(r"\s+", " ", pages[cursor]):
                found[title] = cursor + 1
                break
            cursor += 1
    return found


TOC_TITLE = "# Contents"


def render_toc(text: str, numbers: dict[str, int]) -> str:
    rows = ["| Section | Page |", "|:------------------------------------------------------------|-----:|"]
    for title in headings(text):
        page = numbers.get(title)
        rows.append(f"| {title} | {page if page else '—'} |")
    # The div carries the page-break CSS, so the contents always sits on its own
    # page; that also keeps the heading search below from matching TOC text.
    block = "\n".join([BEGIN, "", '<div class="toc">', "", TOC_TITLE, "", *rows, "", "</div>", "", END])
    start = text.index(BEGIN)
    end = text.index(END) + len(END)
    return text[:start] + block + text[end:]


def build() -> None:
    subprocess.run([str(BUILD)], check=True, capture_output=True)


def pages() -> list[str]:
    out = subprocess.run(["pdftotext", "-layout", str(PDF), "-"],
                         check=True, capture_output=True, text=True).stdout
    return out.split("\f")


def main() -> int:
    text = REPORT.read_text()
    if BEGIN not in text:
        # put the block straight after the YAML frontmatter
        parts = text.split("---\n", 2)
        text = parts[0] + "---\n" + parts[1] + "---\n\n" + BEGIN + "\n\n" + END + "\n" + parts[2]
        REPORT.write_text(text)

    numbers: dict[str, int] = {}
    for attempt in range(1, 4):
        text = render_toc(text, numbers)
        REPORT.write_text(text)
        build()
        pages_text = pages()
        # start after the contents page, detected by its own heading line
        start = 1
        for i, page in enumerate(pages_text):
            if any(line.strip() == "Contents" for line in page.splitlines()):
                start = i + 1
                break
        found = page_of_heading(pages_text, headings(text), start)
        if found == numbers:
            print(f"toc stable after {attempt} build(s): {len(found)} entries")
            for title, page in found.items():
                print(f"  {page:>3}  {title}")
            return 0
        numbers = found
    print("toc did not stabilise", file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())
