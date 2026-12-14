# Worksheet: the CSP nonce alphabet, and a checker that measured the wrong page

## Session
date: 2026-12-14
branch: main
services: ticket-masala (web + tests), security-review (meta-repo)

## Done
- `SecurityHeadersMiddleware.cs` issues the nonce with
  `WebEncoders.Base64UrlEncode(RandomNumberGenerator.GetBytes(16))` instead of
  `Convert.ToBase64String`, so the stamped HTML attribute never needs entity
  escaping and always equals the header value. 128 bits of entropy, inside the
  CSP `base64-value` grammar.
- `ContentSecurityPolicyTests.Nonce_needs_no_html_escaping_…`: drives the
  middleware 200 times, asserts `^[A-Za-z0-9_-]+$`, no `+`/`/`/`=`, and that the
  header carries the same value.
- `security-review/proofs/csp_pages_check.py` (new, committed here):
  - strips HTML comments before matching `<script>` blocks (a layout comment
    containing a literal `<script>` mispaired and reported a false positive);
  - refuses to measure a login page (a dead session redirects to it and it
    answers 200, so the checker had been reporting the login page's verdict for
    the page it asked for);
  - reuses its cookie jar by probing a protected page first, instead of posting
    the login form on every run and spending the five-attempt login budget.
- Scorecard row `VULN-57` now also requires `WebEncoders.Base64UrlEncode` in the
  emitter and the test that pins it; the closed-summary sentence names both.
- `bin/secret-scan.sh` (new): three scopes for VULN-01 — `range` (commits not on
  `origin/main`), `history` (everything, tolerating only the two dead demo
  literals), `--selftest` (synthetic key in a throwaway repo must be reported).
  Wired into `just sec` and exposed as `just sec-secrets`. Before it, `just sec`
  was green while a full-history scan reported four hits: nothing enforced it.
- Records: `findings-register.md` VULN-57 and VULN-01 details, `proofs/RUNTIME.md`
  §24, `report.md` §6.17, `security-review/README.md` proof table.

## Decisions
- Fix the generator **and** make the checker entity-decode. The generator removes
  the mismatch; the decoder makes the check measure what a browser sees, so the
  next generator change cannot produce the same phantom failure.
- Keep the standard-base64 form in the record with the measured rate
  (~29% of responses, `1 − (63/64)^22`) rather than describing it as a typo.

## Next
- `VULN-01` still needs owner-authorised key revocation and the history rewrite
  (`just sec-rewrite-plan`).
- Residuals unchanged: `T-22` (DPA), `T-31` (`SameSite=Strict` UX call), `T-40`
  (malware scanner deployed, not written), `T-07` (prompt injection), and naming
  the tunnel proxy in `ForwardedHeaders:KnownProxies`.
- `style-src 'unsafe-inline'` and `img-src https:` remain recorded residuals of
  VULN-57.

## Verification
- `dotnet test` 468 passed.
- `csp_pages_check.py` exit 0 three consecutive runs; 0/40 raw mismatches after
  the change (was ~1 in 3).
- Mutations: standard base64 and a renamed test each flip VULN-57 to OPEN;
  `'unsafe-eval'` and an `onclick=` (from the earlier wave) still do.
- `just sec` 1 open / 55 closed · `--strict` exit 1 · register, threat model, pin
  and both secret scopes green · `report.pdf` rebuilt (60 pp).
- Secret gate mutations: removing `garamatic-agentic-secret-key` from the known
  list turns `history` red on `DEMO_REVIEW_REPORT.md`; the canary fails the run
  when the scan stops matching (verified by the first draft, which matched nothing).
