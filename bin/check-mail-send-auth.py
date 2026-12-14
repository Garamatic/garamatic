#!/usr/bin/env python3
"""Fail when mailing-service's direct-send endpoint can be called without a credential.

`POST /send` mails whatever address the caller names, with whatever subject and body
they supply, from this service's configured sender. Published on 0.0.0.0 and
unauthenticated, that is an open relay: measured, an anonymous request produced

    {"status":"sent","to":"victim@elsewhere.example"}

and the message arrived. The properties checked here are the ones that make the
refusal real rather than apparent: a token check inside the route, before the send;
a comparison against a named variable; and a compose file that forces the variable to
be present, so a deployment cannot start the stack without it.
"""

from __future__ import annotations

import pathlib
import sys

PROGRAM = pathlib.Path("mailing-service/src/MailingService/Program.cs")
COMPOSE = pathlib.Path("demo/docker-compose.yml")
TEST_COMPOSE = pathlib.Path("integration-tests/docker/docker-compose.test.yml")

VARIABLE = "MAILING_SEND_TOKEN"


def route_block(text: str) -> str | None:
    """The body of `app.MapPost("/send", ...)`, up to the matching terminator."""
    marker = 'app.MapPost("/send"'
    start = text.find(marker)
    if start == -1:
        return None
    end = text.find("\n});", start)
    if end == -1:
        return None
    return text[start : end + len("\n});")]


def compose_requires(path: pathlib.Path) -> bool:
    if not path.is_file():
        return False
    for line in path.read_text(encoding="utf-8").splitlines():
        stripped = line.strip()
        if not stripped.startswith("-"):
            continue
        if f"{VARIABLE}=" not in stripped:
            continue
        # `:?` makes an absent variable fatal; capturing the placeholder just for
        # signing would defeat the point.
        if "?" in stripped:
            return True
    return False


def main() -> int:
    problems: list[str] = []

    if not PROGRAM.is_file():
        print(f"FAIL: {PROGRAM} not found", file=sys.stderr)
        return 1

    block = route_block(PROGRAM.read_text(encoding="utf-8"))
    if block is None:
        print('FAIL: no app.MapPost("/send") route found', file=sys.stderr)
        return 1

    guard = "SharedToken.Matches(context, \"" + VARIABLE + "\")"
    if guard not in block:
        problems.append(f"the /send route does not check {VARIABLE}")
    else:
        guard_at = block.index(guard)
        send_at = block.find("SendEmailAsync")
        if send_at != -1 and guard_at > send_at:
            problems.append("the token check runs after the send instead of before it")

    if not compose_requires(COMPOSE):
        problems.append(f"{COMPOSE} does not require {VARIABLE} to be set")
    if not compose_requires(TEST_COMPOSE):
        problems.append(f"{TEST_COMPOSE} does not require {VARIABLE} to be set")

    if problems:
        print("FAIL: the direct-send endpoint is not credential-gated", file=sys.stderr)
        for problem in problems:
            print(f"  - {problem}", file=sys.stderr)
        return 1

    print("ok: /send requires a configured bearer token before it sends, in both stacks")
    return 0


if __name__ == "__main__":
    sys.exit(main())
