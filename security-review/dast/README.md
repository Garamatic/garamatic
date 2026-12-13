# DAST — agentic-service REST API

Dynamic testing of the running `agentic-service` REST API (the LLM agent
gateway), performed 2026-12-12 against the hardened code in the working tree
(after the AI-02/04/06/07/09 and VULN-02/06/18 fixes, uncommitted).

Two complementary methods:

| Method | What it does | Output |
|---|---|---|
| **OWASP ZAP 2.17.1** (Automation Framework) | Imports `/openapi.json`, passive scan unauthenticated, then **authenticated active scan** of all 18 documented URLs | `results/zap-report.html`, `results/zap-report.json` |
| **Targeted HTTP checks** (`http_checks.py`) | 15 checks, each with a stated secure expectation (access control, CORS, headers, input limits, error disclosure, header reflection) | `results/http-checks.txt` |

## Setup (reproducible)

```bash
# 1. Install ZAP outside the repo, verified against the official hash
mkdir -p ~/.cache/garamatic-dast/dl && cd ~/.cache/garamatic-dast/dl
curl -fsSLO https://github.com/zaproxy/zaproxy/releases/download/v2.17.1/ZAP_2.17.1_Linux.tar.gz
shasum -a 256 ZAP_2.17.1_Linux.tar.gz
# expect 422ef5424c291a6ed7154894e83df3f4e6fbad511465c0ceaf0fc47b0eb24a58
# (SHA-256 published in https://github.com/zaproxy/zap-admin/blob/master/ZapVersions.xml)
mkdir -p ../zap && tar -xzf ZAP_2.17.1_Linux.tar.gz -C ../zap --strip-components=1

# 2. Run (Java 17+ required; the Linux tarball is pure Java and runs on macOS)
just dast         # full run, ~11 min
just dast-quick   # targeted checks only, ~10 s
```

`run-dast.sh` starts a **throwaway target** for each run:

- bound to `127.0.0.1:3001`, with a random per-run API key (redacted from all
  saved output);
- ticket API, RabbitMQ and the LLM pointed at closed local ports — so no real
  data is touched, no external host is contacted, and no LLM credit is spent;
- started in an empty temp directory, so no developer `.env` is loaded;
- stopped on exit (verified: port free after each run).

### Authenticated scanning — and how it was verified

The first attempt used ZAP's *replacer* job to inject the `Authorization`
header. The scan "succeeded", but the target log showed **7 528 of ~7 600
requests answered 401**: the replacer never added the header, so the active
scan only exercised the authentication wall. That run was discarded.

The final setup uses ZAP's built-in `ZAP_AUTH_HEADER_VALUE` /
`ZAP_AUTH_HEADER_SITE` variables in a separate second pass, and `run-dast.sh`
now **fails the run** if fewer than 80 % of authenticated-pass requests get past
auth. Measured coverage (`results/zap-auth-coverage.txt`):

```
unauthenticated pass — target responses:   15 × 401, 3 × 200 (public routes)
authenticated pass   — target responses:   1567 × 422, 782 × 404, 616 × 400,
                                           289 × 500, 77 × 405, 65 × 503, 44 × 200, 19 × 307
authenticated share: 3459/3459 requests passed auth
```

The 422/400/404 responses show the active-scan payloads reaching input
validation and routing behind authentication.

## Results

### Targeted checks (`results/http-checks.txt`)

