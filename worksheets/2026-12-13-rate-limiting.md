# Worksheet: rate limiting, and the control that was inert

## Session
date: 2026-12-13
branch: main
services: ticket-masala (pipeline, rate limiting, tests)

## Done

AI-07 was the cheap item I had left open: rate-limit the two AI generation
endpoints. Writing the test for it showed that **no** rate limit had ever
applied, which is the larger part of this wave.

- **VULN-44 (Medium, new, closed)** — `app.UseRateLimiter()` was registered in
  `ConfigurePipeline` *before* `app.UseRouting()`. `RateLimitingMiddleware` reads
  its policy from the selected endpoint, so with no endpoint there was no policy:
  `login`, `ExternalSubmission`, `api` and `general` were all decorative. Moved to
  after `UseAuthorization()` in `Program.cs`.
- **AI-07 (Low, closed)** — a `ai` fixed-window policy (10 per 10 min) on
  `TicketController.GenerateAiSummary` and `ProjectsController.GenerateAiRoadmap`.
- **`login` partitioned per client address.** As a named limiter it shared one
  bucket between every caller, so five failed logins anywhere would have locked
  the login page for everyone. It is now `AddPolicy` + `RateLimitPartition`.
- **Budgets configurable** (`RateLimit:*`), plus
  `appsettings.Testing.json` raising the login/api/general/external-submission
  budgets. The AI budget is deliberately left at its shipped value because the
  enforcement test asserts that number.
- **`Tests/Security/AiRateLimitTests.cs`** — twelve posts through the real
  pipeline; the first ten are not 429, the last two are.

Files changed: `Extensions/WebApplicationBuilderExtensions.cs`,
`Extensions/WebApplicationExtensions.cs`, `Program.cs`,
`Controllers/{Ticket,Projects}Controller.cs`, `appsettings.Testing.json`,
`Tests/Security/AiRateLimitTests.cs`, `security-review/**`, `bin/risk-matrix.py`.

## Decisions

- **Move the limiter rather than disable it under test.** The alternative — skip
  rate limiting when the environment is `Testing` — would have left the suite
  asserting nothing about a control the product ships.
- **Do not add `UseForwardedHeaders`.** Partitioning by connection address is
  wrong behind the tunnel, but trusting `X-Forwarded-For` without an explicit
  `KnownProxies` list lets a caller choose their own partition and bypass the
  limiter. Recorded as the residual instead of shipped half-done.
- **`appsettings.Testing.json` is a compromise** and is called that in the report:
  test-shaped configuration sitting beside production configuration.

## Addendum — the write endpoints (VULN-45)

Making the middleware work showed the routes that most needed a budget had none:
`POST /api/portal/submit` (no account required, only the nginx-injected portal
secret), attachment upload, and staff ticket creation. They now share a `write`
policy — 30 per five minutes, partitioned by user with an address fallback.

Live: 30 posts to `/Ticket/Create` → `29 × 400, 1 × 429`. The 400s are antiforgery
rejections, so the action never runs and this measures the limiter alone.

T-41 stays Partial: comments, search, import and the remaining POSTs are still
un-throttled, and the fallback partition is the proxy address behind the tunnel.

## Next

- VULN-44 residual: name the tunnel's proxy in `ForwardedHeaders:KnownProxies`
  (the key exists, defaults to empty). Until then every caller behind the tunnel
  shares the proxy's partition — measured that a forged `X-Forwarded-For` does not
  escape it.
- T-41 remains Partial: comments, search, import and the remaining POSTs are
  still un-throttled.
- AI-03 (Critical) and AI-04 (Medium) still need a delegation model.
- VULN-01 still needs the owner: revoke the key, then the rehearsed rewrite.
