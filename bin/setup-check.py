#!/usr/bin/env python3
"""Prove that a fresh clone can generate the credentials the stack requires.

Why this exists: `make secrets` is the only documented way to produce `.env`,
and it broke twice without any other check noticing.

  1. A `#` comment *inside* a '\\'-continued recipe was handed to the shell,
     which commented out the rest of the joined line and ended the command
     early ("syntax error: unexpected end of file"). `make -n | sh -n` does not
     catch this — the defect only appears when the recipe actually executes.
  2. `METRICS_TOKEN` was written to `.secrets/metrics_token` but never appended
     to `.env`, so `${METRICS_TOKEN:?...}` stopped `docker compose` for everyone
     who already had an `.env` from before the variable existed.

Both are invisible in review and fatal on a clean checkout, so they are checked
by execution: copy the build inputs to a temp dir, run `make secrets` with no
`.env` present, and require that every variable compose demands is produced.

Usage: python3 bin/setup-check.py
Exit 1 lists every variable the documented setup fails to generate.
"""

from __future__ import annotations

import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
COMPOSE = ["demo/docker-compose.yml", "docker-compose.tunnel.yml"]
REQUIRED = re.compile(r"\$\{([A-Z_][A-Z0-9_]*):\?")


def required_vars() -> set[str]:
    """Variables compose refuses to start without."""
    names: set[str] = set()
    for rel in COMPOSE:
        path = ROOT / rel
        if path.exists():
            names |= set(REQUIRED.findall(path.read_text()))
    return names


def run_secrets() -> tuple[bool, str, dict[str, str], Path | None]:
    """Run `make secrets` in a throwaway copy, returning the generated values."""
    tmp = Path(tempfile.mkdtemp(prefix="setup-check."))
    shutil.copy2(ROOT / "Makefile", tmp / "Makefile")
    shutil.copytree(ROOT / "scripts", tmp / "scripts")

    proc = subprocess.run(
        ["make", "secrets"], cwd=tmp, capture_output=True, text=True, timeout=120
    )
    if proc.returncode != 0:
        detail = (proc.stderr or proc.stdout).strip().splitlines()[-1:]
        return False, " ".join(detail) or "make secrets failed", {}, tmp

    env_file = tmp / ".env"
    if not env_file.exists():
        return False, "make secrets produced no .env", {}, tmp

    values: dict[str, str] = {}
    for line in env_file.read_text().splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, _, value = line.partition("=")
        values[key] = value
    return True, "", values, tmp


def check_partial_repair(need: set[str]) -> list[str]:
    """A partially initialised .env must be completed, not declared done.

    This is the state that actually broke the stack: `.env` held the older
    variables and `.secrets/metrics_token` already existed, so the target said
    "already holds generated credentials" while compose refused to start for
    want of METRICS_TOKEN. A clean-clone test alone never reaches it.
    """
    tmp = Path(tempfile.mkdtemp(prefix="setup-partial."))
    try:
        shutil.copy2(ROOT / "Makefile", tmp / "Makefile")
        shutil.copytree(ROOT / "scripts", tmp / "scripts")
        (tmp / ".secrets").mkdir()
        # Only the two oldest variables, plus a stale token file that must NOT
        # be trusted over .env.
        (tmp / ".env").write_text("RABBITMQ_USER=garamatic\nRABBITMQ_PASSWORD=keep-me\n")
        (tmp / ".secrets" / "metrics_token").write_text("stale-token\n")

        proc = subprocess.run(
            ["make", "secrets"], cwd=tmp, capture_output=True, text=True, timeout=120
        )
        if proc.returncode != 0:
            tail = (proc.stderr or proc.stdout).strip().splitlines()[-1:]
            return [f"`make secrets` failed on a partially initialised .env: {' '.join(tail)}"]

        values: dict[str, str] = {}
        duplicates: list[str] = []
        for line in (tmp / ".env").read_text().splitlines():
            if not line.strip() or line.lstrip().startswith("#") or "=" not in line:
                continue
            key, _, value = line.partition("=")
            if key in values:
                duplicates.append(key)
            values[key] = value

        problems = []
        missing = sorted(need - set(values))
        if missing:
            problems.append(
                "partially initialised .env was not repaired; still missing: "
                + ", ".join(missing)
            )
        if duplicates:
            problems.append("duplicate keys written to .env: " + ", ".join(sorted(set(duplicates))))
        if values.get("RABBITMQ_PASSWORD") != "keep-me":
            problems.append("existing credential was overwritten instead of preserved")

        token_file = tmp / ".secrets" / "metrics_token"
        if not token_file.exists():
            problems.append(".secrets/metrics_token was not written")
        elif token_file.read_text().strip() != values.get("METRICS_TOKEN"):
            problems.append(".secrets/metrics_token still disagrees with .env after repair")
        elif token_file.read_text().strip() == "stale-token":
            problems.append(".secrets/metrics_token kept the stale value")
        return problems
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def main() -> int:
    need = required_vars()
    if not need:
        print("FAIL no required variables found — did the compose files move?")
        return 1

    ok, error, generated, tmp = run_secrets()
    try:
        if not ok:
            print(f"FAIL `make secrets` did not complete: {error}")
            return 1

        missing = sorted(need - set(generated))
        empty = sorted(k for k in need & set(generated) if not generated[k])

        # The metrics token is consumed by Prometheus from a file, not the env,
        # so the two must agree or scraping fails while everything looks set.
        token_file = tmp / ".secrets" / "metrics_token"
        token_mismatch = False
        if (tmp / ".env").exists() and "METRICS_TOKEN" in generated:
            if not token_file.exists():
                token_mismatch = True
            elif token_file.read_text().strip() != generated["METRICS_TOKEN"]:
                token_mismatch = True

        problems = []
        if missing:
            problems.append(
                "compose requires these but `make secrets` did not produce them: "
                + ", ".join(missing)
            )
        if empty:
            problems.append("generated empty values for: " + ", ".join(empty))
        if token_mismatch:
            problems.append(
                ".secrets/metrics_token is missing or disagrees with METRICS_TOKEN in .env"
            )

        # A rejected seeded password silently seeds zero users, so check the policy.
        for key in ("MASALA_SEEDED_ADMIN_PASSWORD", "MASALA_SEEDED_EMPLOYEE_PASSWORD",
                    "MASALA_SEEDED_CUSTOMER_PASSWORD"):
            value = generated.get(key, "")
            if not value:
                continue
            checks = {
                "length>=8": len(value) >= 8,
                "upper": any(c.isupper() for c in value),
                "lower": any(c.islower() for c in value),
                "digit": any(c.isdigit() for c in value),
                "symbol": any(not c.isalnum() for c in value),
            }
            failed = [name for name, passed in checks.items() if not passed]
            if failed:
                problems.append(f"{key} violates the Identity policy: missing {', '.join(failed)}")

        if problems:
            print("\n".join(f"FAIL {p}" for p in problems))
            return 1

        print(f"ok: `make secrets` produced all {len(need)} required variables")
        print("ok: seeded passwords satisfy the Identity policy")
        print("ok: .secrets/metrics_token agrees with .env")
    finally:
        shutil.rmtree(tmp, ignore_errors=True)

    partial = check_partial_repair(need)
    if partial:
        print("\n".join(f"FAIL {p}" for p in partial))
        return 1
    print("ok: a partially initialised .env is completed without overwriting values")
    return 0


if __name__ == "__main__":
    sys.exit(main())
