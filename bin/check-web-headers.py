#!/usr/bin/env python3
"""Structural checks for the static-site services (masala-web, garamatic-web).

These two are nginx images serving built HTML, so the reviewable surface is
the server config and the pages themselves -- there is no request handler to
read. Each check asserts a property, not a spelling:

  --id VULN-69  masala-web: every add_header in the server block is repeated
                in the asset location (nginx *replaces* inherited headers when
                a location sets its own), and the version banner is off.
  --id VULN-70  masala-web: no inline <script>, no on* handler, no in-browser
                Tailwind compiler, every cdnjs resource integrity-pinned.
  --id VULN-71  garamatic-web: the security header set is present and the
                version banner is off.

Exit 0 when the property holds, 1 with a reason otherwise. A missing file is a
failure, never a pass: "could not check" is not health.
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
MASALA = REPO / "masala-web"
GARAMATIC = REPO / "garamatic-web"

REQUIRED_HEADERS = {
    "X-Frame-Options",
    "X-Content-Type-Options",
    "Referrer-Policy",
    "Content-Security-Policy",
    "Permissions-Policy",
    "Strict-Transport-Security",
}

PAGES = ["index.html", "404.html", "config-viewer.html"]


def fail(msg: str) -> None:
    print(f"FAIL {msg}")
    raise SystemExit(1)


def read(path: Path) -> str:
    if not path.exists():
        fail(f"{path.relative_to(REPO)} is missing")
    return path.read_text()


def header_names(block: str) -> set[str]:
    # add_header Name "value" [always];
    return set(re.findall(r"^\s*add_header\s+([A-Za-z0-9-]+)\s", block, re.M))


def strip_comments(conf: str) -> str:
    """Drop `#` comments. They may contain braces and the word "location",
    which is exactly how a first version of this checker came to inspect an
    empty server scope and report the property as satisfied."""
    return "\n".join(re.sub(r"#[^\n]*", "", line) for line in conf.splitlines())


def find_location_blocks(conf: str) -> list[tuple[str, str]]:
    """Return (header_line, body) for each location block."""
    conf = strip_comments(conf)
    blocks: list[tuple[str, str]] = []
    depth = 0
    i = 0
    while i < len(conf):
        ch = conf[i]
        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
        elif (
            depth == 1
            and conf.startswith("location", i)
            and (i == 0 or not (conf[i - 1].isalnum() or conf[i - 1] == "_"))
        ):
            line_start = conf.rfind("\n", 0, i) + 1
            open_brace = conf.index("{", i)
            d = 0
            j = open_brace
            while j < len(conf):
                if conf[j] == "{":
                    d += 1
                elif conf[j] == "}":
                    d -= 1
                    if d == 0:
                        break
                j += 1
            blocks.append((conf[line_start:open_brace].strip(), conf[open_brace + 1 : j]))
            i = j + 1
            continue
        i += 1
    return blocks


def server_scope(conf: str) -> str:
    """Config text outside every location block.

    `add_header` is server-level wherever it appears inside the block — a
    config that declares its headers after the locations is normal (the portal
    does), so "text before the first location" would read an empty scope.
    """
    cleaned = strip_comments(conf)
    out = []
    depth = 0
    i = 0
    while i < len(cleaned):
        ch = cleaned[i]
        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
        elif (
            depth == 1
            and cleaned.startswith("location", i)
            and (i == 0 or not (cleaned[i - 1].isalnum() or cleaned[i - 1] == "_"))
        ):
            open_brace = cleaned.index("{", i)
            d = 0
            j = open_brace
            while j < len(cleaned):
                if cleaned[j] == "{":
                    d += 1
                elif cleaned[j] == "}":
                    d -= 1
                    if d == 0:
                        break
                j += 1
            i = j + 1
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def check_header_coverage(conf: str, label: str) -> None:
    cleaned = strip_comments(conf)
    blocks = find_location_blocks(conf)
    scope = server_scope(conf)

    missing = REQUIRED_HEADERS - header_names(scope)
    if missing:
        fail(f"{label} server block is missing {sorted(missing)}")
    if not re.search(r"^\s*server_tokens\s+off\s*;", cleaned, re.M):
        fail(f"{label} publishes the nginx version (no 'server_tokens off')")

    declared = len(re.findall(r"^\s*location\b", cleaned, re.M))
    if len(blocks) != declared:
        fail(
            f"{label}: parsed {len(blocks)} of {declared} location blocks — "
            "a checker that inspects a subset reports CLOSED for code it never read"
        )

    server_level = header_names(scope)
    for header, body in blocks:
        own = header_names(body)
        if not own:
            continue  # inherits cleanly
        lost = server_level - own
        if lost:
            fail(
                f"{label} {header} sets add_header but omits {sorted(lost)}: "
                "nginx replaces inherited headers, so these responses carry none"
            )


def check_vuln_69() -> None:
    check_header_coverage(read(MASALA / "nginx" / "nginx.conf"), "masala-web")
    print("ok masala-web: asset location repeats the server header set; server_tokens off")


def check_vuln_70() -> None:
    sources = [MASALA / p for p in PAGES]
    sources += sorted((MASALA / "src" / "partials").glob("*.hbs"))
    for path in sources:
        html = read(path)
        rel = path.relative_to(REPO)
        handlers = re.findall(r"\s(on[a-z]+)\s*=\s*[\"']", html, re.I)
        if handlers:
            fail(f"{rel} ships inline event handler(s) {sorted(set(handlers))}")
        inline = re.findall(r"<script(?![^>]*\bsrc=)[^>]*>", html, re.I)
        if inline:
            fail(f"{rel} ships an inline <script> ({inline[0]})")
        for tag in re.findall(r"<script\b[^>]*>", html, re.I):
            if re.search(r'src="https?://cdn\.tailwindcss\.com', tag):
                fail(f"{rel} loads the in-browser Tailwind compiler")
        for tag in re.findall(r"<(?:script|link)\b[^>]*cdnjs\.cloudflare\.com[^>]*>", html, re.I | re.S):
            if not re.search(r'integrity="sha384-[A-Za-z0-9+/=]+"', tag):
                fail(f"{rel} loads a cdnjs resource without SRI: {tag[:70]}")
            if 'crossorigin="anonymous"' not in tag:
                fail(f"{rel} loads a cdnjs resource without crossorigin: {tag[:70]}")
    print("ok masala-web: no inline script/handler, no in-browser Tailwind, cdnjs resources SRI-pinned")


def check_vuln_71() -> None:
    check_header_coverage(read(GARAMATIC / "nginx.conf"), "garamatic-web")
    print("ok garamatic-web: header set present, no add_header shadowing, server_tokens off")


CHECKS = {"VULN-69": check_vuln_69, "VULN-70": check_vuln_70, "VULN-71": check_vuln_71}


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--id", choices=sorted(CHECKS), required=True)
    args = ap.parse_args()
    try:
        CHECKS[args.id]()
    except SystemExit:
        raise
    return 0


if __name__ == "__main__":
    sys.exit(main())
