#!/usr/bin/env bash
# Build security-review/report/report.pdf from report.md.
#
#   report.md  --pandoc-->  report.html  --weasyprint-->  report.pdf
#
# report.md is the source of truth; never edit report.pdf by hand. The `pandoc
# markdown` reader is used (not gfm) because the dash counts in the pipe-table
# separator rows carry the column widths — that is the only way to keep the wide
# threat tables readable on A4.
#
# Requirements: pandoc, weasyprint (both checked below). No network access.
#
# Note: this script only renders. Use `just report`, which first runs
# bin/report-toc.py to recompute the contents page numbers, then calls this.

set -euo pipefail
cd "$(dirname "$0")"

for tool in pandoc weasyprint; do
  if ! command -v "$tool" >/dev/null; then
    echo "missing required tool: $tool" >&2
    exit 1
  fi
done

pandoc report.md \
  -f markdown \
  -t html5 \
  --standalone \
  --embed-resources \
  --css pdf.css \
  --metadata pagetitle="Software Security — Ticket Masala" \
  -o report.html

weasyprint report.html report.pdf

pages=$(pdfinfo report.pdf 2>/dev/null | awk '/^Pages:/ {print $2}')
echo "built report.pdf${pages:+ (${pages} pages)}"
