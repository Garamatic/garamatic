#!/usr/bin/env bash
# Infrastructure-as-code scan: Dockerfiles.
#
# Why this exists: the image gate (bin/image-sca.sh) and the dependency gates
# only see what is *inside* a built artefact. They cannot see that an image runs
# as root or that a base tag floats on `:latest`. Those are properties of the
# build input, and a service can be functionally perfect and still misconfigured.
#
# Scope is Dockerfiles only: this trivy build does not detect docker-compose
# files, and that is measured (`--format json` reports Dockerfile targets and
# nothing else), not assumed. Compose-level properties — published management
# ports, default credentials, network tiers — are asserted by
# security-review/proofs/scorecard.sh (VULN-07, VULN-14), which reads those
# files directly. Do not widen this comment to claim compose coverage.
#
# Exit codes: 0 = nothing unaccepted, 1 = CRITICAL/HIGH/MEDIUM misconfiguration
# not listed in security-review/iac/accepted.tsv, 2 = tooling unavailable.
#
# Usage: bin/iac-scan.sh [path ...]        (default: the repository root)
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$REPO/security-review/iac"
ACCEPTED="$OUT/accepted.tsv"
mkdir -p "$OUT"

TARGETS=("$@")
[ ${#TARGETS[@]} -eq 0 ] && TARGETS=("$REPO")

command -v nix >/dev/null 2>&1 || { echo "nix is required (provides trivy)"; exit 2; }

JSON="$OUT/trivy-config.json"
# --skip-dirs keeps build output and vendored dependencies out of the scan: a
# node_modules copy of a Dockerfile is not this repository's instruction.
nix run nixpkgs#trivy -- config --quiet --format json \
  --severity CRITICAL,HIGH,MEDIUM \
  --skip-dirs node_modules --skip-dirs .venv --skip-dirs bin --skip-dirs obj \
  -o "$JSON" "${TARGETS[@]}" >/dev/null 2>&1
rc=$?
if [ $rc -ne 0 ] && [ ! -s "$JSON" ]; then
  echo "trivy config failed (exit $rc)"
  exit 2
fi

# Classification is Python: "accepted" needs to be a documented decision per
# (rule, target), not a blanket suppression of a rule id.
python3 - "$JSON" "$ACCEPTED" <<'PY'
import json, os, sys

path, accepted_path = sys.argv[1], sys.argv[2]
accepted = {}
with open(accepted_path) as fh:
    for line in fh:
        line = line.rstrip("\n")
        if not line or line.startswith("#"):
            continue
        parts = line.split("\t")
        if len(parts) < 2:
            continue
        accepted[(parts[0].strip(), parts[1].strip())] = parts[2] if len(parts) > 2 else ""

with open(path) as fh:
    doc = json.load(fh)

findings = []
for result in doc.get("Results") or []:
    target = result.get("Target", "")
    for m in result.get("Misconfigurations") or []:
        if m.get("Status") != "FAIL":
            continue
        findings.append({
            "id": m.get("ID", ""),
            "severity": m.get("Severity", ""),
            "target": target,
            "line": (m.get("CauseMetadata") or {}).get("StartLine", 0),
            "title": (m.get("Title") or "").strip(),
        })

repo = os.path.dirname(os.path.dirname(os.path.abspath(path)))
open_ids = []
if not findings:
    print("no CRITICAL/HIGH/MEDIUM misconfiguration found")
else:
    print("%-10s %-9s %-6s %-38s %s" % ("RULE", "SEVERITY", "LINE", "TARGET", "STATUS"))
    print("-" * 100)
    for f in sorted(findings, key=lambda x: (x["target"], x["id"])):
        tgt = f["target"]
        if tgt.startswith(repo + "/"):
            tgt = tgt[len(repo) + 1:]
        rel = tgt
        key = (f["id"], rel)
        status = "ACCEPTED" if key in accepted else "OPEN"
        if status == "OPEN":
            open_ids.append(f)
        print("%-10s %-9s %-6s %-38s %s" % (f["id"], f["severity"], f["line"], rel[:38], status))
        if status == "OPEN":
            print("           %s" % f["title"])
    print("-" * 100)

sys.exit(1 if open_ids else 0)
PY
status=$?

if [ $status -eq 0 ]; then
  echo "ok: no unaccepted CRITICAL/HIGH/MEDIUM IaC misconfiguration"
else
  echo "FAIL: unaccepted misconfiguration above."
  echo "      Fix it, or record why it is deliberate in security-review/iac/accepted.tsv."
fi
exit $status
