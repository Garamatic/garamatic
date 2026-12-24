# The gates the pipeline runs (.github/workflows/). Local and CI call the same
# recipes and the same script, so they cannot drift into two different gates.
#
# `ci` used to be `lint test` where both halves ended in `|| echo ...`: the
# target printed "pre-commit not installed — skipping" and exited 0 no matter
# what, so it could never fail. Anything wired to it would have been decorative.
ci: lint unit test sec

# Everything except the Docker-based integration suite — what a laptop without
# a daemon can still run, and what the dev branch pipeline runs on every push.
ci-fast: lint unit

lint:
    pre-commit run --all-files

# Every service's fast suite, one script (bin/unit-tests.sh) so a pipeline job
# and a local run execute the same commands.
unit:
    bash bin/unit-tests.sh

test:
    make test

# Proves a fresh clone can generate the credentials compose requires
# (VULN-30: `make secrets` broke twice without any other check noticing).
setup-check:
    python3 bin/setup-check.py

# ── Security review scorecard ──
# Baseline (2026-11-23): 17 of 17 findings open. Remediation (2026-12-12): 1 open,
# 16 closed. See security-review/proofs/RESULTS.md.
# `just sec-strict` exits 1 while anything is open, so it is a release gate once
# VULN-01 (key revocation + history rewrite) is dealt with.
# The AI/agentic chapter lives alongside: `just ai-sec`, findings in
# security-review/ai-agentic-findings.md (9 of 9 open, 2026-11-30).
sec:
    ./security-review/proofs/scorecard.sh
    python3 bin/check-findings-register.py
    python3 bin/check-threat-model.py
    python3 bin/check-workflows.py
    python3 bin/pin-images.py --check
    python3 bin/check-mail-template-escaping.py
    python3 bin/check-mail-send-auth.py
    python3 bin/check-ticket-access.py
    python3 bin/check-odoo-money-path.py --id VULN-65
    python3 bin/check-odoo-money-path.py --id VULN-67
    python3 bin/check-odoo-money-path.py --id VULN-68
    bash bin/check-odoo-tests-build.sh
    bash bin/check-alert-rules.sh
    bash bin/secret-scan.sh
    bash bin/secret-scan.sh history
    bash bin/secret-scan.sh --selftest

# VULN-01: two scopes, because they answer different questions. `range` asks
# whether this work introduced a secret; `history` asks whether history holds
# anything other than the two dead demo literals the rewrite plan removes, and
# `--selftest` proves the scan can fail at all.
sec-secrets:
    bash bin/secret-scan.sh
    bash bin/secret-scan.sh history
    bash bin/secret-scan.sh --selftest

sec-strict:
    ./security-review/proofs/scorecard.sh --strict

# Supply-chain determinism (VULN-17): resolve every compose image and Dockerfile
# base to its index digest. Offline; `--refresh` re-resolves on purpose.
pin-images:
    python3 bin/pin-images.py

pin-images-check:
    python3 bin/pin-images.py --check

# T-70/VULN-58: the detection rules must parse *and* each must fire on the traffic
# shape it is written for. `promtool test rules` answers the second question; a
# rule that only parses is a paragraph with syntax.
sec-alerts:
    bash bin/check-alert-rules.sh

# T-38/VULN-57: checks the live stack's pages against the nonce policy — every
# data-csp-* action resolves, every inline block carries the nonce, each parses.
sec-csp-pages:
    python3 security-review/proofs/csp_pages_check.py

sec-proofs:
    OTEL_SDK_DISABLED=true uv run --project agentic-service --extra dev pytest security-review/proofs -v

# End-to-end HTTP proof of the portal session (VULN-04): starts the real
# ticket-masala on :5199 with a throwaway SQLite file, drives the magic-link
# flow, asserts 401 without the cookie, kills the process. Needs the .NET SDK.
sec-e2e:
    ./security-review/proofs/portal_session_e2e.sh

# End-to-end proof of VULN-55 (T-05): a forged From: cannot become a ticket.
# Needs Docker (a throwaway GreenMail IMAP server) and the .NET SDK.
sec-email-e2e:
    ./security-review/proofs/email_ingestion_e2e.sh

# Non-destructive rehearsal of the VULN-01 history rewrite: clones ticket-masala,
# rewrites the clone, proves the key is gone. Never touches this repository.
sec-rewrite-plan:
    ./security-review/proofs/vuln_01_rewrite_plan.sh

# AI / agentic chapter (module 3). Baseline (2026-11-30): 9 of 9 open.
# See security-review/ai-agentic-findings.md and proofs/AI-RESULTS.md.
ai-sec:
    ./security-review/proofs/ai_scorecard.sh

