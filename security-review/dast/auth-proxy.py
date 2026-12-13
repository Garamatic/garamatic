#!/usr/bin/env python3
"""Reverse proxy that adds an already-authenticated session cookie to every request.

Why this exists: ZAP's form-based authentication and its `replacer` job both failed to
authenticate against ticket-masala (see ../dast/active-scan.md). The replacer only
*replaces* a header that is present, and the spider never sends `Cookie`; the form job
needs the antiforgery field name to be substituted from the login page. Neither is a
statement about the application.

This proxy sidesteps both: it terminates the session question itself, so ZAP sees a
site that always looks signed-in and its active rules can reach the staff surface.
Nothing about ZAP's auth machinery is trusted, and nothing about the cookie is sent
back to the client.

Safety properties, because this handles a live credential:

* the cookie is read from a file at startup and never logged, echoed or returned;
* it is added only to requests forwarded upstream, never to responses;
* the container publishes no port — it is reachable only on the compose network;
* run it for the duration of a scan, then remove it.

Usage (inside a container on the same network as the target):
    TARGET=http://ticket-masala:8080 COOKIE_FILE=/run/secrets/session PORT=8080 \
        python3 auth-proxy.py
"""

from __future__ import annotations

import http.client
import os
import sys
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

TARGET = os.environ.get("TARGET", "http://ticket-masala:8080")
COOKIE_FILE = os.environ.get("COOKIE_FILE", "/run/secrets/session")
PORT = int(os.environ.get("PORT", "8080"))

COOKIE_NAME = os.environ.get("COOKIE_NAME", ".AspNetCore.Identity.Application")

HOP_BY_HOP = {
    "connection",
    "keep-alive",
    "proxy-authenticate",
    "proxy-authorization",
    "te",
    "trailers",
    "transfer-encoding",
    "upgrade",
}


def load_cookie() -> str:
    """Read `name=value` from the cookie file, or fall back to $-COOKIE_VALUE."""
    try:
        with open(COOKIE_FILE, "r", encoding="utf-8") as fh:
            raw = fh.read().strip()
    except FileNotFoundError:
        raw = ""
    if raw and "=" in raw:
        return raw
    value = os.environ.get("COOKIE_VALUE", "").strip()
    if not value:
        print(f"fatal: no cookie in {COOKIE_FILE} and COOKIE_VALUE unset", file=sys.stderr)
        raise SystemExit(2)
    return f"{COOKIE_NAME}={value}"


COOKIE = load_cookie()
PARSED = urllib.parse.urlsplit(TARGET)
UPSTREAM_HOST = PARSED.hostname or "ticket-masala"
UPSTREAM_PORT = PARSED.port or 80
UPSTREAM_SCHEME = PARSED.scheme or "http"


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version = "auth-proxy"
    sys_version = ""

    # Silence per-request logging: the default format includes the path, and during an
    # active scan that is thousands of lines of noise, none of it evidence.
    def log_message(self, fmt: str, *args) -> None:  # noqa: A003
        return

    def _forward(self) -> None:
        length = int(self.headers.get("Content-Length") or 0)
        body = self.rfile.read(length) if length else None

        headers = {}
        for key, value in self.headers.items():
            if key.lower() in HOP_BY_HOP or key.lower() == "host":
                continue
            headers[key] = value

        # Add the session; keep any cookie the caller already sent.
        existing = headers.get("Cookie", "")
        headers["Cookie"] = f"{COOKIE}; {existing}" if existing else COOKIE
        headers["Host"] = f"{UPSTREAM_HOST}:{UPSTREAM_PORT}"
        headers["X-Forwarded-For"] = self.client_address[0]

        conn_class = (
            http.client.HTTPSConnection if UPSTREAM_SCHEME == "https" else http.client.HTTPConnection
        )
        conn = conn_class(UPSTREAM_HOST, UPSTREAM_PORT, timeout=60)
        try:
            conn.request(self.command, self.path, body=body, headers=headers)
            resp = conn.getresponse()
            payload = resp.read()
        except Exception as exc:  # upstream unreachable — report it, do not crash
            msg = f"upstream error: {type(exc).__name__}".encode()
            self.send_response(502)
            self.send_header("Content-Type", "text/plain")
            self.send_header("Content-Length", str(len(msg)))
            self.end_headers()
            if self.command != "HEAD":
                self.wfile.write(msg)
            return
        finally:
            conn.close()

        self.send_response(resp.status)
        for key, value in resp.getheaders():
            if key.lower() in HOP_BY_HOP or key.lower() == "content-length":
                continue
            self.send_header(key, value)
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(payload)

    do_GET = _forward
    do_POST = _forward
    do_PUT = _forward
    do_PATCH = _forward
    do_DELETE = _forward
    do_HEAD = _forward
    do_OPTIONS = _forward


def main() -> None:
    print(f"auth-proxy listening on :{PORT} -> {TARGET} (cookie: {COOKIE_NAME}, {len(COOKIE)} bytes)")
    ThreadingHTTPServer(("0.0.0.0", PORT), Handler).serve_forever()


if __name__ == "__main__":
    main()
