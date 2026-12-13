"""Regression tests for VULN-02, VULN-06 and VULN-18 (agentic-service auth).

History: until 2026-12-10 these were *evidence* tests asserting the vulnerable
behaviour (they passed while the bug was open). The fix landed in
`agentic-service/src/agentic_service/api.py` and `server.py`; the assertions are
now flipped so they pass only while the fix holds. The original vulnerable
assertions are kept in `RESULTS.md` §2 as the baseline record.

Run from the repository root:

    uv run --project agentic-service --extra dev pytest security-review/proofs -v

No network calls and no LLM spend.
"""

from __future__ import annotations

import inspect

import pytest
from httpx import ASGITransport, AsyncClient

API_KEY = "proof-key-123"


@pytest.fixture(autouse=True)
def _clean_settings_cache():
    """Settings are cached in `get_settings`; reset around every test."""
    from agentic_service.config import get_settings

    get_settings.cache_clear()
    yield
    get_settings.cache_clear()


@pytest.fixture
def keyed_app(monkeypatch):
    """The app with a real API key configured — the intended secure posture."""
    monkeypatch.setenv("API_KEY", API_KEY)
    from agentic_service.config import get_settings

    get_settings.cache_clear()
    assert get_settings().api_key.get_secret_value() == API_KEY, (
        "API_KEY did not reach Settings — a stray .env may be shadowing the env var"
    )
    from agentic_service.api import app

    return app


async def _request(app, method: str, path: str, headers: dict | None = None, json=None):
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as c:
        return await c.request(method, path, headers=headers or {}, json=json)


# ── VULN-02: /agent/* must require the key like every other route ────────────


@pytest.mark.asyncio
async def test_control_protected_route_requires_key(keyed_app):
    assert (await _request(keyed_app, "GET", "/tickets")).status_code == 401


@pytest.mark.asyncio
async def test_control_protected_route_accepts_correct_key(keyed_app):
    r = await _request(keyed_app, "GET", "/tickets", {"Authorization": f"Bearer {API_KEY}"})
    assert r.status_code != 401


@pytest.mark.asyncio
@pytest.mark.parametrize(
    ("method", "path", "body"),
    [
        ("GET", "/agent/threads", None),
        ("POST", "/agent/chat", {}),
        ("POST", "/agent/chat/stream", {}),
        ("DELETE", "/agent/threads/does-not-exist", None),
    ],
)
async def test_vuln_02_agent_routes_reject_missing_key(keyed_app, method, path, body):
    """Was: these reached business logic with no credential (VULN-02)."""
    r = await _request(keyed_app, method, path, json=body)
    assert r.status_code == 401, f"{method} {path} returned {r.status_code}"


# ── VULN-06: auth must fail closed when API_KEY is unset ─────────────────────


@pytest.mark.asyncio
async def test_vuln_06_api_fails_closed_without_key(monkeypatch):
    """Was: empty API_KEY disabled authentication entirely.

    Now the API answers 503 with an explicit message; a plain 503 is not enough
    evidence on its own (an unreachable backend also gives 503), so the body is
    checked too.
    """
    monkeypatch.setenv("API_KEY", "")
    from agentic_service.config import get_settings

    get_settings.cache_clear()
    from agentic_service.api import app

    r = await _request(app, "GET", "/tickets")
    assert r.status_code == 503
    assert "authentication is not configured" in r.text.lower()


def test_vuln_06_and_18_mcp_middleware_fails_closed_constant_time():
    """MCP middleware: no pass-through when unset (VULN-06), hmac compare (VULN-18)."""
    from agentic_service import server

    src = inspect.getsource(server.ApiKeyMiddleware.dispatch)
    unset_branch = src.split("if not expected:", 1)[1].split("auth_header", 1)[0]
    assert "call_next" not in unset_branch, "unset key still passes requests through"
    assert "status_code=503" in unset_branch
    assert "hmac.compare_digest" in src, "token comparison is not constant-time"
