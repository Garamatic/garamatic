#!/usr/bin/env python3
"""Assert that every compose service talking to RabbitMQ carries credentials.

Why this exists: removing the `guest:guest` default is a literal check, and it
passed while the messaging layer was dead. `RabbitMqPublisher` falls back to the
built-in `guest` account when `RabbitMQ:UserName` / `RabbitMQ:Password` are
absent, so a service can look configured and still fail to authenticate. The
property that actually matters is structural, not lexical.

Usage: python3 amqp-credential-check.py demo/docker-compose.yml
Prints a space-separated list of offenders ("service:MissingKey"); empty = clean.
Exit code 1 when offenders exist, so it can be used as a gate.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

# Every way a service in this stack is told where the broker is, and the keys it
# must carry alongside. Three styles exist: the .NET configuration keys, the
# pydantic settings used by agentic-service, and the management-API probe in the
# seeding orchestrator. A check that only knew one style reported a clean file
# while three containers authenticated as the account VULN-07 deleted.
MARKERS: tuple[tuple[str, tuple[str, ...]], ...] = (
    ("RabbitMQ__HostName", ("RabbitMQ__UserName", "RabbitMQ__Password")),
    ("rabbitmq_host=", ("rabbitmq_user=", "rabbitmq_pass=")),
    ("RABBITMQ_URL=", ("RABBITMQ_USER=", "RABBITMQ_PASSWORD=")),
)


def offenders(path: Path) -> list[str]:
    text = path.read_text()
    # Split on two-space-indented service keys; good enough for these files and
    # far less brittle than a YAML dependency for a single structural question.
    # The split consumes the two-space indent, so each block starts with the bare
    # key. Anchoring on the indent here silently matched nothing and reported a
    # clean file no matter what the compose file said.
    blocks = re.split(r"^  (?=[a-z0-9][a-z0-9-]*:)", text, flags=re.M)
    found: list[str] = []
    for block in blocks:
        name = re.match(r"([a-z0-9][a-z0-9-]*):", block)
        if not name:
            continue
        for marker, required in MARKERS:
            if marker not in block:
                continue
            for key in required:
                if key not in block:
                    found.append(f"{name.group(1)}:{key.strip('=')}")
    return found


def main() -> int:
    if len(sys.argv) != 2:
        print("usage: amqp-credential-check.py <compose-file>", file=sys.stderr)
        return 2
    bad = offenders(Path(sys.argv[1]))
    print(" ".join(bad))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
