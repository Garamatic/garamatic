# Image-level SCA — Trivy and Syft via Nix

`npm audit` and the NuGet/OSV query only see *declared application dependencies*.
They cannot see the distribution packages baked into a container image, and that is
where this stack's largest supply-chain exposure turned out to be.

Both tools come from `nixpkgs`, so the check does not depend on anything hand
installed:

```bash
just sca-images                 # every demo image
just sca-image demo-portal      # one image
bin/image-sca.sh                # same thing, writes security-review/sca/
```

Tools: `trivy` 0.77.0, `syft` (both `nix run nixpkgs#…`). Trivy's vulnerability DB
is downloaded on first run.

## Baseline, before the fix (2026-12-13)

CRITICAL/HIGH only, all with a fixed version available upstream:

| Image | Base | C/H |
|---|---|---|
| `demo-portal` | alpine 3.21.3 | **80** |
| `demo-masala-web` | alpine 3.21.3 | **80** |
| `demo-agentic-service` | debian 13.8 slim | **56** |
| `demo-ticket-masala`, `-gatekeeper-api`, `-mailing-service`, `-odoo-integration` | ubuntu 24.04 chiselled | 1 each |

The portal's 80 were entirely base packages — `libexpat` 13, `libxml2` 13,
`libssl3` 9, `libcrypto3` 9, `libpng` 6, `curl` 5, `pcre2` 4 — none of them from
our source code. Two of the three CRITICALs were `libssl3`/`libcrypto3` and
`brotli-libs`.

## After

| Image | Fixable | Unfixable | Accepted | Note |
|---|---|---|---|---|
| `demo-portal` | 0 | 0 | 0 | `apk upgrade --no-cache` |
| `demo-masala-web` | 0 | 0 | 0 | `apk upgrade --no-cache` |
| `demo-agentic-service` | 0 | 47 | 0 | `apt-get upgrade`; the rest have no distro fix |
| the four .NET images | 0 | 0 | 1 each | `libc6`, accepted — see below |

**80 → 0** on both Alpine images. **56 → 47 unfixable** on agentic: `apt-get
upgrade` closed the 9 that were fixable. The remaining 47 are the `util-linux`
family (`bsdutils`, `libmount1`, `libblkid1`, `login`, `mount`, …) on Debian 13
trixie, and Trivy reports **no fixed version** for them. Switching to
`python:3.12-slim-bookworm` was tested and is worse (87 C/H, 16 fixable), so the
current base is the better of the two.

## The one accepted exception

`CVE-2026-136270` (`libc6`, 2.39-0ubuntu8.12 → 8.13) appears in all four .NET
images. They are built on `mcr.microsoft.com/dotnet/nightly/aspnet:10.0-noble-chiseled-extra`,
which contains **no package manager**, so nothing in a Dockerfile can upgrade it.
Pulling the newest published base still ships 8.12 — the fix is not in any tag we
can pin. It is recorded in `accepted.tsv` with that reason so the gate fails on
*new* fixable findings instead of being permanently red for a finding we cannot act
on.

## How the gate reads its own results

`bin/image-findings.py` sorts every CRITICAL/HIGH into three buckets, because they
need three different responses:

- **fixable** — a fix exists and nothing stops us taking it → **exit 1**
- **accepted** — a fix exists that this repository cannot take, listed with a reason
- **unfixable** — the distribution has not patched it → reported, never hidden

Accepted entries match on `(CVE id, package)` as a pair, so the same CVE in a
different package still fails. Verified by deleting the entry: the gate flips to
`exit 1` and names the finding; restoring it returns `exit 0`.

## SBOMs

`syft scan docker:<image> -o cyclonedx-json` writes
`sbom-<image>.cdx.json` (CycloneDX 1.6). The portal SBOM lists 1275 components.
Syft reads `DOCKER_HOST` but not the docker CLI context, so `bin/image-sca.sh`
resolves the socket from `docker context inspect` — on macOS with colima that is
`~/.config/colima/default/docker.sock`, and without it Syft fails with "docker not
available" while the `docker` CLI works fine.

## Limits

- Image scan only: no IaC misconfiguration scanning (`trivy config`) and no secret
  scanning (gitleaks covers that).
- The Trivy DB moves; a scan is a snapshot of that day. Re-run after any base
  change (`just sca-images`).
- `apk upgrade` / `apt-get upgrade` make the build *less* reproducible by design —
  they take whatever the distro has published. That is a deliberate trade against
  shipping known-vulnerable packages, and it is why digest pinning alone would not
  have fixed these images.
