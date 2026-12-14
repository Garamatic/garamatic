# Worksheet: the two static sites (masala-web, garamatic-web)

## Session
date: 2026-12-14
branch: main
services: masala-web, garamatic-web, demo (compose)

## Done

- Closed **VULN-69** (Medium) — `masala-web` served every `/assets/*.js` and `/assets/*.css`
  with no security header: the cache location set its own `Cache-Control` and nginx
  replaces rather than merges `add_header`. Full header set now repeated in every location
  that declares one; `server_tokens off`; `location /health` moved from
  `add_header Content-Type` to `default_type` (same defect, found by the new checker).
- Closed **VULN-70** (Medium) — `masala-web/config-viewer.html` loaded
  `cdn.tailwindcss.com` (unpinned in-browser compiler) and four cdnjs resources with no
  `integrity`, on a site with no CSP. Tailwind now compiles at build time; viewer logic is
  `src/config-viewer.js`; 11 inline nav handlers became `data-set-lang` / `data-set-theme`
  over one delegated listener; all cdnjs resources SRI-pinned after proving UA-invariance;
  CSP ships `script-src 'self' https://cdnjs.cloudflare.com` with no `'unsafe-inline'`.
- Closed **VULN-71** (Low) — `garamatic-web` declared no security header at all and
  published its nginx version. Full set now applied at server level, `server_tokens off`,
  50x page `internal`.
- Fixed two non-security defects found on the way: `404.html` linked `/assets/index.css`,
  which nothing builds (page shipped unstyled); `masala-web/nginx/default.conf.template`
  and `MASALA_TENANT_ID` were dead config implying a per-tenant serving mode nothing
  implements — both removed.
- New `bin/check-web-headers.py` (`--id VULN-69|70|71`), three scorecard rows, a 29-test
  vitest suite in `masala-web` (structural: no inline script/handler, no Tailwind CDN tag,
  SRI on every cdnjs resource, plus the delegated handler behaviour).

## Decisions

- Kept the two cdnjs scripts and the Font Awesome stylesheet, pinned by SRI, rather than
  bundling them: same choice as VULN-24, and it keeps CSP to one script host.
- `style-src` keeps `'unsafe-inline'` (the pages use `<style>` blocks and `style=` attrs);
  the portal's policy documents the same trade-off.
- Dropped the deprecated `X-XSS-Protection` from `masala-web` to match the portal.
- Verified the CSP by running the pages in headless Chromium rather than trusting the
  header: modules executed (Prism `token comment` markup, `#uptime` filled), zero
  violations.

## Next

- Remaining open finding is **VULN-01** only (revoke the OpenAI key, then
  `just sec-rewrite-plan`) — owner-gated.
- Partial threats need decisions, not code: T-22 (DPA), T-40 (deploy a scanner),
  T-31 (name the tunnel proxy in `ForwardedHeaders:KnownProxies`), T-07 (inherent),
  T-72 (per-service broker accounts).
- `config-viewer.html` renders an error in the demo because `tenants/` is not committed;
  functional, not security, and left alone.
