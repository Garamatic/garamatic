#!/usr/bin/env python3
"""Summarise a ZAP traditional-json report: one line per alert, highest risk first."""

from __future__ import annotations

import json
import sys

report = json.load(open(sys.argv[1]))
alerts = []
for site in report.get("site", []):
    for a in site.get("alerts", []):
        alerts.append((int(a.get("riskcode", 0)), a.get("riskdesc", ""), a.get("name", ""),
                       a.get("pluginid", ""), int(a.get("count", len(a.get("instances", [])))),
                       a.get("cweid", "")))
alerts.sort(key=lambda x: -x[0])
print(f"ZAP {report.get('@version', '')} — {len(alerts)} alert types\n")
print(f"{'RISK (CONFIDENCE)':<26} {'PLUGIN':<7} {'CWE':<5} {'N':>3}  ALERT")
for _, risk, name, plugin, count, cwe in alerts:
    print(f"{risk:<26} {plugin:<7} {cwe:<5} {count:>3}  {name}")
counts = {}
for code, *_ in alerts:
    counts[code] = counts.get(code, 0) + 1
print("\nby risk: " + ", ".join(
    f"{n}={counts.get(c, 0)}" for c, n in ((3, "high"), (2, "medium"), (1, "low"), (0, "info"))))