| ID | Check | Result | Observed |
|---|---|---|---|
| D-01 | All 15 protected operations reject a missing key | **PASS** | all 401 |
| D-02 | All protected operations reject a wrong key | **PASS** | all 401 |
| D-03 | Valid key passes authentication | **PASS** | 500 (backend intentionally unreachable) |
| D-04 | Routes reachable without a key | INFO | `/health`, `/metrics`, `/docs`, `/openapi.json` = 200 |
| D-05 | `/metrics` not public | INFO (was **FAIL**) | 2026-12-13: `/metrics` now requires a private (RFC1918/loopback) peer. This harness runs from a private host, so it cannot distinguish "closed to the public" from "open to a scrape peer" and reports INFO with the reason rather than a false FAIL |
| D-06 | API docs/schema not public | **PASS** (was **FAIL**) | `/docs`, `/openapi.json` and `/redoc` return 401 without the key; `API_DOCS_ENABLED=1` restores public access for local work |
| D-07 | Foreign origin not granted CORS | **PASS** | no `Access-Control-Allow-Origin` for `https://evil.example` |
| D-08 | Baseline security headers | **FAIL** | missing `X-Content-Type-Options`, `X-Frame-Options`, `Content-Security-Policy`, `Cache-Control` |
| D-09 | No `Server` banner | **FAIL** | `Server: uvicorn` |
| D-10 | Non-allowlisted model override rejected (AI-07) | **PASS** | 400 |
| D-11 | Oversized chat message rejected | **PASS** | 422 |
| D-12 | Stream errors leak no internals (AI-09) | **PASS** | `{"error": "Agent failed", ...}` |
| D-13 | REST errors leak no internals | **PASS** | `{"error": "Failed to process request", ...}` |
| D-14 | Client `X-Request-ID` validated before echo/log | **FAIL** | `<script>alert(1)</script>` echoed verbatim |
| D-15 | Approver identity source | INFO | `X-Approver-Id` header is trusted as-is |

8 pass, 5 fail, 2 info.

### Re-run against the live container (2026-12-13)

The checks above were first run against a throwaway process on a machine with
Java. They were re-run against the containerised stack on `127.0.0.1:3001`, and
the result drove four fixes:

| Check | Before | After | Fix |
|---|---|---|---|
| D-05 `/metrics` | FAIL | INFO (private-peer only) | `_is_private_address()` gate — RFC1918 + loopback, explicitly *not* `ipaddress.is_private`, which also covers TEST-NET |
| D-06 docs/schema | FAIL | PASS | docs routes now require the API key. **Not** `docs_url=None`: that hides the schema, which this harness imports, and a scan that cannot see the API is not a scan |
| D-08 headers | FAIL | PASS | fifth middleware sets `nosniff`, `X-Frame-Options: DENY`, CSP `default-src 'none'`, `Referrer-Policy`, `Cache-Control: no-store` |
| D-09 banner | FAIL (`Server: uvicorn`) | INFO (`Server=None`) | `uvicorn.run(..., server_header=False)` |
| D-14 request id | FAIL (echoed `<script>…`) | PASS | `_safe_request_id()` — accept `^[A-Za-z0-9._:-]{1,64}$`, else generate |

Two ordering bugs were found by the code that was meant to prove the fixes:

- The hardening middleware was registered **before** the auth middleware, so
  Starlette ran auth outermost and every `401` went out without the headers.
  Caught by `test_security_headers_also_on_error_responses`; the middleware moved
  after auth so it is outermost.
- `ipaddress.is_private` is true for `203.0.113.0/24` (TEST-NET), so the first
  version of the metrics gate let a documentation address through. Caught by a
  test that asserted it was public; the check now matches RFC1918 explicitly.

Verbatim output: `results/http-checks-live.txt` (10 pass, 0 fail, 4 info).

**Closed since that run (2026-12-13, second wave):**

- **DAST-06** — upstream errors are now classified instead of collapsed into
  500. Measured live: upstream `400` → **400**, upstream `404` → **404**,
  upstream `5xx` → **502**, upstream unreachable (container stopped) → **503**,
  an unexpected internal exception still → **500**. The first attempt mapped
  *every* non-404 upstream error to 502, which turned "your ticket id is
  malformed" into "the gateway broke" — caught by measuring instead of assuming.
- **DAST-04 extended to all three servers** — this was only ever filed against
  `uvicorn`. Measuring headers found `Server: Kestrel` on ticket-masala and
  `Server: nginx/1.27.5` on the portal. Now: agentic sends no Server header,
  ticket-masala sends none (`AddServerHeader = false`), portal sends
  `Server: nginx` (`server_tokens off`).
- **ticket-masala response headers measured** for the first time: CSP,
  `X-Content-Type-Options`, `X-Frame-Options`, `X-XSS-Protection`,
  `Referrer-Policy`, `Permissions-Policy` all present. Residue recorded rather
  than hidden: that CSP allows `'unsafe-inline'`/`'unsafe-eval'`, which is
  threat T-38 in the register.

