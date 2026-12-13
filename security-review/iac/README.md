# Infrastructure-as-code scan — Trivy config via Nix

Every other gate in this review looks at an artefact: a lockfile, an image, a
running process. None of them can see that a Dockerfile never declares a `USER`,
or that a base tag floats on `:latest`. Those are properties of the *build input*,
and a service can be functionally perfect and still ship root.

```bash
just sca-iac            # trivy config over the ten Dockerfiles
bin/iac-scan.sh         # same, writes security-review/iac/trivy-config.json
```

Tools: `trivy` via `nix run nixpkgs#trivy`, so nothing is hand-installed.

## Scope, measured rather than assumed

Trivy scans **Dockerfiles only** here. That was verified, not guessed: passing
`--format json` over the repository root returns ten `dockerfile` targets and
nothing else — no `docker-compose` type appears. Compose-level properties
(published management ports, default credentials, network tiers) are therefore
asserted by `security-review/proofs/scorecard.sh` (VULN-07, VULN-14), which reads
those files directly. The header of `bin/iac-scan.sh` says the same; do not widen
it to claim compose coverage that does not exist.

## Baseline, before the fix (2026-12-13)

Seven findings, all CRITICAL/HIGH/MEDIUM:

| Rule | Severity | Target | What it meant |
|---|---|---|---|
| DS-0002 | HIGH | 6 Dockerfiles | No `USER` instruction → the container process ran as root |
| DS-0001 | MEDIUM | 1 Dockerfile | `:latest` base — two builds of one commit can differ |

## After

`0 unaccepted`, and the accepted-list is **empty**.

The six root images: portal and masala-web moved to
`nginxinc/nginx-unprivileged:1.27-alpine` with `USER 101`; the .NET images already
carried `USER 1654`; the integration test-runner declares `USER node`. The
floating tag is pinned.

For the runner, non-root alone was not enough — its scripts write result artefacts
into bind-mounted directories, and virtiofs/colima presents those as `root:root`.
The Makefile hands `/test-results` and `/test-logs` to uid 1000 before the stack
starts. Measured, not assumed: a write as `node` failed before the chown and
succeeded after.

## One accepted entry that was wrong, and was removed

`accepted.tsv` previously carried `DS-0002` for the test-runner, justified by a
claim that the container bind-mounts `/var/run/docker.sock` and must match the
socket's ownership. It does not: the compose service mounts the test tree, the two
result directories and `integration-contracts`, and nothing else. The suppression
was both unfounded and unnecessary once the image ran as non-root, so it was
deleted rather than re-worded — a suppression that cannot be defended is worse
than a finding.

Deleting it also improves the script's honesty: with the entry present, a
mutation that reintroduced the defect reported `ACCEPTED` and the gate passed.
That is exactly the "silently green" failure this file exists to prevent.

## Mutation tests

A gate that has never failed is not evidence:

| Mutation | Result |
|---|---|
| Delete `USER node` from the test-runner | `DS-0002 … OPEN`, exit 1 |
| Change `FROM node:20-alpine` to `node:latest` | `DS-0001 … OPEN`, exit 1 |
| Restore both | `0 unaccepted`, exit 0 |

The same two properties are also asserted offline in `scorecard.sh` as VULN-27,
so a machine without nix still measures them; both rows were mutation-tested the
same way.
