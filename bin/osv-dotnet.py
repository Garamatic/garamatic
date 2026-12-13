#!/usr/bin/env python3
"""Query OSV for known vulnerabilities in the .NET packages of this repo.

Why: `dotnet list package --vulnerable` needs the SDK installed and only reports
against the resolved graph. Parsing the declared PackageReference/PackageVersion
versions and asking OSV directly works with no SDK, covers every service, and is
reproducible in CI.

Usage:
    python3 bin/osv-dotnet.py                # scan default service list
    python3 bin/osv-dotnet.py ticket-masala  # scan specific dirs

Output: TSV (package, version, OSV id, summary) on stdout, counts on stderr.
Exit code 1 if any vulnerability is found, so it can gate CI.
"""

from __future__ import annotations

import glob
import json
import re
import sys
import urllib.request
from pathlib import Path

DEFAULT_SERVICES = ["ticket-masala", "odoo-integration", "mailing-service"]
OSV_BATCH = "https://api.osv.dev/v1/querybatch"

PACKAGE_REF = re.compile(r'<PackageReference\s+Include="([^"]+)"\s+Version="([^"]+)"')
PACKAGE_VERSION = re.compile(r'<PackageVersion\s+Include="([^"]+)"\s+Version="([^"]+)"')


def collect(root: Path, services: list[str]) -> dict[str, set[str]]:
    packages: dict[str, set[str]] = {}
    for svc in services:
        base = root / svc
        if not base.is_dir():
            print(f"skip (missing): {svc}", file=sys.stderr)
            continue
        files = list(base.rglob("*.csproj")) + list(base.rglob("Directory.Packages.props"))
        for f in files:
            text = f.read_text(encoding="utf-8", errors="ignore")
            for pattern in (PACKAGE_REF, PACKAGE_VERSION):
                for name, version in pattern.findall(text):
                    packages.setdefault(name, set()).add(version.lstrip("v"))
    return packages


def query(queries: list[dict]) -> list[dict]:
    body = json.dumps({"queries": queries}).encode()
    req = urllib.request.Request(
        OSV_BATCH, data=body, headers={"Content-Type": "application/json"}
    )
    with urllib.request.urlopen(req, timeout=180) as resp:
        return json.load(resp)["results"]


def main() -> int:
    services = sys.argv[1:] or DEFAULT_SERVICES
    root = Path(__file__).resolve().parent.parent
    packages = collect(root, services)

    queries = [
        {"package": {"name": name, "ecosystem": "NuGet"}, "version": version}
        for name, versions in sorted(packages.items())
        for version in sorted(versions)
    ]
    if not queries:
        print("no NuGet packages found — check the service names", file=sys.stderr)
        return 2

    print(f"packages={len(packages)} versions={len(queries)}", file=sys.stderr)
    results = query(queries)

    hits = 0
    for q, r in zip(queries, results):
        for vuln in r.get("vulns", []):
            hits += 1
            name, version = q["package"]["name"], q["version"]
            summary = (vuln.get("summary") or "").replace("\t", " ")[:100]
            print(f"{name}\t{version}\t{vuln['id']}\t{summary}")

    print(f"total_vulns={hits}", file=sys.stderr)
    return 1 if hits else 0


if __name__ == "__main__":
    sys.exit(main())
