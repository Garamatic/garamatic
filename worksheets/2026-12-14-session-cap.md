# Worksheet: an absolute session cap

## Session
date: 2026-12-14
branch: main
services: ticket-masala (cookie events, security policy, tests)

## Done

- **VULN-60 (Medium, new, closed)** — `ConfigureApplicationCookie` set
  `ExpireTimeSpan = 8h` with `SlidingExpiration = true`. That is an idle
  timeout: every request renewed the cookie, so a session in continuous use
  never ended and a stolen cookie stayed valid indefinitely. The record
  described it as an "8 h lifetime", which is why six waves read past it.
- **`Security/AbsoluteSessionPolicy.cs`** — pure decision
  (`HasExpired(startedAt, now, lifetime)`) plus configuration read. Absent,
  unparsable and future-dated stamps all count as expired.
- **Wiring** — `options.Events.OnSigningIn` stamps the start instant into
  `Properties.Items` (survives sliding renewal *and* the security-stamp refresh;
  a claim would be regenerated and reset the clock), and
  `options.Events.OnValidatePrincipal` refuses anything past the cap and calls
  `SignOutAsync`.
- **Configuration** — `Session:AbsoluteLifetimeMinutes` (default 720 = 12 h),
  surfaced in `appsettings.json`. A malformed value falls back to the default
  rather than throwing at startup or lifting the cap.
- **Tests** — `AbsoluteSessionTests` (14) for the decision boundaries;
  `AbsoluteSessionWiringTests` (4) reads the options the application actually
  registered for `IdentityConstants.ApplicationScheme` and drives the real events.
- **Scorecard** — row `VULN-60` slices the `ConfigureApplicationCookie` and
  `OnValidatePrincipal` blocks and pins both refusal branch bodies.

Files changed: `Extensions/WebApplicationBuilderExtensions.cs`,
`Security/AbsoluteSessionPolicy.cs`, `appsettings.json`,
`Tests/Security/AbsoluteSession{,Wiring}Tests.cs`, `security-review/**`.

## Decisions

- **Ticket items, not a claim.** `SecurityStampValidator` regenerates the
  principal every 30 minutes; a claim-based start instant would have been
  refreshed with it.
- **Fail closed on a missing stamp.** Sessions minted before this change are
  refused once and staff sign in again. The alternative — granting them an
  unbounded life — is the defect.
- **Malformed config falls back, does not throw.** A typo must not stop the app
  from starting, and must not lift the cap.
- **T-31 stays Partial.** `SameSite=Strict` breaks the magic link's first
  navigation and the `Secure` attribute behind the tunnel needs the proxy named.

## Next

- T-31 residuals: `ForwardedHeaders:KnownProxies`; a `Strict` cookie strategy
  that survives the mailed link.
- VULN-01: revoke the OpenAI key, then `just sec-rewrite-plan`.
- T-40 residual: deploy a signature scanner.
