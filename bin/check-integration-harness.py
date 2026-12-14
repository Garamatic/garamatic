#!/usr/bin/env python3
"""Check that the integration harness can actually run.

`make test` reported a dependency failure for months and nobody noticed, because
the message reads like infrastructure rather than like a broken gate:

  * the `odoo` healthcheck ran `wget`, and the `odoo:17` image has no `wget` — so
    the probe could never succeed and `integration_runner` was never started;
  * `ticket-masala` and `gatekeeper-api` were given `RabbitMQ__HostName` and no
    credentials, so the connector fell back to `guest`, which RabbitMQ refuses
    from another container. Every ingestion assertion would have failed — it was
    only invisible because the suite never started.

Both are visible in the compose file without Docker, which is what this checks.

Usage: python3 bin/check-integration-harness.py [--id VULN-75]
Exit 0 when the harness can start, 1 with the reason otherwise.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
COMPOSE = ROOT / "integration-tests/docker/docker-compose.test.yml"

# Binaries the images this harness uses are known not to carry. `wget` is absent
# from odoo:17 (verified: `command -v wget` empty, `curl` and `python3` present).
MISSING_FROM_IMAGES = {"odoo": {"wget"}}


def service_blocks(text: str) -> dict[str, str]:
    out: dict[str, str] = {}
    current = None
    buf: list[str] = []
    for line in text.splitlines(keepends=True):
        m = re.match(r"^  ([a-z0-9-]+):\s*$", line)
        if m:
            if current:
                out[current] = "".join(buf)
            current, buf = m.group(1), []
        elif current:
            buf.append(line)
    if current:
        out[current] = "".join(buf)
    return out


def strip_comments(text: str) -> str:
    """Drop `#` comments: the fix for this defect explains itself in one, and a
    checker that reads a comment as code reports the note about the bug as the
    bug. (Second time this review has shipped that exact mistake.)"""
    return "\n".join(line.split("#", 1)[0] for line in text.splitlines())


def check() -> list[str]:
    problems: list[str] = []
    text = COMPOSE.read_text()
    blocks = service_blocks(text)
    if not blocks:
        return ["could not parse any service from the test compose file"]

    # 1. no healthcheck may call a binary its image does not have
    for name, block in blocks.items():
        image = re.search(r"^\s+image:\s*(\S+)", block, re.M)
        base = (image.group(1).split(":")[0].split("/")[-1] if image else name)
        banned = MISSING_FROM_IMAGES.get(base, set())
        hc = re.search(r"healthcheck:\n((?:\s{6,}.*\n)+)", block)
        if not hc or not banned:
            continue
        probe = strip_comments(hc.group(1))
        for binary in banned:
            if re.search(rf"\b{re.escape(binary)}\b", probe):
                problems.append(
                    f"{name}: healthcheck calls '{binary}', which the {base} image does not "
                    f"contain — the probe can never succeed and nothing downstream starts"
                )

    # 2. every service that is told where the broker is must also be told who it is
    for name, block in blocks.items():
        if name == "rabbitmq":
            continue
        code = strip_comments(block)
        has_host = re.search(r"RabbitMQ__Host(Name)?=", code)
        if not has_host:
            continue
        user = re.search(r"RabbitMQ__User\w*=", code, re.I)
        password = re.search(r"RabbitMQ__Password=", code)
        if not user or not password:
            problems.append(
                f"{name}: RabbitMQ__HostName is set with no RabbitMQ__UserName/Password, so the "
                f"connector falls back to guest, which the broker refuses from another container"
            )
    return problems


def main(argv: list[str]) -> int:
    problems = check()
    if problems:
        for p in problems:
            print(f"FAIL VULN-75: {p}")
        return 1
    print("ok VULN-75: the harness can start — no healthcheck calls a missing binary, and every "
          "broker-connected service has credentials")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
