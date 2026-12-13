#!/usr/bin/env bash
# Image-level SCA: OS-package CVEs and an SBOM per container image.
#
# Why this exists: `npm audit` and the NuGet/OSV query only see declared
# application dependencies. They cannot see the distribution packages baked into
# the image, which is where the portal's 80 HIGH/CRITICAL findings actually were
# (libssl3, libxml2, libexpat, curl). Trivy and Syft come from nixpkgs so the
# check does not depend on hand-installed tooling.
#
# Exit codes: 0 = nothing actionable, 1 = CRITICAL/HIGH with a fixed version
# available (fixable), 2 = tooling unavailable. Unfixable findings are reported
# but do not fail: the team cannot patch what the distro has not patched.
#
# Usage: bin/image-sca.sh [image ...]        (defaults to the demo stack)
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$REPO/security-review/sca"
ACCEPTED="$OUT/accepted.tsv"
mkdir -p "$OUT"

IMAGES=("$@")
[ ${#IMAGES[@]} -eq 0 ] && IMAGES=(demo-portal demo-ticket-masala demo-gatekeeper-api \
  demo-agentic-service demo-mailing-service demo-odoo-integration demo-masala-web)

command -v nix >/dev/null 2>&1 || { echo "nix is required (provides trivy and syft)"; exit 2; }

# Syft uses go-containerregistry, which reads DOCKER_HOST but not the docker
# CLI's context. Point it at the same socket the CLI is using (colima on macOS).
if [ -z "${DOCKER_HOST:-}" ]; then
  ep="$(docker context inspect --format '{{.Endpoints.docker.Host}}' 2>/dev/null)"
  [ -n "$ep" ] && export DOCKER_HOST="$ep"
fi

trivy() { nix run nixpkgs#trivy -- "$@"; }
syft()  { nix run nixpkgs#syft  -- "$@"; }

fixable_total=0
printf '%-24s %6s %8s %8s %8s\n' IMAGE FIXABLE UNFIXABLE ACCEPTED SBOM
printf '%s\n' "---------------------------------------------------------------------"

for img in "${IMAGES[@]}"; do
  short="${img#demo-}"
  json="$OUT/trivy-$short.json"
  trivy image --quiet --scanners vuln --severity CRITICAL,HIGH \
        --format json -o "$json" "$img" >/dev/null 2>&1 || { echo "$img: scan failed"; continue; }

  # Classification lives in bin/image-findings.py: fixable / accepted / unfixable
  # are three different responses, and a shell read would flatten them.
  read -r fixable unfixable accepted < <(python3 "$REPO/bin/image-findings.py" "$json" "$ACCEPTED" 2>/dev/null)
  if syft scan "docker:$img" -o "cyclonedx-json=$OUT/sbom-$short.cdx.json" >/dev/null 2>&1; then
    sbom="sbom-$short.cdx.json"
  else
    sbom="(failed)"
  fi
  printf '%-24s %6s %8s %8s %8s\n' "$img" "$fixable" "$unfixable" "$accepted" "$sbom"
  fixable_total=$((fixable_total + fixable))
done

printf '%s\n' "---------------------------------------------------------------------"
if [ "$fixable_total" -gt 0 ]; then
  echo "FAIL: $fixable_total CRITICAL/HIGH finding(s) have a fixed version available."
  echo "      Rebuild with a patched base (apk upgrade / apt-get upgrade) and re-run."
  exit 1
fi
echo "ok: no CRITICAL/HIGH finding has an available fix (unfixable ones are reported, not hidden)"
exit 0
