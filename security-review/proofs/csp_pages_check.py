#!/usr/bin/env python3
"""Check the CSP migration against a live stack (T-38 / VULN-57).

Dropping 'unsafe-inline' moves every inline handler into a dispatcher, which
introduces two failure modes that a header check cannot see:

  * a page declares `data-csp-click="foo"` but nobody registers `foo`, so the
    button silently does nothing (the dispatcher logs an error, the user sees
    nothing happen);
  * an inline `<script>` block fails to parse, so all of that page's handlers are
    missing at once.

This walks the authenticated pages, verifies that every declared action has a
handler (`window.cspHandlers.<name>` or one of the shared verbs), that every
inline script carries the same nonce as the response header, and that each block
parses. It reads the live server, so it needs the demo stack up and seeded.

Usage: python3 security-review/proofs/csp_pages_check.py
Exit: 0 all checks pass, 1 a page declares an action nobody handles, 2 no stack,
      3 the login budget is spent.
"""

from __future__ import annotations

import html as html_module
import http.cookiejar
import json
import os
import re
import subprocess
import sys
import tempfile
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BASE = os.environ.get("MASALA_BASE_URL", "http://localhost:8085")

SHARED_ACTIONS = {"reload", "back", "navigate", "launchTenant"}

PAGES = [
    "/Dispatch/Backlog",
    "/TicketSearch",
    "/Projects",
    "/Home/AgentChat",
    "/Home/Demo",
]

failures: list[str] = []


def ok(message: str) -> None:
    print(f"  ok   {message}")


def fail(message: str) -> None:
    print(f"  FAIL {message}")
    failures.append(message)


def env_value(name: str) -> str:
    for line in (ROOT / ".env").read_text().splitlines():
        if line.startswith(f"{name}="):
            return line.split("=", 1)[1]
    return ""


JAR = Path(tempfile.gettempdir()) / "garamatic-csp-check.cookies"


def login() -> urllib.request.OpenerDirector:
    # The login limiter allows five attempts per fifteen minutes per address, so
    # a checker that logs in on every run locks itself out. Reuse the session and
    # only fall back to a real login when it has expired.
    jar = http.cookiejar.LWPCookieJar(str(JAR))
    if JAR.exists():
        try:
            jar.load(ignore_discard=True)
        except Exception:
            pass
    opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(jar))

    # Reuse first: posting the form on every run spends a login attempt each time,
    # which is what locked this checker out of its own budget. A live session
    # renders a protected page; only a redirect to the login page means the form.
    if JAR.exists():
        probe = opener.open(f"{BASE}{PAGES[0]}")
        body = probe.read().decode()
        if probe.status == 200 and "name=\"Input.Password\"" not in body \
                and not probe.url.rstrip("/").endswith("/Identity/Account/Login"):
            return opener

    page = opener.open(f"{BASE}/Identity/Account/Login").read().decode()
    token = re.search(r'name="__RequestVerificationToken"[^>]*value="([^"]+)"', page)
    if not token:
        print("  FAIL could not read the antiforgery token (is the stack up?)")
        sys.exit(2)
    body = urllib.parse.urlencode(
        {
            "Input.Email": "gustave@desgoffe.gov",
            "Input.Password": env_value("MASALA_SEEDED_ADMIN_PASSWORD"),
            "__RequestVerificationToken": token.group(1),
        }
    ).encode()
    try:
        response = opener.open(f"{BASE}/Identity/Account/Login", body)
    except urllib.error.HTTPError as exc:
        print(f"  FAIL login refused with {exc.code}: the login budget is spent "
              f"(five attempts per fifteen minutes per address); wait and retry")
        sys.exit(3)
    if response.status != 200 or "Invalid login" in response.read().decode(errors="ignore"):
        print("  FAIL the staff login did not succeed")
        sys.exit(2)
    jar.save(ignore_discard=True)
    return opener


def inline_scripts(html: str) -> list[tuple[str, str]]:
    """(nonce attribute, body) for every <script> without a src."""
    # HTML comments are text to a browser but confusing to a regex: the layout
    # carries a comment explaining the SRI attributes that contains a literal
    # `<script>`, which paired with the next real `</script>` and was reported as
    # an unnonced block. Strip comments before matching.
    html = re.sub(r"<!--.*?-->", "", html, flags=re.S)
    out = []
    for match in re.finditer(r"<script(?P<attrs>[^>]*)>(?P<body>.*?)</script>", html, re.S):
        attrs = match.group("attrs")
        if "src=" in attrs:
            continue
        nonce = re.search(r'nonce="([^"]+)"', attrs)
        # Compare what the browser sees: an attribute value is entity-decoded
        # before the nonce is checked, so `&#x2B;` and `+` are the same nonce.
        # (The generator emits base64url now so this never fires, but a checker
        # that measures raw bytes would have reported a mismatch that is not one.)
        value = html_module.unescape(nonce.group(1)) if nonce else ""
        out.append((value, match.group("body")))
    return out


def main() -> int:
    opener = login()
    ok("staff login accepted")

    for page in PAGES:
        response = opener.open(f"{BASE}{page}")
        html = response.read().decode()
        # A dead session redirects to the login page, which answers 200. Measuring
        # that page would report "no nonce mismatch" for a page never rendered —
        # or, as happened once, an inexplicable mismatch. Refuse to measure it.
        if "name=\"Input.Password\"" in html or response.url.rstrip("/").endswith("/Identity/Account/Login"):
            fail(f"{page}: the session expired and the login page was returned")
            continue
        header = response.headers.get("Content-Security-Policy", "")
        match = re.search(r"'nonce-([^']+)'", header)
        if not match:
            fail(f"{page}: no nonce in script-src")
            continue
        page_nonce = match.group(1)

        scripts = inline_scripts(html)
        unnonced = [body for nonce, body in scripts if nonce != page_nonce]
        if unnonced:
            fail(f"{page}: {len(unnonced)} inline script block(s) without the response nonce")
        bodies = "\n".join(body for _nonce, body in scripts)

        # Every declared action must resolve.
        declared = set(re.findall(r'data-csp-(?:click|change)="([^"]+)"', html))
        registered = set(re.findall(r"window\.cspHandlers\.(\w+)\s*=", bodies))
        unhandled = sorted(declared - registered - SHARED_ACTIONS)
        if unhandled:
            fail(f"{page}: no handler for {', '.join(unhandled)}")

        # Each block must parse.
        for index, (_nonce, body) in enumerate(scripts):
            with tempfile.NamedTemporaryFile("w", suffix=".js", delete=False) as handle:
                handle.write(body)
                path = handle.name
            result = subprocess.run(["node", "--check", path], capture_output=True, text=True)
            os.unlink(path)
            if result.returncode != 0:
                first = (result.stderr.strip().splitlines() or ["?"])[-1]
                fail(f"{page}: inline script #{index + 1} does not parse — {first}")

        if not unhandled and not unnonced:
            ok(f"{page}: {len(scripts)} nonced block(s), {len(declared)} action(s) all resolvable")

    print()
    if failures:
        print(f"{len(failures)} failure(s)")
        return 1
    print("all pages consistent")
    return 0


if __name__ == "__main__":
    sys.exit(main())
