#!/usr/bin/env python3
"""Fail when a mailing-service email template interpolates an unescaped value.

Every transactional template builds its HTML by interpolation. The values come from
broker events: a ticket title written by a citizen, customer and staff names written
by whoever registered. Before this check existed, those values were concatenated into
the body verbatim and sent from the service's own verified sender, so a description of
`<img src=x onerror=...>` arrived as markup in a trusted notification.

The property is not "the file mentions HtmlEncoder" — that would pass with one of seven
templates encoded. Each string parameter of each builder must be encoded in its own
method body before the template is returned.
"""

from __future__ import annotations

import pathlib
import re
import sys

TEMPLATE = pathlib.Path(
    "mailing-service/src/MailingService/Services/EmailTemplateService.cs"
)
ENCODE = "HtmlEncoder.Default.Encode("


def method_blocks(text: str) -> list[tuple[str, str, str]]:
    """Yield (name, parameter list, body) for each `public string Build...` method."""
    blocks: list[tuple[str, str, str]] = []
    pattern = re.compile(r"public string (\w+)\s*\(", re.MULTILINE)
    for match in pattern.finditer(text):
        name = match.group(1)
        param_start = match.end()
        param_end = text.find(")", param_start)
        params = text[param_start:param_end]
        body_start = text.find("{", param_end)
        depth = 0
        i = body_start
        while i < len(text):
            if text[i] == "{":
                depth += 1
            elif text[i] == "}":
                depth -= 1
                if depth == 0:
                    break
            i += 1
        blocks.append((name, params, text[body_start : i + 1]))
    return blocks


def string_parameters(params: str) -> list[str]:
    names = []
    for part in params.split(","):
        part = part.strip()
        if not part:
            continue
        # "string customerName" or "string? resolutionNotes"
        pieces = part.split()
        if len(pieces) < 2:
            continue
        if pieces[0] not in {"string", "string?"}:
            continue
        names.append(pieces[1])
    return names


def main() -> int:
    if not TEMPLATE.is_file():
        print(f"FAIL: {TEMPLATE} not found", file=sys.stderr)
        return 1

    text = TEMPLATE.read_text(encoding="utf-8")
    problems: list[str] = []
    checked = 0

    for name, params, body in method_blocks(text):
        values = string_parameters(params)
        if not values:
            problems.append(f"{name}: no string parameters found (parse failure?)")
            continue

        body_before_return = body.split("return", 1)[0] if "return" in body else body
        for value in values:
            checked += 1
            binding = re.search(
                rf"^\s*{re.escape(value)}\s*=\s*{re.escape(ENCODE)}", body_before_return,
                re.MULTILINE,
            )
            if binding is None:
                problems.append(f"{name}: parameter '{value}' reaches the template unescaped")

    if not checked:
        problems.append("no templates were inspected")

    if problems:
        print("FAIL: email templates interpolate unescaped values", file=sys.stderr)
        for problem in problems:
            print(f"  - {problem}", file=sys.stderr)
        return 1

    print(f"ok: {checked} template parameters are HTML-encoded before interpolation")
    return 0


if __name__ == "__main__":
    sys.exit(main())
