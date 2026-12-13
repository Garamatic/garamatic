# ZAP baseline against the live stack — portal and ticket-masala

First active scan of these two targets. Earlier runs covered only
`agentic-service`, because ZAP needs a JVM and this host has no working Java
(`/usr/bin/java` is an Apple stub that exits with "Unable to locate a Java
Runtime"). The official ZAP container removes that dependency.

Date: 2026-12-13. Image: `ghcr.io/zaproxy/zaproxy:stable`
(`sha256:d0fa70b1d435b883ed66ab97f8b50a5406dc75e9fbaeef80a8884293c8f9437c`).

```bash
docker run --rm --network garamatic_edge \
  -v "$PWD/security-review/dast/results/zap-live-portal:/zap/wrk:rw" \
  ghcr.io/zaproxy/zaproxy:stable \
  zap-baseline.py -t http://portal:80 -r zap-portal.html -J zap-portal.json

docker run --rm --network garamatic_app \
  -v "$PWD/security-review/dast/results/zap-live-ticketmasala:/zap/wrk:rw" \
  ghcr.io/zaproxy/zaproxy:stable \
  zap-baseline.py -t http://ticket-masala:8080 -r zap-ticketmasala.html -J zap-ticketmasala.json
```

## Results

| Target | Before fixes | After fixes |
|---|---|---|
| `portal:80` | 0 FAIL, 5 WARN, 63 PASS | 0 FAIL, 5 WARN, 63 PASS (3 of the warnings are now accepted-by-decision, see below) |
| `ticket-masala:8080` | 0 FAIL, 12 WARN, 56 PASS | 0 FAIL, 10 WARN, 58 PASS |

No High or Medium risk findings on either target. Every alert below is Low or
Informational.

## Fixed as a result of this scan

| Alert | VULN | Fix |
|---|---|---|
| 10010 Cookie No HttpOnly Flag, 10054 Cookie without SameSite | VULN-22 | `CultureController` allowlists the value and sets `HttpOnly`/`SameSite=Lax`/`Secure` |
| 90004 COOP/CORP missing (both targets) | — | `Cross-Origin-Opener-Policy: same-origin`, `Cross-Origin-Resource-Policy: same-origin` on both |
| 90003 SRI missing ×5, 10017 cross-domain JS ×5 | VULN-24 | SHA-384 on all seven CDN resources, emitted via `Html.Raw` because WebOptimizer drops the attribute |
| *(not a ZAP alert — found while verifying)* | VULN-23 | The portal's asset `location` overrode `add_header`, so JS/CSS shipped with **no** security headers |

## Accepted, with the reason

| Alert | Why it stays |
|---|---|
| 10055 CSP `unsafe-inline` / `unsafe-eval` / wildcard `img-src https:` | The Razor views and the bundled JS depend on inline handlers and `eval` through the chart/htmx code. Tightening it needs a nonce pipeline and a rewrite of the inline scripts — a change with real regression risk that this review cannot verify in a browser. Recorded as T-38, open |
| 90004 Cross-Origin-Embedder-Policy | Only needed for cross-origin isolation APIs (`SharedArrayBuffer`), which neither app uses. `require-corp` would break the CDN assets the views load. Setting a header to silence a scanner, and breaking the pages, is the wrong trade |
| 90003 on the portal (1 instance) | The Vite bundle reference is content-hashed by the build; the remaining alert is the module preload for the hashed entry, which `vite` does not emit an `integrity` attribute for. Fixing it means a post-build HTML rewrite |
| 10049 Storable / Non-Storable Content | Informational; caching of a public landing page is intended |
| 10109 Modern Web Application, 10111/10112 identified auth/session | Informational detections of a SPA and an ASP.NET login form |
| 10031 User Controllable HTML Element Attribute (×8) | **False positive, tested.** ASP.NET Identity echoes submitted values into `value=""` attributes. Posting `<script>alert(1)</script>` to `Input.Email` returns `value="&lt;script&gt;alert(1)&lt;/script&gt;"` — encoded, no raw payload in the response (`grep -c '<script>alert(1)</script>'` → 0) |
| 10027 Suspicious Comments, 10029 Cookie Poisoning | Informational; the cookie is now allowlisted (VULN-22) |

## Limitations

- Baseline scans only (spider + passive rules). No active attack scan was run:
  `zap-baseline.py` is the passive profile, and an active scan against the demo
  would need an authenticated context for the staff pages.
- ZAP reaches the targets over the compose networks, so the scans see the
  containers, not the Cloudflare tunnel.
- The Identity pages are the only anonymous surface `ticket-masala` exposes, so
  the spider covered the login/register/reset flows, `/Home/Demo`, and the
  redirects — not the authenticated ticket screens.
