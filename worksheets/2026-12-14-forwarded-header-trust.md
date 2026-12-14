# Worksheet: an empty allow-list that allowed everything

## Session
date: 2026-12-14
branch: main
services: ticket-masala (forwarded headers, security policy, tests)

## Done

- **VULN-62 (Medium, new, closed, T-71)** — `ForwardedHeaders` had both trust
  lists cleared, and the comment claimed that made `X-Forwarded-For` inert.
  Measured: with both empty the middleware applies the headers from **any** peer,
  so a caller chose the client address every partitioned rate limiter keys on.
- **`Security/ForwardedHeaderTrust.cs`** — parsing and an enablement decision, so
  the rule is a function rather than a comment.
- **Wiring** — no named proxy ⇒ `ForwardedHeaders.None`; a named proxy enables
  the feature and is the only peer whose headers are read; an unparsable entry is
  skipped (narrows trust, does not stop the app).
- **Tests** — `ForwardedHeaderDisableTests` (7) pins the four states.
- **Live proof** — `proofs/forwarded_header_trust.sh` measures the three cells on
  the running application via the address the app logs for itself.
- **Scorecard** — row `VULN-62` slices the empty-list branch and requires
  `ForwardedHeaders.None` inside it.

## Decisions

- **A rule, not a value.** Clearing the lists was intended to close the door and
  opened it; the replacement states the intent ("off until a proxy is named") in
  a way a check can read.
- **Skip unparsable entries rather than fail startup.** Narrowing trust on a typo
  is the safe direction; refusing to boot is not.

## Next

- T-31 residual: name the tunnel proxy; with VULN-62 that is now also what makes
  the per-citizen partitions real.
- VULN-01: revoke the OpenAI key, then `just sec-rewrite-plan`.
- T-40 residual: deploy a signature scanner. T-22: a signed DPA.
