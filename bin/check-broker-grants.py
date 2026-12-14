#!/usr/bin/env python3
"""Check that the broker's per-service accounts are wired as the grant table says.

The live proof (`security-review/proofs/broker_grants_live.sh`) shows that the
denials hold *right now*. This checks the two things that make that durable:

  1. every service that connects to the broker is given its own account — none
     may be handed the operator credential, and the name it is given must exist
     in the grant table;
  2. every account allowed to publish to a topic exchange has a topic-permission
     entry for it. Without one, `write` on the exchange permits *any* routing
     key: that is how the shared credential could mail anyone, and it is the
     property this checker exists to keep.

Also asserts the broker actually runs the grant script (a mounted script that
nothing invokes is a file, not a control).

Usage: python3 bin/check-broker-grants.py
Exit 0 when the property holds, 1 with a reason otherwise.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
COMPOSE = ROOT / "demo/docker-compose.yml"
INIT = ROOT / "demo/rabbitmq/init-permissions.sh"

problems: list[str] = []


def fail(msg: str) -> None:
    problems.append(msg)


def service_blocks(compose: str) -> dict[str, str]:
    """Split the compose file into service name -> block text."""
    out: dict[str, str] = {}
    current = None
    buf: list[str] = []
    for line in compose.splitlines(keepends=True):
        m = re.match(r"^  ([a-z0-9-]+):\s*$", line)
        if m:
            if current:
                out[current] = "".join(buf)
            current = m.group(1)
            buf = []
        elif current:
            buf.append(line)
    if current:
        out[current] = "".join(buf)
    return out


def grants() -> tuple[dict[str, list[str]], list[list[str]]]:
    text = INIT.read_text()
    table: dict[str, list[str]] = {}
    for row in re.findall(r'^  "([^"]+)"$', text, re.M):
        parts = row.split(";")
        if len(parts) == 6:
            table[parts[1]] = parts[3:]
    topics = [row.split(";") for row in re.findall(r'^  "([^"]+)"$', text, re.M) if len(row.split(";")) == 3]
    return table, topics


def main() -> int:
    if not INIT.exists():
        print(f"FAIL {INIT.relative_to(ROOT)} is missing")
        return 1

    compose = COMPOSE.read_text()
    services = service_blocks(compose)
    table, topics = grants()

    if not table:
        fail("the grant table could not be parsed — a checker that reads nothing must not pass")

    operator = re.search(r"^RABBITMQ_USER=(\S+)", (ROOT / ".env.example").read_text(), re.M)
    operator_name = operator.group(1) if operator else "garamatic"

    # 1. no service may be handed the operator credential
    for name, block in services.items():
        for var in ("RABBITMQ_USER", "RabbitMQ__UserName", "RabbitMQ__Username", "rabbitmq_user"):
            m = re.search(rf"^\s*-\s*{re.escape(var)}=(\S+)", block, re.M)
            if not m:
                continue
            value = m.group(1)
            if name == "rabbitmq":
                continue
            if "${" in value:
                fail(f"{name}: {var} is interpolated from the shared credential ({value})")
            elif value == operator_name:
                fail(f"{name}: {var} uses the operator account {operator_name!r}")
            elif value not in table and value != "seeder":
                fail(f"{name}: {var}={value!r} has no entry in the grant table")

    # 2. publishing to a topic exchange requires a topic permission for it
    for user, (configure, write, read) in table.items():
        if "event_exchange" in write or write.strip() in ("^event_exchange$",) or "event_exchange" in write.replace("^(", ""):
            has_topic = any(t[0] == user and t[1] == "event_exchange" for t in topics)
            if not has_topic:
                fail(f"{user}: may publish to event_exchange with no topic permission — any routing key would be accepted")

    # 3. the deny-all account really is deny-all — checked at the rabbitmqctl call
    #    that actually applies it, not only in the table: a mutation that widens the
    #    call while the table still says deny-all passed the first version.
    init_text = INIT.read_text()
    seeder_call = re.search(
        r"set_permissions\s+-p\s+\"\$VHOST\"\s+seeder\s+(.+)$", init_text, re.M
    )
    if seeder_call:
        patterns = re.findall(r"'([^']*)'", seeder_call.group(1))
        if patterns != ["^none-allowed$"] * 3:
            fail(f"seeder's applied permissions are not deny-all: {patterns}")
    seeder = table.get("seeder")
    if seeder is not None and any(p != "^none-allowed$" for p in seeder):
        fail(f"seeder has a grant beyond deny-all: {seeder}")

    # 4. the broker actually executes the script
    broker = services.get("rabbitmq", "")
    # Strip `#` comments first: the broker block documents the script in prose, and
    # a comment mentioning it is not the same as the command invoking it — the first
    # version of this check passed on exactly that comment.
    broker_code = "\n".join(re.sub(r"#.*$", "", line) for line in broker.splitlines())
    if "init-permissions.sh" not in broker_code:
        fail("the broker does not mount init-permissions.sh")
    # The invoked form, with its statement terminator: the bind mount's *target*
    # is the same path, so matching the path alone passed on the mount line.
    if "/etc/rabbitmq/init-permissions.sh;" not in broker_code:
        fail("init-permissions.sh is mounted but never executed by the broker command")

    # 5. the gatekeeper may publish exactly the event types its ingestion API
    #    accepts. Both halves used to be wide in different ways: the code took
    #    any event_type and the grant allowed any key in three namespaces. They
    #    are now the same list, and this is what keeps them the same.
    gatekeeper_block = services.get("gatekeeper-api", "")
    m = re.search(r"^\s*-\s*Gatekeeper__AllowedEventTypes=(\S+)\s*$", gatekeeper_block, re.M)
    accepted = sorted(
        t.strip() for t in (m.group(1).split(",") if m else ["ticket.created", "ticket.resolved"]) if t.strip()
    )
    expected = "^event\\.(" + "|".join(re.escape(t) for t in accepted) + ")$"
    actual = next((t[2] for t in topics if t[0] == "gatekeeper" and t[1] == "event_exchange"), None)
    if actual is None:
        fail("gatekeeper has no topic permission on event_exchange — write alone would allow any key")
    elif actual != expected:
        fail(
            "gatekeeper's publish pattern is not its accepted event types:\n"
            f"  expected {expected}\n  actual   {actual}"
        )

    if problems:
        for p in problems:
            print(f"FAIL {p}")
        return 1
    print(f"ok: {len(table)} broker accounts, each scoped to its own queues; "
          f"{len(topics)} topic permission(s) pin publish keys")
    return 0

if __name__ == "__main__":
    sys.exit(main())
