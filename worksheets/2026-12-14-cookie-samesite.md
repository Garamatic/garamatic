# Worksheet: a cookie set Lax for another cookie's reason

## Session
date: 2026-12-14
branch: main
services: ticket-masala (cookie configuration, portal session comment, tests)

## Done

- **VULN-61 (Low, new, closed, T-31)** — the staff cookie was
  `SameSite=Lax`, justified in the record by the mailed magic link. That link
  issues `portal_session`, not the Identity application cookie, and no external
  identity provider is registered, so no cross-site sign-in path exists. The
  staff cookie is now `Strict`.
- **`SameSiteWiringTests`** — reads the options registered for
  `IdentityConstants.ApplicationScheme` and asserts `Strict` + `HttpOnly`.
- **Portal cookie** — behaviour unchanged (`Lax`), but the code now states the
  reason: the citizen's first request really does come from a mail client, and
  the redirect that follows inherits that initiator's site.
- **Scorecard row `VULN-61`** — asserts the exact value on both cookies and
  refuses to pass if an external provider is registered under a `Strict` cookie.

Files changed: `Extensions/WebApplicationBuilderExtensions.cs`,
`Controllers/PortalsApiController.cs`, `Tests/Security/SameSiteWiringTests.cs`,
`security-review/**`.

## Decisions

- **Strict on staff, Lax on citizens, and the asymmetry is deliberate.** The two
  cookies have different first navigations; one rule for both would either break
  the magic link or leave the staff cookie over-broad.
- **The cost is written next to the setting.** A deep link from an email lands
  anonymous once. That is the trade-off, not a surprise for the next reader.
- **The row refuses the one combination that would be a break** — an external
  provider added later while the cookie is `Strict`.

## Next

- T-31's only remaining residual: name the tunnel proxy in
  `ForwardedHeaders:KnownProxies` so `SameAsRequest` emits `Secure`.
- VULN-01: revoke the OpenAI key, then `just sec-rewrite-plan`.
- T-40 residual: deploy a signature scanner. T-22: a signed DPA.
