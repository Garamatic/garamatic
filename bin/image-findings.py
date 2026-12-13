#!/usr/bin/env python3
"""Classify Trivy image findings for bin/image-sca.sh.

Three buckets, because they demand three different responses:

  fixable    CRITICAL/HIGH with a fixed version available and nothing stopping us
             from taking it -> the gate must fail.
  accepted   CRITICAL/HIGH with a fix we cannot take in this repository, listed in
             accepted.tsv with a reason (today: an upstream base-image lag on a
             chiselled image with no package manager).
  unfixable  CRITICAL/HIGH the distribution has not patched yet. Reported, never
             hidden, but the team cannot act on it.

Matching accepted entries is on (CVE id, package) as a pair: the same CVE in a
different package still fails, so a broad CVE id cannot mask a new exposure.

Usage: image-findings.py <trivy.json> [accepted.tsv]
Prints: "<fixable> <unfixable> <accepted>" and, on stderr, the id of each fixable
finding so the failure is actionable.
"""

from __future__ import annotations

import json
import sys


def load_accepted(path: str | None) -> set[tuple[str, str]]:
    ok: set[tuple[str, str]] = set()
    if not path:
        return ok
    try:
        with open(path) as fh:
            for line in fh:
                if line.startswith("#") or not line.strip():
                    continue
                parts = line.split("\t")
                if len(parts) >= 2:
                    ok.add((parts[0].strip(), parts[1].strip()))
    except FileNotFoundError:
        pass
    return ok


def main() -> int:
    if len(sys.argv) < 2:
        print("usage: image-findings.py <trivy.json> [accepted.tsv]", file=sys.stderr)
        return 2

    with open(sys.argv[1]) as fh:
        data = json.load(fh)
    accepted_pairs = load_accepted(sys.argv[2] if len(sys.argv) > 2 else None)

    rows = [
        v
        for result in data.get("Results", [])
        for v in (result.get("Vulnerabilities") or [])
    ]

    fixable: list[str] = []
    accepted = unfixable = 0
    for v in rows:
        vid, pkg = v.get("VulnerabilityID", ""), v.get("PkgName", "")
        if not v.get("FixedVersion"):
            unfixable += 1
        elif (vid, pkg) in accepted_pairs:
            accepted += 1
        else:
            fixable.append(f"{vid} {pkg} {v.get('InstalledVersion')}->{v.get('FixedVersion')}")

    for line in fixable:
        print("  fixable:", line, file=sys.stderr)
    print(len(fixable), unfixable, accepted)
    return 0


if __name__ == "__main__":
    sys.exit(main())