Verbatim transcript: `results/response-headers-live.txt`.

**Still open:** DAST-01 — any *private* peer can read `/metrics`; closing it
needs a network policy, not application code.

### OWASP ZAP alerts

| Pass | Alert (plugin) | Risk | N | Triage |
|---|---|---|---|---|
| auth + unauth | X-Content-Type-Options Header Missing (10021) | Low | 4 | **True positive** — same as D-08 |
| auth | Application Error Disclosure (90022) | Low | 3 | **False positive for disclosure**: evidence is only the `500` status line; bodies are the generic `Failed to process request`, and the target log contains no tracebacks. Underlying minor issue: an unreachable upstream is reported as **500** instead of 502/503 (DAST-06) |

No High or Medium alerts. Notably absent: no injection (SQL, OS command, SSTI),
no reflected XSS in response bodies, no path traversal, no CORS misconfiguration
alert — consistent with D-07 and with the Pydantic validation behind every route.

### DAST findings (new, runtime-only)

| ID | Finding | Evidence | Severity (L × I) | Fix |
|---|---|---|---|---|
| DAST-01 | `/metrics` exposes Prometheus metrics without auth | D-05 | Low (likely × minor) | Serve metrics on a separate internal port or require the scrape network |
| DAST-02 | `/docs` and `/openapi.json` public | D-06 | Low (likely × minor) | Disable docs in production (`FastAPI(docs_url=None, openapi_url=None)`) or put behind auth |
| DAST-03 | Missing security response headers | D-08, ZAP 10021 | Low (likely × minor) | Middleware adding `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, `Content-Security-Policy: default-src 'none'`, `Cache-Control: no-store` |
| DAST-04 | Server banners (`uvicorn`, later `Kestrel`, `nginx/1.27.5`) | D-09 + header measurement | Low (likely × negligible) | `server_header=False`; Kestrel `AddServerHeader = false`; nginx `server_tokens off` — **fixed on all three, 2026-12-13** |
| DAST-05 | Unvalidated `X-Request-ID` echoed and logged | D-14 | Medium (possible × moderate): log forging / injection into log viewers | Accept only `^[A-Za-z0-9-]{1,64}$`, otherwise generate a fresh ID |
| DAST-06 | Upstream failures surface as 500 | ZAP 90022 triage | Low (likely × minor) | Classified in `UpstreamError` → 400/404/409/422 mirror, 401/403/5xx → 502, unreachable → 503, internal bug stays 500. **Fixed and measured live, 2026-12-13** |

Confirmed **at runtime** (previously only static/in-process evidence): the
VULN-02 auth bypass on `/agent/*` is closed (D-01/D-02 include all `/agent/*`
operations), wildcard CORS is gone from this service (D-07), and the AI-07/AI-09
controls hold (D-10, D-12). VULN-06 (fail-closed when `API_KEY` is unset) is
**not** exercised by this DAST run — the target always starts with a key — and
rests on `agentic-service/tests/test_auth_security.py`.

## Limitations (state these in the report)

| Not covered | Why | Mitigation / justification |
|---|---|---|
| `ticket-masala` (ASP.NET Core) | No .NET SDK and no Docker daemon on the analysis host | Covered by SAST and the findings register; DAST it with the same ZAP plans once `make up` works |
| MCP server (`garamatic-mcp`, streamable-HTTP) | ZAP has no MCP protocol support; OpenAPI import does not apply | Auth middleware covered by `tests/test_auth_security.py` (fail-closed, constant-time, read-only tool profile) |
| LLM behaviour (prompt injection end-to-end) | LLM deliberately unreachable to avoid spend and real-data access | Mechanisms proven offline: `security-review/proofs/`, `agentic-service/tests/test_approval_security.py` |
| Business-logic depth | Backends unreachable, so authenticated requests stop at validation or the upstream call | Scan still exercised input validation, routing and error handling on every route |
| Active scan completeness | Time-boxed at 10 min (`maxScanDurationInMins`); the scan used the full budget | Raise the cap for a release scan |
| TLS / HSTS | Target served over plain HTTP on localhost | TLS terminates at the reverse proxy (Caddy) in deployment; test HSTS there |