ai-sec-strict:
    ./security-review/proofs/ai_scorecard.sh --strict

# Proves the human-approval gate is agent-bypassable, using the real handlers.
ai-sec-approval:
    cd agentic-service && PYTHONPATH=src .venv/bin/python ../security-review/proofs/ai_self_approval.py

# DAST (module 2): local throwaway agentic-service + OWASP ZAP + targeted checks.
# Needs ZAP at ~/.cache/garamatic-dast/zap — see security-review/dast/README.md.
# Exit 1 while DAST findings remain open.
dast:
    ./security-review/dast/run-dast.sh

# Targeted HTTP checks only (~10 s, no ZAP).
dast-quick:
    SKIP_ZAP=1 ./security-review/dast/run-dast.sh

# Image-level SCA (module 5): OS-package CVEs + CycloneDX SBOM per image.
# Tools come from nixpkgs, so this works on any machine with nix.
# Baseline 2026-12-13: portal 80 fixable -> 0, masala-web 80 -> 0,
# agentic 56 (9 fixable) -> 0 fixable / 47 unfixable upstream.
sca-images:
    ./bin/image-sca.sh

# One image: just sca-image demo-portal
sca-image $image:
    ./bin/image-sca.sh {{image}}

# Python dependency audit (module 5). Audits the exported uv.lock, not a live
# venv, so CI needs no resolved environment. Baseline 2026-12-13: 97 advisories
# in 23 packages -> 0.
sca-python:
    ./bin/python-audit.sh

# Infrastructure-as-code scan (module 5): Dockerfiles. Root users and floating
# tags are build-input properties that no dependency or image scan can see.
# Baseline 2026-12-13: 6 x DS-0002 + 1 x DS-0001 -> 0 unaccepted.
sca-iac:
    ./bin/iac-scan.sh

# Active (attack) scan — real payloads, not just spider+passive. Needs the demo
# stack up. Reports land in security-review/dast/results/zap-active-<target>/.
# Only the unauthenticated surface is reachable: see dast/active-scan.md.
dast-active:
    docker run --rm --network garamatic_app \
      -v "$PWD/security-review/dast:/zap/plans:ro" \
      -v "$PWD/security-review/dast/results/zap-active-ticketmasala:/zap/wrk:rw" \
      ghcr.io/zaproxy/zaproxy:stable zap.sh -cmd -autorun /zap/plans/zap-active-tm.yaml

dast-active-portal:
    docker run --rm --network garamatic_edge \
      -v "$PWD/security-review/dast:/zap/plans:ro" \
      -v "$PWD/security-review/dast/results/zap-active-portal:/zap/wrk:rw" \
      ghcr.io/zaproxy/zaproxy:stable zap.sh -cmd -autorun /zap/plans/zap-active-portal.yaml

# Authenticated active scan of the STAFF surface, reached through a cookie-injecting
# proxy because ZAP's own form/replacer auth failed against this app (see
# security-review/dast/active-scan.md). ~10 min.
# ⚠ Writes: it creates and deletes records. Run against a disposable demo DB and
# re-seed afterwards with `docker compose up -d --force-recreate ticket-masala`.
dast-active-staff:
    ./security-review/dast/run-staff-scan.sh

# ── Report build ──
# regenerates security-review/risk-matrix.md + report/risk-matrix.png from one
# data table, then fails if the register, the matrix and the report disagree.
threat-model:
    python3 bin/risk-matrix.py
    python3 bin/check-threat-model.py

# Builds security-review/report/report.pdf (pandoc + weasyprint, no network).
# The contents page carries real page numbers, so it is computed by rendering once.
report: threat-model
    python3 bin/report-toc.py

# ── Commit sweep ──
commit-sweep:
    @echo "=== Last 10 commits ==="
    git log --oneline -10
    @echo ""
    @echo "=== Unpushed ==="
    git log --oneline @{u}..HEAD 2>/dev/null || echo "  (no upstream)"
    @echo ""
    git status --short || echo "  (clean)"

# ── End of shift ──
eos:
    @echo "=== 1/5 Tests ==="
    -just ci
    @echo "=== 2/5 Commit sweep ==="
    -just commit-sweep
    @echo "=== 3/5 Worksheet? ==="
    @ls -t worksheets/ 2>/dev/null | head -3 || echo "  (none)"
    @echo "=== 4/5 Feedback? ==="
    @head -5 FEEDBACK.md 2>/dev/null || echo "  (none)"
    @echo "=== 5/5 Tree clean? ==="
    git status --short || echo "  (clean)"
