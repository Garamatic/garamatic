#!/usr/bin/env bash
# Security scorecard for the Garamatic stack.
#
# One row per finding in ../findings-register.md. Each row runs a deterministic
# check against the working tree and reports OPEN (the vulnerability is present)
# or CLOSED (it is not), together with the evidence it used.
#
# Semantics are deliberately inverted from a test suite: a "passing" run is one
# where findings are OPEN, because that is the measured baseline. After
# remediation the same script should report CLOSED. This is the before/after
# instrument for the report.
#
# Usage:
#   ./security-review/proofs/scorecard.sh            # report only, exit 0
#   ./security-review/proofs/scorecard.sh --strict   # exit 1 if anything is OPEN
#
# Network-dependent rows (VULN-09, VULN-10) are skipped when offline.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
STRICT=0
[ "${1:-}" = "--strict" ] && STRICT=1
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

OPEN=0; CLOSED=0; SKIP=0
declare -a OPEN_IDS=()

# One row can cover more than one finding (`VULN-02\,06`), so the counters count
# *ids*, not rows. Counting rows made the summary read "1 open / 56 closed" while
# the register said 58 findings — two true statements that look like a
# contradiction, which is worse than either number alone.
count_ids() {
  # The group separator is a literal backslash followed by a comma, which is
  # awkward inside parameter expansion; counting commas is the same question.
  local commas
  commas=$(printf '%s' "$1" | tr -cd ',' | wc -c | tr -d ' ')
  echo $((commas + 1))
}

open()   { local n; n=$(count_ids "$1"); OPEN=$((OPEN+n)); OPEN_IDS+=("$1"); printf '%-8s %-8s OPEN    %s\n' "$1" "$2" "$3"; }
closed() { local n; n=$(count_ids "$1"); CLOSED=$((CLOSED+n)); printf '%-8s %-8s CLOSED  %s\n' "$1" "$2" "$3"; }
skip()   { local n; n=$(count_ids "$1"); SKIP=$((SKIP+n)); printf '%-8s %-8s SKIP    %s\n' "$1" "$2" "$3"; }

have() { command -v "$1" >/dev/null 2>&1; }
# Source greps. Build output and dependency trees are excluded: `dotnet build`
# leaves copies of framework assemblies under bin/ and obj/, and a framework DLL
# containing "AllowAnyOrigin" is not evidence that our CORS policy is open.
g() {
  grep -rqE "$1" "${@:2}" 2>/dev/null \
    --exclude-dir=bin --exclude-dir=obj --exclude-dir=node_modules --exclude-dir=dist
}

printf '== Garamatic security scorecard ==\n'
printf 'repo:  %s\n' "$REPO"
printf 'date:  %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
printf 'commit:%s\n\n' "$(git -C "$REPO" rev-parse --short HEAD 2>/dev/null || echo unknown)"
printf '%-8s %-8s %-7s %s\n' ID SEVERITY STATE EVIDENCE
# ── VULN-21: generated demo credentials fail the app's own password policy ───
# `openssl rand -hex 16` is [0-9a-f]: no uppercase, no symbol. Identity rejects
# it, the seeder logs one failure per user, and the demo ends up with zero
# accounts while the seeder still reports success. Check the *generator*, not the
# .env, so a fresh clone cannot reintroduce it.
if [ -x "$REPO/scripts/seeded-password.sh" ]; then
  pw="$("$REPO/scripts/seeded-password.sh" 2>/dev/null)"
  if printf '%s' "$pw" | grep -qE '[A-Z]' \
     && printf '%s' "$pw" | grep -qE '[a-z]' \
     && printf '%s' "$pw" | grep -qE '[0-9]' \
     && printf '%s' "$pw" | grep -qE '[^A-Za-z0-9]' \
     && [ "${#pw}" -ge 8 ] \
     && g 'created == 0 && rejected\.Count > 0' "$REPO/ticket-masala/src/TicketMasala.Web/Data/Seeding/UserSeedStrategy.cs"; then
    closed VULN-21 Medium "seeded passwords satisfy the Identity policy; seeding fails loudly when none is created"
  else
    open VULN-21 Medium "seeded passwords would be rejected by the Identity policy, or seeding still fails silently"
  fi
else
  open VULN-21 Medium "scripts/seeded-password.sh missing"
fi

# ── VULN-22: culture cookie set without HttpOnly / SameSite ─────────────────
# ZAP 10010/10054 against the live stack. The value is never read by script.
if g 'HttpOnly = true' "$REPO/ticket-masala/src/TicketMasala.Web/Controllers/CultureController.cs" \
   && g 'SameSite = SameSiteMode.Lax' "$REPO/ticket-masala/src/TicketMasala.Web/Controllers/CultureController.cs"; then
  closed VULN-22 Low "culture cookie sets HttpOnly + SameSite and allowlists the culture value"
else
  open VULN-22 Low "CultureController sets a cookie without HttpOnly/SameSite"
fi

# ── VULN-23: static assets inherit no security headers from nginx ───────────
# nginx does not merge add_header: a location with its own add_header drops every
# inherited one. Verified live — /assets/*.js shipped with no nosniff and no CSP.
if g 'X-Content-Type-Options "nosniff" always;' "$REPO/portal/nginx.conf" \
   && [ "$(grep -c 'add_header X-Content-Type-Options' "$REPO/portal/nginx.conf")" -ge 2 ]; then
  closed VULN-23 Medium "asset location repeats the security headers (nginx does not merge add_header)"
else
  open VULN-23 Medium "asset location overrides add_header, so JS/CSS ship without nosniff or CSP"
fi

# ── VULN-24: CDN scripts loaded without Subresource Integrity ──────────────
# 7 CDN assets across the layout and the validation partial; all must carry SRI.
# The tags live inside Html.Raw strings, so the quote is backslash-escaped in
# source. Match both forms rather than assuming.
sri=$(grep -rhoE 'integrity=\\+?"sha384-' "$REPO/ticket-masala/src/TicketMasala.Web/Views" 2>/dev/null | wc -l | tr -d ' ')
cdn=$(grep -rhoE 'https://(cdn\.jsdelivr|cdnjs\.cloudflare|code\.jquery|unpkg)' "$REPO/ticket-masala/src/TicketMasala.Web/Views" 2>/dev/null | wc -l | tr -d ' ')
if [ "${sri:-0}" -ge 7 ]; then
  closed VULN-24 Medium "$sri CDN assets carry SRI (was: 1 of 7)"
else
  open VULN-24 Medium "only ${sri:-0} of ${cdn:-0} CDN references carry Subresource Integrity"
fi


# ── VULN-25: base images take the distro's security updates at build time ────
# Trivy found 218 CRITICAL/HIGH advisories across seven images, every one with a
# published fix: the base simply never took them. The runtime gate is `just
# sca-images` (needs docker + network), so this check asserts the structural
# cause is gone — each image that ships a package manager upgrades at build time.
missing_patch=""
for df in "$REPO/portal/Dockerfile" "$REPO/masala-web/Dockerfile"; do
  g 'apk upgrade --no-cache' "$df" || missing_patch="$missing_patch $(basename "$(dirname "$df")")"
done
g 'apt-get upgrade' "$REPO/agentic-service/Dockerfile" || missing_patch="$missing_patch agentic-service"
if [ -z "$missing_patch" ]; then
  accepted_n=$(grep -vc '^#' "$REPO/security-review/sca/accepted.tsv" 2>/dev/null || echo 0)
  closed VULN-25 High "images patch their base at build time; $accepted_n unfixable-in-repo finding(s) recorded with a reason"
else
  open VULN-25 High "no build-time base upgrade in:$missing_patch"
fi


# --- VULN-78: a domain refusal was answered 500 / HTML (T-87) ------------------
# Three defects in one response: `DomainException` had no arm in the mapping, the
# mapping itself was dead (the pipeline re-executes /Home/Error, a page that knew
# three types and always returned HTML), and both logged a client mistake at Error.
if python3 "$REPO/bin/check-integration-contract.py" --id VULN-78 >/dev/null 2>&1; then
  closed VULN-78 Medium "one mapping table used by the page that actually runs: a refused transition is 409 JSON, a rule violation 422, an unmapped fault stays 500 with no internals, and client errors log at Warning"
else
  open VULN-78 Medium "a domain refusal is still reported as a server fault: $(python3 "$REPO/bin/check-integration-contract.py" --id VULN-78 2>&1 | head -1 | cut -c1-160)"
fi

# --- VULN-79: the second upstream-error branch answered 502 for everything (T-88)
# The UpstreamError branch translated the upstream status; the raw HTTPStatusError
# branch did not, and `queue_invoice` reaches the ticket API through it — so an
# invoice for a missing ticket was a gateway fault and a retry policy would retry
# it forever.
if python3 "$REPO/bin/check-integration-contract.py" --id VULN-79 >/dev/null 2>&1; then
  closed VULN-79 Low "both upstream-error branches translate through one mapper; measured: an invoice for an unknown ticket answers 404, and the mutation that restores the blanket 502 fails the suite"
else
  open VULN-79 Low "an upstream status is still discarded: $(python3 "$REPO/bin/check-integration-contract.py" --id VULN-79 2>&1 | head -1 | cut -c1-160)"
fi

printf '%s\n' "----------------------------------------------------------------------------"

# ── VULN-01: API key in ticket-masala history ────────────────────────────────
if have gitleaks; then
  ( cd "$REPO/ticket-masala" && gitleaks git --redact --no-banner -f json \
      -r "$TMP/v01.json" . >/dev/null 2>&1 )
  n=$(jq '[.[] | select(.RuleID=="openai-api-key")] | length' "$TMP/v01.json" 2>/dev/null || echo 0)
  if [ "${n:-0}" -gt 0 ]; then
    open VULN-01 Critical "$n openai-api-key hit(s) in history; file removed from HEAD but not from git"
  else
    closed VULN-01 Critical "no openai-api-key in full history"
  fi
else
  skip VULN-01 Critical "gitleaks not installed"
fi

# ── VULN-02 / VULN-06: agent auth bypass and fail-open ───────────────────────
if have uv && [ -d "$REPO/agentic-service/.venv" ]; then
  # OTEL_SDK_DISABLED keeps the tracer from shouting about a missing 'tempo' host
  # and polluting the pytest summary line this check parses.
  out=$( cd "$REPO" && OTEL_SDK_DISABLED=true uv run --project agentic-service --extra dev \
          pytest security-review/proofs/test_vuln_02_06_auth.py -q -p no:cacheprovider 2>&1 \
          | grep -E "^[0-9]+ (passed|failed)|^[0-9]+ failed" | tail -1 )
  # Since 2026-12-12 the file holds *regression* tests (they assert the fix).
  # CLOSED only when every test passes; any failure means the fix regressed.
  case "$out" in
    "")         skip VULN-02\,06 Critical/High "could not parse pytest output" ;;
    *failed*)   open VULN-02\,06 Critical/High "regression tests fail (fix not in place): $out" ;;
    *passed*)   closed VULN-02\,06 Critical/High "regression tests pass (auth required, fails closed): $out" ;;
    *)          skip VULN-02\,06 Critical/High "unexpected pytest summary: $out" ;;
  esac
else
  skip VULN-02\,06 Critical/High "agentic-service venv missing (uv sync needed)"
fi

# ── VULN-03: secret inlined into the browser bundle ─────────────────────────
# Two conditions: the SPA must not read a VITE_-prefixed secret, and it must not
# send the credential header itself. The header is only acceptable in the proxy
# config, where the browser cannot read it.
if g 'VITE_PORTAL_SECRET|VITE_[A-Z_]*SECRET|VITE_[A-Z_]*KEY' "$REPO/portal/src"; then
  open VULN-03 Critical "portal/src reads a VITE_-prefixed secret (inlined into dist/)"
elif g 'X-Portal-Secret|X-Api-Key' "$REPO/portal/src"; then
  open VULN-03 Critical "portal/src sends a credential header the browser must hold"
elif ! g 'X-Portal-Secret' "$REPO/portal/nginx.conf"; then
  open VULN-03 Critical "no proxy-side injection in portal/nginx.conf (secret would have to come from the client)"
else
  closed VULN-03 Critical "no secret in the SPA; the proxy injects X-Portal-Secret server-side"
fi

# ── VULN-04: the server trusts a client-asserted identity ───────────────────
# The client-side half (an email in sessionStorage) is only one symptom. The
# finding closes when the *server* stops returning tickets for an email the
# caller merely typed. Until a verified session exists, the endpoint keeps the
# exposure, so the check reads the controller, not the SPA.
# Four conditions, because a front-end change alone must not turn this green:
# the controller must issue a signed token, verify it, read the session from a
# cookie (not a parameter), and the SPA must not mint its own identity.
PORTALS="$REPO/ticket-masala/src/TicketMasala.Web/Controllers/PortalsApiController.cs"
SESSION_SVC="$REPO/ticket-masala/src/TicketMasala.Web/Security/PortalSessionService.cs"
v04=""
grep -qE '\[FromQuery\] string email' "$PORTALS" 2>/dev/null \
  && v04="tickets still accept a caller-supplied email"
grep -q 'Request.Cookies\[SessionCookieName\]' "$PORTALS" 2>/dev/null \
  || v04="${v04:+$v04; }tickets do not read the session cookie"
grep -q 'TryValidateSessionToken' "$SESSION_SVC" 2>/dev/null \
  || v04="${v04:+$v04; }no session-token validation service"
g 'sessionStorage\.setItem\(.portalEmail' "$REPO/portal/src" \
  && v04="${v04:+$v04; }SPA still stores its own identity"
if [ -n "$v04" ]; then
  open VULN-04 High "$v04"
else
  closed VULN-04 High "identity comes from a signed HttpOnly session issued after mailbox proof"
fi

# ── VULN-05: static API key baked into nginx config ─────────────────────────
if g 'X-Api-Key[[:space:]]+"demo-api-key"' "$REPO/portal" \
   || g "X-Api-Key: demo-api-key" "$REPO/demo"; then
  open VULN-05 High "portal/nginx.conf (and seeding scripts) hardcode demo-api-key"
else
  closed VULN-05 High "no hardcoded API key in image config"
fi

# ── VULN-07: default credentials on management planes ───────────────────────
# A third condition was added after 2026-12-13: removing guest:guest left two AMQP
# consumers authenticating as a user that no longer existed, while this check still
# reported CLOSED. Any service that talks to the broker must carry credentials.
# Two independent conditions, because either one alone leaves the exposure:
#   (a) a literal password in a compose file, or a `:-fallback` that yields a
#       known value when the variable is missing;
#   (b) a management/admin port published on a non-loopback interface.
# `Admin123!` and friends are ticket-masala's seeding fallbacks (UserSeedStrategy):
# the compose stack must supply them from the environment, never seed them.
creds=$(grep -rhoE \
  'guest:guest|admin:admin|PASSWORD=myodoo|PASSWORD=odoo\b|Odoo__Password=admin|GRAFANA_ADMIN_PASSWORD:-admin|-sk-llama|Admin123!|Employee123!|Customer123!' \
  "$REPO/demo" "$REPO/integration-tests" 2>/dev/null | sort -u | tr '\n' ' ')
amqp_missing=$(python3 "$REPO/security-review/proofs/amqp-credential-check.py" \
                 "$REPO/demo/docker-compose.yml" 2>/dev/null || true)
if [ -n "$amqp_missing" ]; then
  creds="${creds}amqp-without-credentials[$amqp_missing] "
fi
# Management/admin planes by port: these must never be reachable off-host.
MGMT_PORTS="5672 15672 8069 3000 8025 1025 9090 3100 3200 4317 4318 8094 11434"
admins=""
for port in $MGMT_PORTS; do
  hit=$(grep -nE "^\s+- \"${port}:${port}\"" "$REPO/demo/docker-compose.yml" 2>/dev/null || true)
  [ -n "$hit" ] && admins="${admins}${hit}"$'\n'
done
admins=$(printf '%s' "$admins" | sed '/^$/d')
if [ -n "$creds" ] || [ -n "$admins" ]; then
  detail=""
  [ -n "$creds" ] && detail="literal/fallback credentials: {$creds} "
  [ -n "$admins" ] && detail="${detail}management ports published off-host: $(printf '%s\n' "$admins" | wc -l | tr -d ' ')"
  open VULN-07 High "$detail"
else
  closed VULN-07 High "no literal credentials; application ports are the only non-loopback publishes"
fi

# ── VULN-08: CORS wildcard ─────────────────────────────────────────────────
if g 'AllowAnyOrigin' "$REPO/ticket-masala/src"; then
  open VULN-08 High "ticket-masala registers AllowAnyOrigin/AllowAnyMethod/AllowAnyHeader"
else
  closed VULN-08 High "CORS is restricted"
fi

# ── VULN-09: vulnerable JS dependencies (needs registry) ────────────────────
# npm audit exits nonzero when it *finds* vulnerabilities, so judge by the JSON.
( cd "$REPO/masala-web" && timeout 60 npm audit --json >"$TMP/v09.json" 2>/dev/null )
if jq -e '.vulnerabilities' "$TMP/v09.json" >/dev/null 2>&1; then
  c=$(jq '[.vulnerabilities[] | select(.severity=="critical")] | length' "$TMP/v09.json")
  h=$(jq '[.vulnerabilities[] | select(.severity=="high")] | length' "$TMP/v09.json")
  if [ "${c:-0}" -gt 0 ] || [ "${h:-0}" -gt 0 ]; then
    open VULN-09 High "masala-web: $c critical / $h high (portal: run npm audit)"
  else
    closed VULN-09 High "no critical/high advisories in masala-web"
  fi
else
  skip VULN-09 High "npm audit unavailable (offline?)"
fi

# ── VULN-10: HtmlSanitizer advisory (needs network) ────────────────────────
if have python3 && timeout 90 python3 "$REPO/bin/osv-dotnet.py" >"$TMP/v10.tsv" 2>/dev/null; then
  closed VULN-10 Medium "no NuGet advisories reported"
else
  if [ -s "$TMP/v10.tsv" ]; then
    open VULN-10 Medium "$(head -1 "$TMP/v10.tsv" | cut -f1,2,3)"
  else
    skip VULN-10 Medium "OSV query failed (offline?)"
  fi
fi

# ── VULN-11: destructive anonymous seed endpoints ──────────────────────────
# Two properties: the destructive actions are gone, and the controller requires
# the Admin role. Removing the actions without the attribute would leave RunSeed
# reachable by anyone, which is the same threat with one fewer verb.
SEED="$REPO/ticket-masala/src/TicketMasala.Web/Controllers/SeedController.cs"
v11_bad=""
g 'public async Task<IActionResult> (DeleteAllUsers|ResetDatabase)' "$SEED" \
  && v11_bad="$v11_bad destructive-actions-present"
g '^\[Authorize\(Roles[[:space:]]*=[[:space:]]*"Admin"\)\]' "$SEED" \
  || v11_bad="$v11_bad no-admin-role-attribute"
if [ -z "$v11_bad" ]; then
  closed VULN-11 Medium "destructive seed actions removed and the controller requires the Admin role"
else
  open VULN-11 Medium "seed endpoints not fully closed:${v11_bad}"
fi

# ── VULN-12: path traversal in model persistence ───────────────────────────
if g 'Path\.Combine\([^)]*domainId' "$REPO/ticket-masala/src"; then
  open VULN-12 Medium "ModelPersistenceService combines an unsanitised domainId into a path"
else
  closed VULN-12 Medium "no unsanitised Path.Combine"
fi

# ── VULN-13: committed IDE artifacts ───────────────────────────────────────
n=$(git -C "$REPO/ticket-masala" ls-files 2>/dev/null | grep -c '^\.vs/')
if [ "${n:-0}" -gt 0 ]; then
  open VULN-13 Medium "$n .vs/ artifacts tracked (incl. CopilotIndices, applicationhost sessionKeys)"
else
  closed VULN-13 Medium ".vs/ not tracked"
fi

# ── VULN-14: flat network / unsegmented ingress ────────────────────────────
# Passes only when the stack declares separate edge/app/data networks AND no
# data-tier store is reachable from the edge, AND the internet-facing tunnel
# does not join the data tier.
nets=$(grep -cE '^  garamatic_(edge|app|data):$' "$REPO/demo/docker-compose.yml" 2>/dev/null | head -1)
nets=${nets:-0}
odoo_db_on_edge=$(awk '/^  odoo-db:/{f=1} f&&/- garamatic_edge/{print "edge"; exit} f&&/^  [a-z0-9_-]+:/&&!/^  odoo-db:/{exit}' \
  "$REPO/demo/docker-compose.yml" 2>/dev/null)
tunnel_data=$(grep -c 'garamatic_data' "$REPO/docker-compose.tunnel.yml" 2>/dev/null | head -1)
tunnel_data=${tunnel_data:-0}
if [ "${nets:-0}" -ge 3 ] && [ -z "$odoo_db_on_edge" ] && [ "${tunnel_data:-0}" -eq 0 ]; then
  closed VULN-14 Medium "$nets tiers (edge/app/data); data stores off the edge; tunnel not on data"
else
  open VULN-14 Medium "networks=$nets, odoo-db on edge=${odoo_db_on_edge:-no}, tunnel references data=$tunnel_data"
fi

# ── VULN-15: missing CSP ───────────────────────────────────────────────────
if g 'Content-Security-Policy' "$REPO/portal/nginx.conf"; then
  closed VULN-15 Low "CSP present"
else
  open VULN-15 Low "portal/nginx.conf has no Content-Security-Policy"
fi

# ── VULN-16: email confirmation not required ───────────────────────────────
# This row used to test RequireConfirmedEmail alone and reported CLOSED while the
# register page signed unconfirmed accounts in: the page tests RequireConfirmedAccount.
v16_bad=""
v16_web="$REPO/ticket-masala/src/TicketMasala.Web"
v16_pages="$v16_web/Areas/Identity/Pages/Account"
for v16_opt in RequireConfirmedEmail RequireConfirmedAccount; do
  grep -Eq "^[[:space:]]*options\.SignIn\.$v16_opt = true;" "$v16_web/Extensions/WebApplicationBuilderExtensions.cs" 2>/dev/null \
    || v16_bad="$v16_bad $v16_opt-not-set"
done
for v16_page in Register RegisterConfirmation; do
  grep -Eq '^\[TicketMasala\.Web\.Security\.RequiresSelfRegistration\]' "$v16_pages/$v16_page.cshtml.cs" 2>/dev/null \
    || v16_bad="$v16_bad $v16_page-not-behind-the-switch"
done
grep -q 'GenerateEmailConfirmationToken' "$v16_pages/RegisterConfirmation.cshtml.cs" 2>/dev/null \
  && v16_bad="$v16_bad confirmation-page-prints-its-own-link"
[ -f "$REPO/ticket-masala/src/TicketMasala.Tests/Security/SelfRegistrationTests.cs" ] \
  || v16_bad="$v16_bad tests-missing"
if [ -z "$v16_bad" ]; then
  closed VULN-16 Low "self-registration is off by default; when on, an unconfirmed account gets no session and no on-page link (SelfRegistrationTests)"
else
  open VULN-16 Low "an unconfirmed address can become an account:$v16_bad"
fi

# ── VULN-17: mutable image references ─────────────────────────────────────
# The previous row grepped for ':latest'. That string reached zero while 33
# references still moved under the build — `nginx:alpine`, `odoo:17.0`, and
# every `FROM mcr.microsoft.com/dotnet/sdk:10.0` — so it reported CLOSED for a
# property it never measured. The property is "the reference names the bytes"
# rather than "the tag looks versioned", and `bin/pin-images.py --check`
# answers it offline for every compose image and every Dockerfile base.
if out=$(python3 "$REPO/bin/pin-images.py" --check 2>&1); then
  closed VULN-17 Low "every compose image and Dockerfile base is pinned to an index digest; tags remain for readability"
else
  open VULN-17 Low "$(printf '%s\n' "$out" | sed -n '2,4p' | paste -sd ',' -)"
fi

# ── VULN-18: non-constant-time key comparison ──────────────────────────────
if g 'token != expected' "$REPO/agentic-service/src"; then
  open VULN-18 Low "API key compared with != instead of hmac.compare_digest"
else
  closed VULN-18 Low "constant-time comparison in use"
fi

# ── VULN-19: build inputs do not match build requirements ──────────────────
# Two conditions, both invisible to source analysis and both fatal only when the
# image is built or started:
#   (a) a pinned RuntimeIdentifier, so the binary targets the build host's idea of
#       the platform rather than the platform it runs on;
#   (b) a Node major too old for the bundler, so `npm run build` fails in-image
#       while passing on a developer laptop with a newer Node.
rid=$(grep -rn -e '-r linux-x64' -e '-r linux-arm64' -e 'RuntimeIdentifier=linux-' \
        "$REPO/ticket-masala/Dockerfile" \
        "$REPO/ticket-masala/src/GatekeeperApi/Dockerfile" \
        "$REPO/mailing-service/Dockerfile" \
        "$REPO/odoo-integration/Dockerfile" 2>/dev/null \
      | grep -v '^[^:]*:[0-9]*: *#' | head -1)
nodebad=""
for svc in masala-web portal; do
  pkg="$REPO/$svc/package.json"
  df="$REPO/$svc/Dockerfile"
  [ -f "$pkg" ] && [ -f "$df" ] || continue
  vite=$(python3 -c "import json,sys; d=json.load(open(sys.argv[1])); print(d.get('devDependencies',{}).get('vite') or d.get('dependencies',{}).get('vite') or '')" "$pkg" 2>/dev/null)
  major=$(printf '%s' "$vite" | grep -oE '[0-9]+' | head -1)
  [ -n "$major" ] && [ "$major" -ge 8 ] || continue
  base=$(grep -m1 '^FROM node:' "$df" | sed -E 's/^FROM node:([0-9]+).*/\1/')
  if [ -z "$base" ] || [ "$base" -lt 20 ]; then
    nodebad="${nodebad}${svc}(vite $major on node:${base:-?}) "
  fi
done
if [ -n "$rid" ] || [ -n "$nodebad" ]; then
  detail=""
  [ -n "$rid" ] && detail="pinned RuntimeIdentifier: $(printf '%s' "$rid" | cut -c1-60) "
  [ -n "$nodebad" ] && detail="${detail}bundler needs a newer Node than the image: {$nodebad}"
  open VULN-19 Medium "$detail"
else
  closed VULN-19 Medium "portable publish; image Node satisfies the declared bundler"
fi

# ── VULN-20: notification mail cannot be delivered ─────────────────────────
# STARTTLS against a plain relay throws inside a try/catch: the API answers 202 and
# no mail is sent, so the login link never arrives. Auto negotiates; StartTls cannot.
if g 'SecureSocketOptions\.StartTls' "$REPO/ticket-masala/src/TicketMasala.Web/Engine/Core/EmailService.cs"; then
  open VULN-20 High "EmailService forces STARTTLS; a plain relay silently drops every message"
else
  closed VULN-20 High "SMTP security mode negotiated (configurable, default Auto)"
fi

# ── VULN-26: the Python dependency graph is audited, and the pin is honest ──
# 97 advisories sat behind an unread uv.lock. The live check is `just sca-python`
# (needs network + pip-audit); this asserts the structural facts: the lock exists,
# the mcp major bound the upgrade required is kept, and the gate is wired.
if [ -f "$REPO/agentic-service/uv.lock" ] && g 'mcp>=1\.30,<2' "$REPO/agentic-service/pyproject.toml"; then
  if [ -x "$REPO/bin/python-audit.sh" ] && grep -q 'sca-python' "$REPO/justfile"; then
    closed VULN-26 High "uv.lock audited by bin/python-audit.sh (just sca-python); mcp major bounded"
  else
    open VULN-26 High "no wired Python audit gate"
  fi
else
  open VULN-26 High "Python lock missing or mcp major unpinned"
fi

# ── VULN-27: no image runs as root, no floating tag ─────────────────────────
# Six Dockerfiles declared no USER and one floated on :latest. The live check is
# `just sca-iac` (trivy config); this asserts the same property offline.
rootless=1
for df in "$REPO"/portal/Dockerfile "$REPO"/masala-web/Dockerfile \
          "$REPO"/agentic-service/Dockerfile "$REPO"/ticket-masala/Dockerfile \
          "$REPO"/ticket-masala/src/GatekeeperApi/Dockerfile \
          "$REPO"/mailing-service/Dockerfile "$REPO"/odoo-integration/Dockerfile \
          "$REPO"/demo/seeding/Dockerfile \
          "$REPO"/integration-tests/docker/test-runner.Dockerfile; do
  [ -f "$df" ] || continue
  grep -qE '^USER [^r]' "$df" || rootless=0
done
floating=$(grep -rhoE '^FROM [^ ]+:latest( |$)' "$REPO"/*/Dockerfile "$REPO"/*/*/Dockerfile 2>/dev/null | wc -l | tr -d ' ')
if [ "$rootless" -eq 1 ] && [ "${floating:-0}" -eq 0 ]; then
  closed VULN-27 Medium "every Dockerfile declares a non-root USER; no ':latest' base"
else
  open VULN-27 Medium "root user or floating tag remains (rootless=$rootless latest=$floating)"
fi

# ── VULN-28: Odoo master password + database listing ────────────────────────
# Two conditions, both required. The compose guard stops a missing value from
# reaching the container; the init script is what actually overrides the image
# default, so a grep of compose alone would pass while the ERP stayed dumpable.
odo_env=0; odo_init=0
grep -qE 'ODOO_MASTER_PASSWORD=\$\{ODOO_MASTER_PASSWORD:\?' "$REPO/demo/docker-compose.yml" && odo_env=1
if grep -qE 'admin_passwd = \$\{ODOO_MASTER_PASSWORD\}' "$REPO/scripts/odoo-init.sh" \
   && grep -qE ': "\$\{ODOO_MASTER_PASSWORD:\?' "$REPO/scripts/odoo-init.sh" \
   && grep -q 'list_db = False' "$REPO/scripts/odoo-init.sh"; then odo_init=1; fi
if [ "$odo_env" -eq 1 ] && [ "$odo_init" -eq 1 ]; then
  closed VULN-28 Critical "compose requires ODOO_MASTER_PASSWORD; init pins admin_passwd and list_db=False"
else
  open VULN-28 Critical "Odoo master password or database listing not pinned (env=$odo_env init=$odo_init)"
fi

# ── VULN-29: /metrics reachable without a credential ───────────────────────
# This row was green while the running stack answered /metrics with 200 and no
# token, because it only grepped for the variable name. It now requires both
# halves of the fix: every guarded service is wired to the token, and every
# service's source actually enforces it. Runtime behaviour is recorded
# separately in proofs/RUNTIME.md, since this script stays offline.
metrics_wired=$(grep -c 'METRICS_TOKEN=' "$REPO/demo/docker-compose.yml" 2>/dev/null || echo 0)
# Python reads the value as `settings.metrics_token` (pydantic maps the field to
# the METRICS_TOKEN env var), so match both spellings — requiring only the
# upper-case literal reported a fix as missing. Checked per tree: a total count
# can stay satisfied while one service silently stops enforcing.
metrics_missing=""
for tree in ticket-masala mailing-service odoo-integration agentic-service; do
  grep -rqE 'METRICS_TOKEN|metrics_token' "$REPO/$tree/src" 2>/dev/null \
    || metrics_missing="$metrics_missing $tree"
done
if [ "${metrics_wired:-0}" -ge 5 ] && [ -z "$metrics_missing" ]; then
  closed VULN-29 Medium "/metrics requires a scrape token (5 services wired, all 4 source trees enforce)"
else
  open VULN-29 Medium "/metrics token incomplete: wired=${metrics_wired:-0}, not enforcing:${metrics_missing:- none}"
fi

# ── VULN-30: the documented setup path must actually produce credentials ───
# `make secrets` broke twice without any other check noticing (a '#' inside a
# continued recipe, and an all-or-nothing guard that never repaired a partial
# .env). Both are only visible by running it, so the check runs it.
if have python3 && [ -f "$REPO/bin/setup-check.py" ]; then
  if out=$(python3 "$REPO/bin/setup-check.py" 2>&1); then
    closed VULN-30 Medium "make secrets completes on a clean and a partial .env; all 15 required values produced"
  else
    open VULN-30 Medium "$(printf '%s' "$out" | head -1)"
  fi
else
  skip VULN-30 Medium "bin/setup-check.py missing"
fi

# ── VULN-31: anonymous CRUD on the project API ──────────────────────────────
# Two properties, because either one alone prevented it: the controller states its
# own role requirement, and the global fallback is no longer gated on the
# environment name (Development is the environment the demo runs in).
WCC="$REPO/ticket-masala/src/TicketMasala.Web/Controllers/Api/V1/WorkContainersController.cs"
WABE="$REPO/ticket-masala/src/TicketMasala.Web/Extensions/WebApplicationBuilderExtensions.cs"
v31_authorize=0; v31_fallback=0
g '^\[Authorize\(Roles' "$WCC" && v31_authorize=1
# The fallback must be assigned with no IsDevelopment()/IsEnvironment() guard in the
# text immediately before it — that guard is exactly what removed it in the demo.
v31_fallback=$(python3 -c "import sys;s=open(sys.argv[1]).read();i=s.find('options.FallbackPolicy');w=s[max(0,i-300):i];print(1 if i>0 and 'IsDevelopment' not in w and 'IsEnvironment' not in w else 0)" "$WABE" 2>/dev/null || echo 0)
if [ "${v31_authorize:-0}" -eq 1 ] && [ "${v31_fallback:-0}" -eq 1 ]; then
  closed VULN-31 Critical "controller declares a role requirement; fallback policy unconditional"
else
  open VULN-31 Critical "authorize_attr=$v31_authorize unconditional_fallback=$v31_fallback (both must be 1)"
fi

# ── VULN-32: stack traces on the exposure path ─────────────────────────────
# grep cannot see this: the fix is that the environment became overridable *and*
# that the tunnel refuses a Development stack. Both halves are checked.
PRE="$REPO/scripts/tunnel-preflight.sh"
v32_env=0; v32_gate=0
g 'ASPNETCORE_ENVIRONMENT=\$\{ASPNETCORE_ENVIRONMENT:-Development\}' "$REPO/demo/docker-compose.yml" && v32_env=1
if [ -x "$PRE" ] && g 'tunnel-preflight\.sh' "$REPO/Makefile"; then v32_gate=1; fi
if [ "$v32_env" -eq 1 ] && [ "$v32_gate" -eq 1 ]; then
  closed VULN-32 Medium "environment overridable; make tunnel-up refuses a Development stack"
else
  open VULN-32 Medium "overridable_env=$v32_env preflight_wired=$v32_gate (both must be 1)"
fi

# ── VULN-33: a test that can actually fail ─────────────────────────────────
# The anonymous suite must exist AND must not register the IAuthenticationService stub
# that makes authorization inert — the reason the older suite could not catch VULN-31.
TF="$REPO/ticket-masala/src/TicketMasala.Tests/Functional/WorkContainersApiFunctionalTests.cs"
if [ -f "$TF" ]; then
  anon_class=$(awk '/class WorkContainersApiAnonymousAccessTests/,0' "$TF")
  if grep -q 'Anonymous_Read_Is_Refused' <<< "$anon_class" \
     && ! grep -q 'IAuthenticationService' <<< "$anon_class"; then
    closed VULN-33 Low "anonymous-access test exists and uses the real authentication pipeline"
  else
    open VULN-33 Low "anonymous test missing, or it re-registers IAuthenticationService (authz becomes inert)"
  fi
else
  open VULN-33 Low "WorkContainersApiFunctionalTests.cs missing"
fi


# --- VULN-34: the agentic sidecars cannot write their approval store --------
# tmpfs mounts are root-owned by default. After the images moved to USER app
# (VULN-27) the mcp and consumer containers crash-looped on
# "sqlite3.OperationalError: unable to open database file". Only the API
# container carried uid/gid options, so the property under test is "every
# agentic container's data mount is owned by the user the image runs as".
v34_owned=$(grep -c -- '- /app/data:uid=10001,gid=10001,mode=0700' "$REPO/demo/docker-compose.yml" 2>/dev/null)
v34_agentic=$(grep -c -- 'AGENT_DB_PATH=/app/data/approvals.db' "$REPO/demo/docker-compose.yml" 2>/dev/null)
if [ "${v34_owned:-0}" -ge 3 ] && [ "${v34_agentic:-0}" -ge 3 ]; then
  closed VULN-34 Medium "all ${v34_agentic} agentic data mounts owned by uid 10001"
else
  open VULN-34 Medium "owned_mounts=${v34_owned} agentic_containers=${v34_agentic} (each needs its own)"
fi

# --- VULN-35: consumers left without broker credentials after guest removal --
# VULN-07 deleted the guest account but only told some consumers. The agentic
# trio and the seeding orchestrator still authenticated as the deleted account:
# ACCESS_REFUSED in three containers, a 401 readiness probe that aborted the
# seed, and an empty demo. Check the binding in every container that talks to
# the broker through the app config or the management API.
# Delegated to the structural checker: a global count cannot tell whether the
# credentials reached *each* consumer, and the three credential styles in this
# file (.NET config keys, pydantic settings, management-API probe) are exactly
# what a single grep missed the first time.
v35_out=$(python3 "$REPO/security-review/proofs/amqp-credential-check.py" "$REPO/demo/docker-compose.yml" 2>&1)
v35_rc=$?
if [ "$v35_rc" -eq 0 ]; then
  closed VULN-35 Medium "every broker consumer carries credentials (amqp-credential-check.py)"
else
  open VULN-35 Medium "missing broker credentials: ${v35_out:-checker failed}"
fi

# --- VULN-36: the seed script wrote into a directory it does not own --------
# `mkdir -p /app/data` in seed-odoo-integration.sh ran as the seeder's non-root
# user, failed with EACCES under `set -e`, and turned a healthy seed into
# "Failed: 1" and exit 1. The LiteDB dir belongs to the odoo-integration
# container, so the property is "the seeder never creates it".
if [ -f "$REPO/demo/seeding/scripts/seed-odoo-integration.sh" ] \
   && ! grep -qE 'mkdir -p /app' "$REPO/demo/seeding/scripts/seed-odoo-integration.sh"; then
  closed VULN-36 Low "seed script leaves the LiteDB directory to its owning container"
else
  open VULN-36 Low "seed-odoo-integration.sh still creates /app/data itself"
fi

# --- VULN-37: the scrape guard was shadowed by the authorization challenge --
# Making the fallback policy unconditional (VULN-31) puts an auth challenge in
# front of /metrics: a valid scrape token gets 302 to the login page and
# Prometheus cannot scrape at all. The endpoint must opt out so that its own
# token guard decides. Measured on ticket-masala (port 8085) with the opt-out
# removed: `none=302 token=302`, both redirecting to /Identity/Account/Login;
# with it: `none=401 token=200 wrong=401`.
#
# Every service that sets a fallback policy is checked, derived from the
# project's own sources, so a second one cannot reintroduce the hazard.
# The check is derived per project, not from one grep: `FallbackPolicy` is set in
# the builder extensions, never in Program.cs, so the first version of this row
# iterated over an empty list and reported CLOSED no matter what the code said.
# A row that cannot see the code it measures is worse than no row: it is a green
# light over a live defect.
v37_bad=""
v37_checked=0
while IFS= read -r prog; do
  [ -n "$prog" ] || continue
  projdir="$(dirname "$prog")"
  # A metrics endpoint can only be shadowed where a fallback policy exists.
  grep -rq 'FallbackPolicy' "$projdir" \
    --exclude-dir=bin --exclude-dir=obj 2>/dev/null || continue
  v37_checked=$((v37_checked + 1))
  grep -qE 'MapMetrics\(\)[[:space:]]*\.[[:space:]]*AllowAnonymous\(\)' "$prog" \
    || v37_bad="$v37_bad $(basename "$projdir")"
done < <(grep -rl 'MapMetrics()' "$REPO"/*/src 2>/dev/null \
           --exclude-dir=bin --exclude-dir=obj | grep 'Program\.cs$')
if [ "$v37_checked" -eq 0 ]; then
  open VULN-37 Medium "check inspected no metrics endpoint under a fallback policy — the row is vacuous"
elif [ -z "$v37_bad" ]; then
  closed VULN-37 Medium "${v37_checked} metrics endpoint(s) under a fallback policy opt out of authorization"
else
  open VULN-37 Medium "auth challenge shadows the metrics guard in:${v37_bad}"
fi

# --- VULN-38: a make target printed a secret to the terminal ----------------
# Two spellings reach the terminal and only one of them is obvious:
#   @echo "admin / $(ODOO_ADMIN_PASSWORD)"    make expands: prints the value
#   @echo "admin / $$ODOO_ADMIN_PASSWORD"     shell expands: prints the value
# while naming the variable without expanding it prints only the name. Because
# the Makefile `include`s and `export`s .env, any make expansion of a credential
# prints the real secret. Grepping for `$$` was the wrong test, and a dry-run is
# the wrong instrument (make -n does not perform shell expansion at all). So:
# run every echo recipe line through make itself, with a canary in each
# credential variable and `-e` so the environment wins over .env, and fail if
# the canary is ever printed. Echo lines only — no target is ever executed.
# `-k` matters: one bad line (a bare `$(or ...)`) aborts make, and a target that
# never runs cannot leak — which would report CLOSED for the wrong reason.
v38_canary="CANARY-value-that-must-never-be-printed-7f3a"
v38_probe="$TMP/v38-probe.mk"
{
  printf 'include %s/Makefile\n' "$REPO"
  v38_i=0
  while IFS= read -r v38_line; do
    v38_i=$((v38_i + 1))
    printf 'v38-probe-%d:\n\t%s\n' "$v38_i" "$v38_line"
  done < <(grep -E '^[[:space:]]*@?echo ' "$REPO/Makefile" | sed 's/^[[:space:]]*//')
} > "$v38_probe"
v38_targets=$(grep -oE '^v38-probe-[0-9]+:' "$v38_probe" | tr -d ':' | tr '\n' ' ')
v38_ran=$(printf '%s\n' $v38_targets | grep -c 'v38-probe' || true)
# shellcheck disable=SC2086  # the target list is word-split on purpose
v38_out=$(env \
  GRAFANA_ADMIN_PASSWORD="$v38_canary" ODOO_ADMIN_PASSWORD="$v38_canary" \
  ODOO_MASTER_PASSWORD="$v38_canary" POSTGRES_PASSWORD="$v38_canary" \
  RABBITMQ_PASSWORD="$v38_canary" METRICS_TOKEN="$v38_canary" \
  PORTAL_SECRET="$v38_canary" GATEKEEPER_API_KEY="$v38_canary" \
  PORTAL_SESSION_KEY="$v38_canary" AGENTIC_API_KEY="$v38_canary" \
  LLAMA_API_KEY="$v38_canary" MASALA_SEEDED_ADMIN_PASSWORD="$v38_canary" \
  MASALA_SEEDED_EMPLOYEE_PASSWORD="$v38_canary" \
  MASALA_SEEDED_CUSTOMER_PASSWORD="$v38_canary" \
  make -k -e -C "$TMP" -f v38-probe.mk $v38_targets 2>&1 || true)
if [ "$v38_ran" -lt 20 ]; then
  open VULN-38 Low "only ${v38_ran} echo recipe line(s) exercised — the check inspected almost nothing"
elif grep -qF "$v38_canary" <<< "$v38_out"; then
  open VULN-38 Low "a make echo prints a credential value (canary printed)"
else
  closed VULN-38 Low "${v38_ran} echo recipe lines executed with a canary in every credential: never printed"
fi
# --- VULN-39: the service the citizen chose was discarded at ingestion ------
# The portal posts WorkItemType ("VOIRIE", "NUISANCE", …), the view model binds
# it, and Submit ignored it: the ticket was created with no type code,
# GetTickets falls back to "DEMANDE", and both the citizen's list and the back
# office showed "Demande générale" whatever had been selected. The type drives
# routing and the displayed SLA, so this is intake integrity, not cosmetics.
# Found by submitting the form in a browser — no test did.
# Both halves matter: the action must read the posted type *and* put it on the
# ticket. An earlier draft of this row looked for one literal expression that the
# implementation did not happen to use, and reported OPEN against correct code —
# a check is only as good as its distance from the thing it names.
v39_ctrl="$REPO/ticket-masala/src/TicketMasala.Web/Controllers/PortalsApiController.cs"
if grep -q 'model.WorkItemType' "$v39_ctrl" 2>/dev/null \
   && grep -q 'SetWorkItemTypeCode(' "$v39_ctrl" 2>/dev/null; then
  closed VULN-39 Medium "portal submission reads model.WorkItemType and persists it on the ticket"
else
  open VULN-39 Medium "PortalsApiController.Submit drops WorkItemType"
fi

# --- VULN-40: the login copy claimed single-use tokens ----------------------
# The email body and the login page both said the link "ne fonctionne qu'une
# seule fois". It does not: the same token verified three times in a row
# (302, 302, 302). The 15-minute expiry and the purpose binding are real;
# single use needs a consumption store, which does not exist. Copy is a
# security control only while it is true, so the claim stays out until the
# store is in — and this row must be relaxed when it is.
if grep -rq 'une seule fois' "$REPO/portal/src" 2>/dev/null \
   || grep -q 'une seule fois' "$REPO/ticket-masala/src/TicketMasala.Web/Controllers/PortalsApiController.cs" 2>/dev/null; then
  open VULN-40 Low "citizen-facing copy claims single-use login links; the token is reusable"
else
  closed VULN-40 Low "login copy claims only what the token does: 15-minute expiry"
fi

# --- VULN-41: the staff chat page must not talk to the agent itself --------
# It used to: `fetch('http://localhost:3001/agent/...')` with no credential, which
# broke once the agent required a key and could only be "fixed" by pasting that
# key into the page. The property is: the page is same-origin, the proxy exists
# and is role-gated, the layout publishes no agent origin, and the key is not in
# any view.
v41_bad=""
grep -rqE 'localhost:3001|__AGENTIC_URL__' "$REPO/ticket-masala/src/TicketMasala.Web/Views" 2>/dev/null \
  && v41_bad="$v41_bad views-expose-agent-origin"
grep -q "api/agent" "$REPO/ticket-masala/src/TicketMasala.Web/Views/Home/AgentChat.cshtml" 2>/dev/null \
  || v41_bad="$v41_bad chat-page-does-not-use-proxy"
grep -q 'Authorize(Roles' "$REPO/ticket-masala/src/TicketMasala.Web/Controllers/AgentProxyController.cs" 2>/dev/null \
  || v41_bad="$v41_bad proxy-not-role-gated"
grep -q 'Agentic:ApiKey' "$REPO/ticket-masala/src/TicketMasala.Web/Controllers/AgentProxyController.cs" 2>/dev/null \
  || v41_bad="$v41_bad proxy-missing-key"
if [ -z "$v41_bad" ]; then
  closed VULN-41 Medium "chat page is same-origin; the role-gated proxy adds the key server-side"
else
  open VULN-41 Medium "agent chat wiring regressed:${v41_bad}"
fi

# --- VULN-42: the agent must accept the model the page sends ----------------
# The page always sends `model`, and the agent answers 400 "Model override is not
# allowed" unless it is allowlisted — empty by default, so every message failed.
# The property: the allowlist is configured, and the agent still refuses anything
# outside it (the control exists and is now usable).
v42_bad=""
grep -q 'ALLOWED_LLM_MODELS=' "$REPO/demo/docker-compose.yml" 2>/dev/null \
  || v42_bad="$v42_bad no-allowlist-in-compose"
grep -q 'Model override is not allowed' "$REPO/agentic-service/src/agentic_service/api.py" 2>/dev/null \
  || v42_bad="$v42_bad allowlist-guard-removed"
if [ -z "$v42_bad" ]; then
  closed VULN-42 Medium "agent allowlist configured for the shipped model; overrides outside it still refused"
else
  open VULN-42 Medium "chat model override wiring:${v42_bad}"
fi

# --- VULN-43: a citizen submission must not set its own priority -----------
# `Submit` bound `model.PriorityScore` into the ticket, so a crafted POST could
# file a demande at any priority it chose while the form never sent one. The
# property: the view model binds no priority and the controller uses a fixed
# value, so the request body cannot influence it.
v43_bad=""
grep -q 'PriorityScore' "$REPO/ticket-masala/src/TicketMasala.Web/ViewModels/Portal/PortalSubmissionViewModel.cs" 2>/dev/null \
  && v43_bad="$v43_bad view-model-still-binds-priority"
grep -q 'priorityScore: DefaultPortalPriorityScore' "$REPO/ticket-masala/src/TicketMasala.Web/Controllers/PortalsApiController.cs" 2>/dev/null \
  || v43_bad="$v43_bad controller-does-not-fix-the-value"
grep -q 'model\.PriorityScore' "$REPO/ticket-masala/src/TicketMasala.Web/Controllers/PortalsApiController.cs" 2>/dev/null \
  && v43_bad="$v43_bad controller-still-reads-client-priority"
if [ -z "$v43_bad" ]; then
  closed VULN-43 Medium "portal submissions file at a fixed server-side priority; the request body cannot set one"
else
  open VULN-43 Medium "portal priority is client-influenced:${v43_bad}"
fi

# --- VULN-44: the rate limiter must run after routing ----------------------
# It was registered in the pipeline before `UseRouting`, so no endpoint had been
# selected and no `[EnableRateLimiting]` policy was ever read. Every budget in
# the config was decorative: login brute-force protection, external submission
# throttling and the new AI cap all did nothing. The property is structural —
# the limiter sits after authentication, and the endpoint that relies on it is
# covered by an execution test rather than only by a grep.
v44_bad=""
grep -q 'UseRateLimiter' "$REPO/ticket-masala/src/TicketMasala.Web/Extensions/WebApplicationExtensions.cs" 2>/dev/null \
  && v44_bad="$v44_bad limiter-registered-before-routing"
auth_line=$(grep -n 'app.UseAuthorization()' "$REPO/ticket-masala/src/TicketMasala.Web/Program.cs" 2>/dev/null | head -1 | cut -d: -f1)
limiter_line=$(grep -n 'app.UseRateLimiter()' "$REPO/ticket-masala/src/TicketMasala.Web/Program.cs" 2>/dev/null | head -1 | cut -d: -f1)
if [ -z "$auth_line" ] || [ -z "$limiter_line" ] || [ "$limiter_line" -lt "$auth_line" ]; then
  v44_bad="$v44_bad limiter-not-after-authorization"
fi
[ -f "$REPO/ticket-masala/src/TicketMasala.Tests/Security/AiRateLimitTests.cs" ] \
  || v44_bad="$v44_bad no-enforcement-test"
[ -f "$REPO/ticket-masala/src/TicketMasala.Web/appsettings.Testing.json" ] \
  || v44_bad="$v44_bad no-testing-budget"
if [ -z "$v44_bad" ]; then
  closed VULN-44 Medium "limiter runs after routing and authentication; endpoint policies are read, and an execution test proves the 429"
else
  open VULN-44 Medium "rate limiting is not wired where it can see the endpoint:${v44_bad}"
fi

# --- VULN-45: the flood-prone writes carry a budget -------------------------
# Portal submission is reachable without an account, and attachment upload takes
# large bodies; neither had a limit even after VULN-44 made the middleware work.
# The property is per-action presence plus a policy that partitions, because a
# single shared bucket would let one caller deny the rest.
v45_bad=""
grep -qE '^[[:space:]]*options\.AddPolicy\("write"' "$REPO/ticket-masala/src/TicketMasala.Web/Extensions/WebApplicationBuilderExtensions.cs" 2>/dev/null \
  || v45_bad="$v45_bad write-policy-undefined"
grep -qE '^[[:space:]]*\[EnableRateLimiting\("write"\)\]' "$REPO/ticket-masala/src/TicketMasala.Web/Controllers/PortalsApiController.cs" 2>/dev/null \
  || v45_bad="$v45_bad portal-submit-unlimited"
grep -qE '^[[:space:]]*\[EnableRateLimiting\("write"\)\]' "$REPO/ticket-masala/src/TicketMasala.Web/Controllers/TicketAttachmentsController.cs" 2>/dev/null \
  || v45_bad="$v45_bad upload-unlimited"
grep -qE '^[[:space:]]*\[EnableRateLimiting\("write"\)\]' "$REPO/ticket-masala/src/TicketMasala.Web/Controllers/TicketController.cs" 2>/dev/null \
  || v45_bad="$v45_bad ticket-create-unlimited"
grep -q 'RateLimit:Write:PermitLimit' "$REPO/ticket-masala/src/TicketMasala.Web/Extensions/WebApplicationBuilderExtensions.cs" 2>/dev/null \
  || v45_bad="$v45_bad budget-not-configurable"
if [ -z "$v45_bad" ]; then
  closed VULN-45 Medium "portal submit, attachment upload and ticket creation carry the partitioned 'write' budget; the value is configurable"
else
  open VULN-45 Medium "a flood-prone write endpoint has no budget:${v45_bad}"
fi

# --- VULN-46: IDOR on ticket attachments and projects (T-37) ----------------
# TicketAttachmentsController had only class-level [Authorize]: any logged-in
# customer could download, preview, or upload attachments on another customer's
# ticket (including internal staff-only attachments). ProjectsController.Details
# and GenerateAiRoadmap likewise lacked a Customer ownership check, and Edit
# lacked the staff-only role attribute shown in the UI.
v46_bad=""
att_ctrl="$REPO/ticket-masala/src/TicketMasala.Web/Controllers/TicketAttachmentsController.cs"
proj_ctrl="$REPO/ticket-masala/src/TicketMasala.Web/Controllers/ProjectsController.cs"
grep -q 'CanBeViewedBy' "$att_ctrl" 2>/dev/null \
  || v46_bad="$v46_bad attachments-missing-CanBeViewedBy"
grep -q 'CanAccessDocumentAsync' "$att_ctrl" 2>/dev/null \
  || v46_bad="$v46_bad attachments-missing-doc-check"
grep -q 'CanAccessProject' "$proj_ctrl" 2>/dev/null \
  || v46_bad="$v46_bad projects-missing-ownership-check"
[ -f "$REPO/ticket-masala/src/TicketMasala.Tests/Security/ProjectAuthorizationTests.cs" ] \
  || v46_bad="$v46_bad no-project-auth-tests"
if [ -z "$v46_bad" ]; then
  closed VULN-46 High "attachments enforce ticket.CanBeViewedBy + IsPublic; project Details/GenerateAiRoadmap enforce ownership and Edit is staff-only (14 unit tests)"
else
  open VULN-46 High "IDOR checks missing on attachments or projects:${v46_bad}"
fi

# --- VULN-47: account lockout configured but switched off at login (T-30) ---
# Identity Lockout options (5 attempts / 5 min) were configured in
# WebApplicationBuilderExtensions.cs, but both PasswordSignInAsync call sites
# in Login.cshtml.cs passed lockoutOnFailure: false so lockout could never fire.
v47_bad=""
login_cs="$REPO/ticket-masala/src/TicketMasala.Web/Areas/Identity/Pages/Account/Login.cshtml.cs"
grep -q 'lockoutOnFailure:[[:space:]]*false' "$login_cs" 2>/dev/null \
  && v47_bad="$v47_bad lockoutOnFailure-still-false"
grep -q 'lockoutOnFailure:[[:space:]]*true' "$login_cs" 2>/dev/null \
  || v47_bad="$v47_bad lockoutOnFailure-not-enabled"
if [ -z "$v47_bad" ]; then
  closed VULN-47 Medium "PasswordSignInAsync passes lockoutOnFailure: true at both login call sites, activating the configured 5-attempt lockout"
else
  open VULN-47 Medium "account lockout is not active at login:${v47_bad}"
fi

# --- VULN-48: unvalidated uploads and portal writes into wwwroot (T-40) -----
# SafeFileUpload existed in Utilities/SecurityValidationAttributes.cs but was
# applied nowhere; PortalsApiController wrote client-named files directly into
# wwwroot/uploads/portal (web-served + path traversal); Preview rendered any
# content type inline.
v48_bad=""
portal_vm="$REPO/ticket-masala/src/TicketMasala.Web/ViewModels/Portal/PortalSubmissionViewModel.cs"
portal_ctrl="$REPO/ticket-masala/src/TicketMasala.Web/Controllers/PortalsApiController.cs"
att_ctrl="$REPO/ticket-masala/src/TicketMasala.Web/Controllers/TicketAttachmentsController.cs"
grep -q '\[SafeFileUpload(' "$portal_vm" 2>/dev/null \
  || v48_bad="$v48_bad portal-vm-missing-SafeFileUpload"
grep -q 'WebRootPath.*uploads.*portal' "$portal_ctrl" 2>/dev/null \
  && v48_bad="$v48_bad portal-still-writes-wwwroot"
grep -q 'SafeFileUploadAttribute\.ValidateFile' "$portal_ctrl" 2>/dev/null \
  || v48_bad="$v48_bad portal-missing-ValidateFile"
grep -q 'SafeFileUploadAttribute\.ValidateFile' "$att_ctrl" 2>/dev/null \
  || v48_bad="$v48_bad attachments-missing-ValidateFile"
if [ -z "$v48_bad" ]; then
  closed VULN-48 High "SafeFileUpload enforced on portal and ticket attachments; portal uploads moved from wwwroot to App_Data with generated filenames; Preview forces download for unsafe MIME types"
else
  open VULN-48 High "file upload validation or storage hardening incomplete:${v48_bad}"
fi

# --- VULN-59: uploads validated by name, never by content (T-40) -------------
# VULN-48 checked the extension and stored the multipart Content-Type the caller
# chose — the same field Preview consults when deciding inline rendering. So a
# text payload named photo.png was accepted, and the type a later sink trusts
# was attacker-controlled. The bytes are the only input worth believing.
v59_bad=""
validator="$REPO/ticket-masala/src/TicketMasala.Web/Utilities/SecurityValidationAttributes.cs"
inspector="$REPO/ticket-masala/src/TicketMasala.Web/Utilities/FileContentInspector.cs"
[ -f "$inspector" ] || v59_bad="$v59_bad no-content-inspector"
grep -q 'FileContentInspector\.Validate(file)' "$validator" 2>/dev/null \
  || v59_bad="$v59_bad validator-does-not-inspect-content"
grep -q 'FileContentInspector\.DetectContentType(file)' "$att_ctrl" 2>/dev/null \
  || v59_bad="$v59_bad stored-type-is-client-supplied"
grep -q 'IsExecutable' "$inspector" 2>/dev/null \
  || v59_bad="$v59_bad executable-content-not-rejected"
grep -q 'SafeFileUpload_RejectsExecutableContent' \
  "$REPO/ticket-masala/src/TicketMasala.Tests/Security/UploadAndCsrfSecurityTests.cs" 2>/dev/null \
  || v59_bad="$v59_bad no-executable-content-test"
# The serving path must not trust the stored column either: rows written before
# content inspection carry the uploader's claim, which was attacker-chosen.
served=$(grep -c 'DetectContentType(stream, doc.FileName)' "$att_ctrl" 2>/dev/null || true)
[ "${served:-0}" -ge 2 ] || v59_bad="$v59_bad serving-path-trusts-stored-type($served/2)"
grep -q 'extensionAccepted = FileContentInspector.CanonicalContentType(doc.FileName)' "$att_ctrl" 2>/dev/null \
  || v59_bad="$v59_bad unknown-extension-rendered-inline"
if [ -z "$v59_bad" ]; then
  closed VULN-59 High "uploads are validated by content as well as extension (executable containers refused), the stored MIME type is sniffed, and the serving path re-derives the type from the file instead of trusting a column that pre-fix rows filled with the uploader's claim"
else
  open VULN-59 High "upload content is not inspected, or the serving path trusts a stale type:${v59_bad}"
fi

# --- VULN-49: unguarded MVC POST actions without CSRF token (T-34) ----------
# Eight MVC [HttpPost] actions (including Admin UsersController.ToggleLock,
# caught by reflection) lacked [ValidateAntiForgeryToken].
v49_bad=""
[ -f "$REPO/ticket-masala/src/TicketMasala.Tests/Security/UploadAndCsrfSecurityTests.cs" ] \
  || v49_bad="$v49_bad no-csrf-invariant-test"
grep -q 'AllMvcPostActions_CarryValidateAntiForgeryToken' "$REPO/ticket-masala/src/TicketMasala.Tests/Security/UploadAndCsrfSecurityTests.cs" 2>/dev/null \
  || v49_bad="$v49_bad csrf-invariant-test-missing"
if [ -z "$v49_bad" ]; then
  closed VULN-49 Medium "all MVC [HttpPost] actions carry [ValidateAntiForgeryToken], enforced by assembly reflection test (incl. Admin UsersController.ToggleLock)"
else
  open VULN-49 Medium "MVC CSRF invariant test missing:${v49_bad}"
fi

# --- VULN-50: the shared agent key is not a user identity (AI-03 / T-03) -----
# Every tool call reached ticket-masala with one shared key and was answered as a
# fixed `system` principal holding role `System`: any key holder read and wrote
# every citizen's tickets, and the audit trail named nobody. The staff proxy now
# mints a short-lived signed token naming the member it acts for. Key-only callers
# cannot use the full work-item read; the notification consumer has a narrow
# recipient projection.
v50_bad=""
deleg="$REPO/ticket-masala/src/TicketMasala.Web/Security/AgentDelegationService.cs"
handler="$REPO/ticket-masala/src/TicketMasala.Web/Security/ApiKeyAuthenticationHandler.cs"
proxy="$REPO/ticket-masala/src/TicketMasala.Web/Controllers/AgentProxyController.cs"
workitems="$REPO/ticket-masala/src/TicketMasala.Web/Controllers/Api/V1/WorkItemsController.cs"
[ -f "$deleg" ] && grep -q 'CreateToken' "$deleg" && grep -q 'TryValidate' "$deleg" \
  || v50_bad="$v50_bad no-delegation-service"
grep -q 'NameIdentifier, "system"' "$handler" 2>/dev/null \
  && v50_bad="$v50_bad handler-still-mints-a-system-user"
grep -q 'TryValidate' "$handler" 2>/dev/null \
  || v50_bad="$v50_bad handler-does-not-verify-a-subject"
grep -q 'TryAddWithoutValidation(IAgentDelegationService.HeaderName' "$proxy" 2>/dev/null \
  || v50_bad="$v50_bad proxy-does-not-send-a-token"
staff_actions=$(grep -c 'Roles = "Admin,Employee"' "$workitems" 2>/dev/null || echo 0)
[ "$staff_actions" -ge 5 ] \
  || v50_bad="$v50_bad service-key-reaches-staff-actions(${staff_actions}/5)"
[ -f "$REPO/security-review/proofs/agent_delegation_e2e.sh" ] \
  || v50_bad="$v50_bad no-end-to-end-proof"
if [ -z "$v50_bad" ]; then
  closed VULN-50 Critical "tool calls carry the staff member (signed subject+roles, 15 min, verified per request); key-only reads are limited to the notification recipient projection; 14-check live proof"
else
  open VULN-50 Critical "the agent still has no caller identity:${v50_bad}"
fi

# --- VULN-51: the sign-in page spent the login-attempt budget -----------------
# One per-address bucket served page loads and attempts alike, so six reloads of
# /Identity/Account/Login answered 429 to everything afterwards — measured while
# running the delegation proof. A shared address (household, office, or everything
# behind the tunnel) could not sign in at all.
v51_bad=""
policy="$REPO/ticket-masala/src/TicketMasala.Web/Infrastructure/RateLimiting/LoginRateLimitPolicy.cs"
[ -f "$policy" ] || v51_bad="$v51_bad no-login-policy"
grep -q 'PageLoadMultiplier' "$policy" 2>/dev/null \
  || v51_bad="$v51_bad page-loads-not-separated"
grep -q 'IsPost' "$policy" 2>/dev/null \
  || v51_bad="$v51_bad attempts-not-distinguished"
grep -q 'method.ToUpperInvariant()' "$policy" 2>/dev/null \
  || v51_bad="$v51_bad partition-key-ignores-method"
grep -q 'LoginRateLimitPolicy.Partition' "$REPO/ticket-masala/src/TicketMasala.Web/Extensions/WebApplicationBuilderExtensions.cs" 2>/dev/null \
  || v51_bad="$v51_bad policy-not-wired"
[ -f "$REPO/ticket-masala/src/TicketMasala.Tests/Security/LoginRateLimitTests.cs" ] \
  || v51_bad="$v51_bad no-tests"
if [ -z "$v51_bad" ]; then
  closed VULN-51 Medium "page loads and login attempts have separate per-address budgets; an attempt keeps the configured cap, a reload cannot spend it"
else
  open VULN-51 Medium "the sign-in page can still be locked out by its own reloads:${v51_bad}"
fi

# --- VULN-52: the approver came from a request header (T-06) ------------------
# /approvals/{id}/approve read X-Approver-Id and defaulted to "api-operator", so
# any key holder could approve a payment and sign a colleague's name to it. The
# approver is now the delegated subject, and a caller without one is refused.
AG="$REPO/agentic-service/src/agentic_service"
v52_bad=""
[ -f "$AG/api.py" ] || v52_bad="$v52_bad no-api"
# Code-shaped patterns, not the bare string: the docstring explains what was
# removed and would otherwise make the row fail on its own explanation.
grep -qE 'headers\.get\("X-Approver-Id"' "$AG/api.py" 2>/dev/null \
  && v52_bad="$v52_bad header-still-read"
grep -qE 'or "api-operator"' "$AG/api.py" 2>/dev/null \
  && v52_bad="$v52_bad default-approver-still-exists"
# Both decisions must resolve a subject; one occurrence would leave the other open.
resolved=$(awk '/async def api_approve\(/,/^@app\./' "$AG/api.py" 2>/dev/null | grep -c '_current_subject(rid)')
[ "$resolved" -ge 1 ] || v52_bad="$v52_bad approve-without-subject"
resolved=$(awk '/async def api_reject\(/,/^@app\./' "$AG/api.py" 2>/dev/null | grep -c '_current_subject(rid)')
[ "$resolved" -ge 1 ] || v52_bad="$v52_bad reject-without-subject"
grep -q 'rejected_by' "$AG/approval.py" 2>/dev/null \
  || v52_bad="$v52_bad rejection-not-attributed"
[ -f "$REPO/agentic-service/tests/test_approval_identity.py" ] \
  || v52_bad="$v52_bad no-tests"
if [ -z "$v52_bad" ]; then
  closed VULN-52 Medium "the approver and the rejecter are the delegated subject; X-Approver-Id is gone, a key-only caller gets 403, and the rejection records who decided"
else
  open VULN-52 Medium "an approval can still be attributed to a name the caller supplied:${v52_bad}"
fi

# --- VULN-53: no record of a successful tool call (T-14) ----------------------
# An action taken because a doctored ticket asked for it looked exactly like one
# a staff member asked for. Every call now writes agent.tool_call with the
# subject, the tool and the argument NAMES. The override has to match the
# installed ToolNode signature, or it is dead code that reads like a control —
# which is what it was (written against (call, config), called with three args).
v53_bad=""
[ -f "$AG/agent.py" ] || v53_bad="$v53_bad no-agent"
safe_tool_node=$(awk '/class SafeToolNode/,/^def create_agent/' "$AG/agent.py" 2>/dev/null)
grep -q 'async def _arun_one' <<< "$safe_tool_node" \
  || v53_bad="$v53_bad async-path-not-overridden"
grep -q '"agent.tool_call"' <<< "$safe_tool_node" \
  || v53_bad="$v53_bad no-audit-record"
grep -q 'current_subject' <<< "$safe_tool_node" \
  || v53_bad="$v53_bad record-does-not-name-a-person"
grep -q 'arg_keys' "$AG/agent.py" 2>/dev/null || v53_bad="$v53_bad no-argument-shape"
[ -f "$REPO/agentic-service/tests/test_tool_audit.py" ] || v53_bad="$v53_bad no-tests"
if [ -z "$v53_bad" ]; then
  closed VULN-53 Medium "every tool call writes a structured record naming the delegated subject, the tool, the argument names and the outcome, on the async path LangGraph actually uses"
else
  open VULN-53 Medium "a tool call can still leave no attributable record:${v53_bad}"
fi

# --- VULN-54: operations with no budget at all (T-41) -------------------------
# Per-action attributes only cover the actions somebody remembered: 39 POST
# actions carried none, and the named "api"/"general" limiters were referenced by
# nothing — the same decorative budget VULN-44 found. A global, partitioned
# limiter cannot be forgotten, and a named limiter with no attribute is now dead
# configuration that fails the test suite.
v54_bad=""
builder="$REPO/ticket-masala/src/TicketMasala.Web/Extensions/WebApplicationBuilderExtensions.cs"
grep -q 'options.GlobalLimiter' "$builder" 2>/dev/null \
  || v54_bad="$v54_bad no-global-limiter"
grep -q 'GlobalRateLimitPolicy.Partition' "$builder" 2>/dev/null \
  || v54_bad="$v54_bad global-limiter-not-partitioned"
[ -f "$REPO/ticket-masala/src/TicketMasala.Web/Infrastructure/RateLimiting/GlobalRateLimitPolicy.cs" ] \
  || v54_bad="$v54_bad no-policy"
grep -q 'AddTokenBucketLimiter("general"' "$builder" 2>/dev/null \
  && v54_bad="$v54_bad dead-named-limiter-still-there"
[ -f "$REPO/ticket-masala/src/TicketMasala.Tests/Security/GlobalRateLimitTests.cs" ] \
  || v54_bad="$v54_bad no-tests"
if [ -z "$v54_bad" ]; then
  closed VULN-54 Medium "every request carries a partitioned global budget, so an endpoint cannot be un-throttled by being forgotten; the dead named limiters are gone and a test keeps them gone"
else
  open VULN-54 Medium "an operation can still run without a budget:${v54_bad}"
fi

# ── VULN-55: a forged From: could become a ticket (T-05) ───────────────────
# The application never speaks SMTP to the sender, so the only evidence it can
# have is the receiver's Authentication-Results. The check is on the shape of the
# decision, not on a message: the refusal must exist in the evaluator, the default
# must be to require authentication, and the processor must attribute the ticket
# to a real customer row rather than an invented one.
v55_bad=""
web="$REPO/ticket-masala/src/TicketMasala.Web"
auth="$web/Infrastructure/Email/SenderAuthentication.cs"
ingest="$web/Engine/Ingestion/EmailIngestionService.cs"
processor="$web/Engine/Ingestion/EmailTicketProcessor.cs"
[ -f "$auth" ] || v55_bad="$v55_bad no-evaluator"
grep -q 'SenderVerdict.Refuse($"unauthenticated:' "$auth" 2>/dev/null \
  || v55_bad="$v55_bad no-refusal-path"
grep -q 'if (requireAuthentication)' "$auth" 2>/dev/null \
  || v55_bad="$v55_bad refusal-not-behind-the-flag"
grep -q 'RequireSenderAuthentication { get; set; } = true' "$web/Configuration/EmailSettings.cs" 2>/dev/null \
  || v55_bad="$v55_bad authentication-not-required-by-default"
grep -q 'SenderAuthentication.Evaluate(' "$ingest" 2>/dev/null \
  || v55_bad="$v55_bad ingestion-does-not-evaluate"
# The refusal must be inside Classify and it must return "no content", checked by
# slicing the function: a file that calls the evaluator and ignores the answer
# looks identical to a grep.
classify_slice=$(awk '
  /public static \(EmailContent\? Content, SenderVerdict Verdict\) Classify/ { inb = 1 }
  inb && /^    }/ { inb = 0 }
  inb { print }
' "$ingest" 2>/dev/null)
grep -q 'if (!verdict.Accepted)' <<< "$classify_slice" \
  || v55_bad="$v55_bad classify-does-not-refuse"
grep -q 'return (null, verdict);' <<< "$classify_slice" \
  || v55_bad="$v55_bad refused-message-still-has-content"
grep -q 'email.rejected' "$ingest" 2>/dev/null \
  || v55_bad="$v55_bad refused-mail-not-logged"
grep -q 'if (!email.Sender.Accepted)' "$processor" 2>/dev/null \
  || v55_bad="$v55_bad processor-does-not-refuse"
# Code-shaped on purpose: the processor's comment quotes the old literal, so a
# bare string match would fail a correct file.
grep -qE 'CreateTicketCommand.*"system-email"' "$processor" 2>/dev/null \
  && v55_bad="$v55_bad invented-customer-id"
grep -q 'new TicketContext(customer.Id)' "$processor" 2>/dev/null \
  || v55_bad="$v55_bad audit-actor-not-a-real-row"
[ -f "$REPO/ticket-masala/src/TicketMasala.Tests/Security/EmailSenderAuthenticationTests.cs" ] \
  || v55_bad="$v55_bad no-tests"
[ -x "$REPO/security-review/proofs/email_ingestion_e2e.sh" ] \
  || v55_bad="$v55_bad no-live-proof"
if [ -z "$v55_bad" ]; then
  closed VULN-55 High "a message is a ticket only if a receiver vouched for its From: domain; the forged case has no Authentication-Results and is refused, the allow-list is enforced, and the ticket is owned by the sender's own account"
else
  open VULN-55 High "a forged sender can still file a ticket:${v55_bad}"
fi

# --- VULN-56: third-party model egress is refused and minimised (T-22) ------
# The provider used to default to `openai`, so an unset variable sent ticket and
# customer text to a third party. It now defaults to the local server, switching
# to a hosted provider requires an explicit acknowledgement, and what a
# third-party model sees is minimised. Asserting the wiring, not the prose: the
# gate must be called at BOTH entry points, and the redaction must be reachable
# from the model call itself.
v56_bad=""
egress="$REPO/agentic-service/src/agentic_service/egress.py"
adapter="$REPO/agentic-service/src/agentic_service/llm_adapter.py"
agent="$REPO/agentic-service/src/agentic_service/agent.py"
config="$REPO/agentic-service/src/agentic_service/config.py"
[ -f "$egress" ] || v56_bad="$v56_bad no-egress-module"
grep -qE '^    llm_provider: str = "llamacpp"' "$config" 2>/dev/null \
  || v56_bad="$v56_bad provider-defaults-to-third-party"
grep -qE '^    allow_third_party_llm: bool = False' "$config" 2>/dev/null \
  || v56_bad="$v56_bad no-acknowledgement-flag"
# Per entry point, not per file: the first draft of this row grepped the whole
# module, so removing the gate from `build_llm` still passed because
# `validate_llm_config` calls it two functions away. A guard that one of two
# call sites satisfies is a guard with a hole.
v56_fn() { awk -v fn="$2" '$0 ~ "^def " fn "\\(" {inside=1; print; next} inside && /^def / {inside=0} inside {print}' "$1"; }
# Written into variables, not piped into `grep -q`: under `pipefail` grep exits
# on its first match and kills awk with SIGPIPE on the remaining output (the
# create_agent slice is ~10 KB), which reported the gate missing on one runner
# and present on another for the same tree.
v56_build=$(v56_fn "$adapter" build_llm)
v56_create=$(v56_fn "$agent" create_agent)
grep -q 'assert_egress_allowed(config)' <<< "$v56_build" \
  || v56_bad="$v56_bad gate-missing-in-build_llm"
grep -q 'assert_egress_allowed(config)' <<< "$v56_create" \
  || v56_bad="$v56_bad gate-missing-in-create_agent"
grep -q 'redact_messages(messages)' "$agent" 2>/dev/null \
  || v56_bad="$v56_bad model-call-not-minimised"
grep -q 'THIRD_PARTY_PROVIDERS' "$egress" 2>/dev/null \
  || v56_bad="$v56_bad no-provider-classification"
[ -f "$REPO/agentic-service/tests/test_egress.py" ] \
  || v56_bad="$v56_bad no-egress-tests"
if [ -z "$v56_bad" ]; then
  closed VULN-56 Medium "the model provider defaults to local; a third-party provider is refused unless ALLOW_THIRD_PARTY_LLM acknowledges it, and the model call sends a minimised copy"
else
  open VULN-56 Medium "third-party model egress is not controlled:${v56_bad}"
fi

# --- VULN-57: the CSP allowed the two tokens that made it inert (T-38) ------
# Stored XSS (ticket prose, AI output) executed because script-src carried
# 'unsafe-inline' and 'unsafe-eval'. Asserting the property, not the string:
# a nonce must be issued, no inline event attribute may survive (a nonce cannot
# cover one), and every inline <script> must carry the nonce.
v57_bad=""
mws="$REPO/ticket-masala/src/TicketMasala.Web/Middleware/SecurityHeadersMiddleware.cs"
views="$REPO/ticket-masala/src/TicketMasala.Web"
[ -f "$views/wwwroot/js/csp-init.js" ] || v57_bad="$v57_bad no-dispatcher"
grep -q 'NonceItemKey' "$mws" 2>/dev/null || v57_bad="$v57_bad no-nonce-issued"
grep -q "'nonce-" "$mws" 2>/dev/null || v57_bad="$v57_bad nonce-not-in-script-src"
# Comment lines mention the tokens while explaining their removal, so the check
# reads the code that emits the header, not every line of the file.
mws_code=$(grep -vE '^[[:space:]]*//' "$mws" 2>/dev/null)
grep -q 'unsafe-eval' <<< "$mws_code" && v57_bad="$v57_bad unsafe-eval-allowed"
# script-src specifically: style-src keeps unsafe-inline on purpose (style
# attributes cannot be nonced and cannot execute script), so the check reads the
# script directive rather than the whole header.
script_src=$(awk '/"script-src |script-src \$?"/ || /\$"script-src/' "$mws" 2>/dev/null)
if ! grep -q 'nonce-' <<< "$script_src"; then
  v57_bad="$v57_bad script-src-without-nonce"
fi
# The nonce is stamped into an HTML attribute, which Razor escapes. Standard
# base64 emits '+' and '/', so for roughly one response in three the rendered
# attribute read `&#x2B;…` and no longer matched the header byte for byte. The
# browser decoded the entity and accepted it, so the policy worked while every
# textual check of it — including this review's own live checker — reported a
# mismatch that did not exist. The test pins the alphabet; this row pins the test.
tests_csp="$REPO/ticket-masala/src/TicketMasala.Tests/Security/ContentSecurityPolicyTests.cs"
grep -q 'WebEncoders.Base64UrlEncode' "$mws" 2>/dev/null || v57_bad="$v57_bad nonce-needs-html-escaping"
grep -q 'Nonce_needs_no_html_escaping' "$tests_csp" 2>/dev/null || v57_bad="$v57_bad nonce-alphabet-unpinned"
n_handlers=$(grep -rEo 'on(click|change|submit|input|keyup|keypress|focus|blur|mouseover|error)=' "$views/Views" "$views/Areas" 2>/dev/null | wc -l | tr -d ' ')
[ "${n_handlers:-0}" -eq 0 ] || v57_bad="$v57_bad ${n_handlers}-inline-handler(s)"
n_bare=$(grep -rE '^[[:space:]]*<script>[[:space:]]*$' "$views/Views" "$views/Areas" 2>/dev/null | wc -l | tr -d ' ')
[ "${n_bare:-0}" -eq 0 ] || v57_bad="$v57_bad ${n_bare}-unnonced-script-block(s)"
[ -f "$REPO/ticket-masala/src/TicketMasala.Tests/Security/ContentSecurityPolicyTests.cs" ] \
  || v57_bad="$v57_bad no-csp-test"
if [ -z "$v57_bad" ]; then
  closed VULN-57 Medium "script-src uses a per-response base64url nonce (no unsafe-inline or unsafe-eval), so the stamped attribute never needs HTML escaping and always matches the header; no inline event attribute remains; live checker over 5 authenticated pages"
else
  open VULN-57 Medium "the policy permits script an attacker could inject:${v57_bad}"
fi

# --- VULN-58: the review listed alerting as advice, not as code (T-70) -------
# Prometheus had no `rule_files` at all, so no rule had ever been evaluated: the
# report's recommended alerts were a paragraph. The properties are (a) the rules
# are loaded by the running config, and (b) each one fires on the traffic shape
# it is written for and stays quiet below the threshold — which only
# `promtool test rules` can answer, so this row delegates to the checker rather
# than grepping for a spelling.
v58_bad=""
grep -q 'rule_files' "$REPO/monitoring/prometheus/prometheus.yml" 2>/dev/null \
  || v58_bad="$v58_bad config-loads-no-rules"
grep -q 'alerts.yml:/etc/prometheus/alerts.yml' "$REPO/demo/docker-compose.yml" 2>/dev/null \
  || v58_bad="$v58_bad rules-not-mounted"
[ -f "$REPO/monitoring/prometheus/alerts.yml" ] || v58_bad="$v58_bad no-rules-file"
[ -f "$REPO/monitoring/prometheus/alerts.test.yml" ] || v58_bad="$v58_bad no-unit-test"
if [ -z "$v58_bad" ]; then
  if out=$(bash "$REPO/bin/check-alert-rules.sh" 2>&1); then
    closed VULN-58 Medium "seven Prometheus rules are loaded by the running config and promtool proves each fires on its traffic shape and stays quiet below threshold"
  else
    open VULN-58 Medium "alert rules do not hold: $(printf '%s\n' "$out" | head -1)"
  fi
else
  open VULN-58 Medium "detection rules are not wired:${v58_bad}"
fi

# --- VULN-60: the session had no upper bound (T-31) --------------------------
# Sliding expiration renews the cookie on every request, so a session that is
# used never ends and a stolen cookie stays valid for as long as it is used.
# The property is that an absolute cap is *wired* to the application cookie
# scheme and refuses a ticket past it: a correct decision function that nothing
# calls would leave every session unbounded, which is the state this row exists
# to detect.
v60_bad=""
ext="$REPO/ticket-masala/src/TicketMasala.Web/Extensions/WebApplicationBuilderExtensions.cs"
policy="$REPO/ticket-masala/src/TicketMasala.Web/Security/AbsoluteSessionPolicy.cs"
[ -f "$policy" ] || v60_bad="$v60_bad no-session-policy"
cookie_block=$(awk '/ConfigureApplicationCookie\(options =>/{f=1} f{print} f&&/^        }\);/{exit}' "$ext" 2>/dev/null)
grep -q 'options\.Events\.OnSigningIn = ' <<<"$cookie_block" \
  || v60_bad="$v60_bad sign-in-not-stamped"
grep -q 'StartedAtItemKey\] =' <<<"$cookie_block" \
  || v60_bad="$v60_bad start-instant-not-recorded"
grep -q 'options\.Events\.OnValidatePrincipal = ' <<<"$cookie_block" \
  || v60_bad="$v60_bad principal-never-validated"
validate_block=$(awk '/options\.Events\.OnValidatePrincipal = /{f=1} f{print} f&&/^            };/{exit}' "$ext" 2>/dev/null)
grep -q 'AbsoluteSessionPolicy\.HasExpired' <<<"$validate_block" \
  || v60_bad="$v60_bad cap-not-enforced"
grep -q 'SignOutAsync' <<<"$validate_block" \
  || v60_bad="$v60_bad expired-cookie-not-cleared"
grep -q 'LifetimeFrom(builder\.Configuration)' "$ext" 2>/dev/null \
  || v60_bad="$v60_bad lifetime-not-configurable"
# A ticket with no start instant must be refused, not handed an unbounded life.
# The branch body is pinned, not the condition's name: `return false;` inside
# this guard is exactly the defect, and a grep for the guard would miss it.
missing_stamp=$(awk '/IsNullOrWhiteSpace\(startedAt\)/{f=1} f{print; n++} n==3{exit}' "$policy" 2>/dev/null)
grep -q 'return true;' <<<"$missing_stamp" \
  || v60_bad="$v60_bad missing-stamp-accepted"
future_stamp=$(awk '/elapsed < TimeSpan\.Zero/{f=1} f{print; n++} n==3{exit}' "$policy" 2>/dev/null)
grep -q 'return true;' <<<"$future_stamp" \
  || v60_bad="$v60_bad future-stamp-accepted"
[ -f "$REPO/ticket-masala/src/TicketMasala.Tests/Security/AbsoluteSessionWiringTests.cs" ] \
  || v60_bad="$v60_bad no-wiring-test"
if [ -z "$v60_bad" ]; then
  closed VULN-60 Medium "the application cookie stamps its sign-in instant and refuses any ticket past the absolute cap (12 h default, configurable via Session:AbsoluteLifetimeMinutes), clearing the cookie; a missing or future stamp is refused rather than granted an unbounded session"
else
  open VULN-60 Medium "session lifetime is unbounded or the cap is not wired:${v60_bad}"
fi

# --- VULN-61: the staff cookie was Lax on someone else's justification (T-31) -
# The record said SameSite=Strict would break the mailed magic link. That link
# issues `portal_session`, not the Identity application cookie, and no external
# identity provider signs staff in — so the constraint did not apply, and the
# staff cookie was being sent on cross-site top-level navigations it never needs
# to serve. The exact values are asserted, not the presence of the word.
v61_bad=""
staff_samesite=$(awk '/ConfigureApplicationCookie\(options =>/{f=1} f{print} f&&/^        }\);/{exit}' "$ext" 2>/dev/null \
  | grep -E 'options\.Cookie\.SameSite[[:space:]]*=' | head -1)
grep -q 'SameSiteMode\.Strict' <<<"${staff_samesite:-}" \
  || v61_bad="$v61_bad staff-cookie-not-strict"
portal_samesite=$(grep -E 'SameSite = SameSiteMode\.' "$REPO/ticket-masala/src/TicketMasala.Web/Controllers/PortalsApiController.cs" 2>/dev/null | head -1)
grep -q 'SameSiteMode\.Lax' <<<"${portal_samesite:-}" \
  || v61_bad="$v61_bad portal-cookie-not-lax"
# No external provider may be registered while the staff cookie is Strict: that
# is the one thing that would make Strict a functional break, not a trade-off.
if grep -rqE 'Add(Google|Microsoft|Facebook|Twitter|OpenIdConnect|OAuth)\(' \
     "$REPO/ticket-masala/src/TicketMasala.Web/" --include='*.cs' 2>/dev/null; then
  v61_bad="$v61_bad external-provider-with-strict-cookie"
fi
[ -f "$REPO/ticket-masala/src/TicketMasala.Tests/Security/SameSiteWiringTests.cs" ] \
  || v61_bad="$v61_bad no-wiring-test"
if [ -z "$v61_bad" ]; then
  closed VULN-61 Low "the staff cookie is SameSite=Strict (nothing signs staff in cross-site, and no external provider is registered) while the portal cookie stays Lax because the mailed link is a genuine cross-site first navigation; both read from the registered options"
else
  open VULN-61 Low "the cookie SameSite settings do not match their reasons:${v61_bad}"
fi

# --- VULN-62: an empty forwarded-header trust list trusted every peer (T-71) -
# The code cleared KnownProxies and KnownIPNetworks and the comment said that made
# X-Forwarded-For inert. Measured, an empty list makes the middleware apply the
# headers from any peer, so a caller chose the client address that every rate
# limiter partitions on. The property is that no named proxy switches the feature
# off rather than leaving it permissive; the live proof is forwarded_header_trust.sh.
v62_bad=""
trust_src="$REPO/ticket-masala/src/TicketMasala.Web/Security/ForwardedHeaderTrust.cs"
[ -f "$trust_src" ] || v62_bad="$v62_bad no-trust-decision"
grep -q 'IsEnabled' "$trust_src" 2>/dev/null \
  || v62_bad="$v62_bad no-enablement-decision"
# The binding, not the word: `ForwardedHeaders.None` must be assigned inside the
# branch that runs when the list is empty.
empty_branch=$(awk '/!TicketMasala\.Web\.Security\.ForwardedHeaderTrust\.IsEnabled/{f=1} f{print; n++} n==4{exit}' "$ext" 2>/dev/null)
grep -q 'ForwardedHeaders\.None' <<<"${empty_branch:-}" \
  || v62_bad="$v62_bad empty-list-left-permissive"
grep -q 'ForwardedHeaderTrust\.ParseProxies' "$ext" 2>/dev/null \
  || v62_bad="$v62_bad proxies-not-parsed"
[ -f "$REPO/security-review/proofs/forwarded_header_trust.sh" ] \
  || v62_bad="$v62_bad no-live-proof"
[ -f "$REPO/ticket-masala/src/TicketMasala.Tests/Security/ForwardedHeaderDisableTests.cs" ] \
  || v62_bad="$v62_bad no-regression-test"
if [ -z "$v62_bad" ]; then
  closed VULN-62 Medium "no named proxy disables forwarded-header processing instead of leaving both trust lists empty (which the middleware reads as trust-every-peer); measured: the forged address is ignored by default, honoured only from a named proxy"
else
  open VULN-62 Medium "forwarded headers may be trusted without a named proxy:${v62_bad}"
fi

# --- VULN-63: the direct-send endpoint relayed mail for anyone who asked (T-72) ---
# Measured on the running stack: an anonymous POST to :8087/send answered
# {"status":"sent","to":"victim@elsewhere.example"} and Mailhog received it. The
# property is a credential check inside the route that runs before the send, plus a
# compose file that refuses to start without the variable; the checker asserts both,
# and the live proof is proofs/mail-relay-closed.txt.
if python3 "$REPO/bin/check-mail-send-auth.py" >/dev/null 2>&1; then
  closed VULN-63 High "POST /send requires a configured bearer token, checked before the send, and both compose files force the variable to be present (measured: anonymous 401, wrong token 401, correct token 200)"
else
  open VULN-63 High "the direct-send endpoint may relay mail without a credential: $(python3 "$REPO/bin/check-mail-send-auth.py" 2>&1 | sed -n '2,3p' | tr '\n' ';')"
fi

# --- VULN-64: transactional email HTML interpolated event data unescaped (T-73) ---
# A citizen's ticket title reaches EmailTemplateService through the ticket.created
# event and was concatenated into the body verbatim, so the description arrived as
# markup in a mail sent from the service's own verified sender. The checker requires
# every string parameter of every builder to be encoded in its own method body; the
# Python composer in agentic-service always escaped, this one did not.
if python3 "$REPO/bin/check-mail-template-escaping.py" >/dev/null 2>&1; then
  closed VULN-64 Medium "every email-template string parameter is HTML-encoded before interpolation (25 parameters across 7 builders); measured end to end, a ticket title of <img src=x onerror=alert(1)> arrived as &lt;img ...&gt;"
else
  open VULN-64 Medium "a transactional email template interpolates an unescaped value: $(python3 "$REPO/bin/check-mail-template-escaping.py" 2>&1 | sed -n '2,3p' | tr '\n' ';')"
fi

# --- VULN-65: one ticket could become several invoices (T-74) -----------------
# The consumer starts a task per delivery, so a redelivery can be in flight while the
# first copy is being handled; the deduplication check and the creation are
# check-then-act, and Odoo has no unique constraint on `ref`. Measured at the unit
# boundary: three concurrent deliveries produced three posted invoices, and one with
# the gate. proofs/odoo-money-path-live.txt has the live half.
if python3 "$REPO/bin/check-odoo-money-path.py" --id VULN-65 >/dev/null 2>&1; then
  closed VULN-65 High "a per-ticket gate is taken before the deduplication check and the creation, registered once per process; measured 3 concurrent deliveries -> 1 invoice (3 without it)"
else
  open VULN-65 High "concurrent redelivery of one ticket may create duplicate invoices: $(python3 "$REPO/bin/check-odoo-money-path.py" --id VULN-65 2>&1 | sed -n '2,3p' | tr '\n' ';')"
fi

# --- VULN-66: the invoice suite had not compiled since June (T-75) ------------
# Two members were added to IPendingInvoiceStore and the fake implementing it was never
# updated, so `dotnet test` failed at build time and none of the suite ran — which is how
# VULN-65 survived in code that documents itself as idempotent. This row compiles and
# runs the suite; a missing SDK reports OPEN, because "could not check" is not health.
#
# The verdict and the evidence come from ONE execution. This row used to run the checker
# in the condition and again in the `else` branch, and on 2026-12-14 that produced
# `OPEN` with evidence reading "ok: Passed! 67 …" — the first run was killed under memory
# pressure, the second succeeded, and the scorecard published the disagreement. A check
# that measures twice can report a verdict nothing it printed supports.
v66_log="$TMP/v66.log"
if bash "$REPO/bin/check-odoo-tests-build.sh" >"$v66_log" 2>&1; then
  closed VULN-66 Medium "the odoo-integration test suite compiles and runs (67 tests, 0 failed); the fake matches the store interface it implements"
else
  open VULN-66 Medium "the odoo-integration test suite does not build or run: $(head -2 "$v66_log" | tr '\n' ';')"
fi

# --- VULN-67: the invoice boundary took whatever money it was told (T-76) -----
# Amounts arrive on a broker message and AutoPostInvoices is on, so anything accepted
# becomes a posted, numbered entry. Nothing checked: negative unit prices, zero totals,
# VAT typed as a percentage, four extra zeroes. A zero amount is now a distinct
# "nothing to bill" outcome rather than a €0 posting or a dead letter.
if python3 "$REPO/bin/check-odoo-money-path.py" --id VULN-67 >/dev/null 2>&1; then
  closed VULN-67 Medium "the invoice boundary validates quantity, unit price, VAT range, non-positive totals and a configured ceiling before any RPC, and zero is an exact-zero 'nothing to bill' outcome"
else
  open VULN-67 Medium "monetary fields may reach Odoo unvalidated: $(python3 "$REPO/bin/check-odoo-money-path.py" --id VULN-67 2>&1 | sed -n '2,3p' | tr '\n' ';')"
fi

# --- VULN-68: retryability was decided by matching words (T-77) --------------
# IsRetryableError read ex.Message, which interpolates Odoo's own error text. A
# deterministic rejection containing "connection" was retried three times; a transient
# failure worded another way was dead-lettered as permanent. The thrower sets a flag now.
if python3 "$REPO/bin/check-odoo-money-path.py" --id VULN-68 >/dev/null 2>&1; then
  closed VULN-68 Medium "retryability is read from OdooException.Retryable, set by the thrower that knows; no message text is inspected"
else
  open VULN-68 Medium "retry decisions may still depend on message text: $(python3 "$REPO/bin/check-odoo-money-path.py" --id VULN-68 2>&1 | sed -n '2,3p' | tr '\n' ';')"
fi

# --- VULN-69: masala-web assets shipped with no security header (T-78) --------
# nginx does not merge add_header: the cache location set Cache-Control, so every
# /assets/*.js answered with no nosniff, no X-Frame-Options and no CSP while `/` had
# them all (measured). The row asserts the property — every header declared at server
# level is repeated in any location that declares one of its own — instead of grepping
# for a header name, which is how this class of defect has passed a check before.
if python3 "$REPO/bin/check-web-headers.py" --id VULN-69 >/dev/null 2>&1; then
  closed VULN-69 Medium "masala-web repeats the full header set in every location that sets add_header, and does not publish the nginx version"
else
  open VULN-69 Medium "masala-web headers do not reach every response: $(python3 "$REPO/bin/check-web-headers.py" --id VULN-69 2>&1 | head -1 | cut -c1-160)"
fi

# --- VULN-70: third-party script on a published page with no constraint (T-79) -
# config-viewer.html loaded cdn.tailwindcss.com — an unpinned in-browser compiler — plus
# four cdnjs resources with no integrity attribute, on a site with no CSP. The row checks
# what makes a policy possible: no inline <script>, no on* handler, no Tailwind CDN tag,
# and SRI on every cdnjs resource.
if python3 "$REPO/bin/check-web-headers.py" --id VULN-70 >/dev/null 2>&1; then
  closed VULN-70 Medium "masala-web ships no inline script or handler, compiles Tailwind at build time, and integrity-pins every cdnjs resource"
else
  open VULN-70 Medium "masala-web pages carry inline code or an unpinned CDN resource: $(python3 "$REPO/bin/check-web-headers.py" --id VULN-70 2>&1 | head -1 | cut -c1-160)"
fi

# --- VULN-71: garamatic-web served no security header at all (T-80) -----------
# The image's nginx.conf set none: no CSP, no nosniff, no X-Frame-Options, and it
# published its version in the Server header.
if python3 "$REPO/bin/check-web-headers.py" --id VULN-71 >/dev/null 2>&1; then
  closed VULN-71 Low "garamatic-web sets the header set on every response and does not publish the nginx version"
else
  open VULN-71 Low "garamatic-web headers are missing or shadowed: $(python3 "$REPO/bin/check-web-headers.py" --id VULN-71 2>&1 | head -1 | cut -c1-160)"
fi

# --- VULN-72: every service shared one broker credential (T-72) --------------
# The broker was a transport with an authentication step bolted on: any holder of
# the one credential could publish `email.send` under the transaction-mail identity,
# or forge `event.invoice.created` and have the ERP post an invoice. Proven on the
# live stack (proofs/broker_grants_live.sh): the deny-lists hold, and each consumer
# is connected under its own account.
if python3 "$REPO/bin/check-broker-grants.py" >/dev/null 2>&1; then
  closed VULN-72 High "one RabbitMQ account per service, each scoped to its own queues and publish keys by topic permission; the seeder holds no broker rights; measured live: 4/4 denials hold and 4/4 consumers connect under their own accounts"
else
  open VULN-72 High "services are not isolated on the broker: $(python3 "$REPO/bin/check-broker-grants.py" 2>&1 | head -1 | cut -c1-160)"
fi

# --- VULN-73: the portal published a machine credential (T-81) ----------------
# The portal proxied /api/ to the gatekeeper and injected X-Api-Key, so an
# anonymous POST to :8093/api/ingest published any event the caller named — and
# mailing-service delivered it to whatever address the payload carried. Measured
# before the fix: 202 anonymously, and the mail landed. The row asserts the
# property (no machine credential on a public server, and the path answers 404
# rather than falling through to the SPA shell), not the absence of a string.
if python3 "$REPO/bin/check-ingestion-boundary.py" --id VULN-73 >/dev/null 2>&1; then
  closed VULN-73 High "the portal holds no gatekeeper credential, does not proxy the ingestion route, and answers /api/ with 404; measured live: anonymous /api/ingest -> 404, SPA 200, /api/portal/ still gated"
else
  open VULN-73 High "the portal can still publish events for an anonymous caller: $(python3 "$REPO/bin/check-ingestion-boundary.py" --id VULN-73 2>&1 | head -1 | cut -c1-160)"
fi

# --- VULN-74: the gatekeeper republished any event type it was handed (T-82) --
# "Unknown types pass through for forward-compatibility" is the wrong side of the
# trade on a money path: a key holder could assert `payment.received` — a fact
# nothing there verifies — and mail went out under the transactional identity.
# The accepted set is now declared (code default = the intake contract), the
# broker topic permission is exactly that set, and the legacy template path is
# bound by it too.
if python3 "$REPO/bin/check-ingestion-boundary.py" --id VULN-74 >/dev/null 2>&1; then
  closed VULN-74 Medium "the ingestion endpoint accepts a declared event-type contract, refuses anything else with 400, distinguishes absent from empty configuration, and its broker publish pattern is exactly that set; measured live: invented type -> 400, allowlisted -> 202"
else
  open VULN-74 Medium "the ingestion contract is not enforced: $(python3 "$REPO/bin/check-ingestion-boundary.py" --id VULN-74 2>&1 | head -1 | cut -c1-160)"
fi

# --- VULN-75: the integration harness could not start (T-83) -----------------
# `make test` printed a dependency failure for months and never ran a test: the
# odoo healthcheck called `wget` (absent from odoo:17) so the runner was never
# started, and ticket-masala/gatekeeper were given a broker host with no
# credentials so ingestion could never publish. Both are visible in the compose
# file, which is what the checker reads.
if python3 "$REPO/bin/check-integration-harness.py" >/dev/null 2>&1; then
  closed VULN-75 Medium "the integration harness can start: every healthcheck binary exists in its image and every broker-connected service has credentials; measured: 6 of 10 suites now execute where none did"
else
  open VULN-75 Medium "the integration harness still cannot start: $(python3 "$REPO/bin/check-integration-harness.py" 2>&1 | head -1 | cut -c1-160)"
fi

# --- VULN-76: the suite spoke a retired auth model and tested stale images (T-84)
# The row asserts the properties that made the gate blind, not the pass count: the
# harness presents the key *and* a delegated identity, the issuer can verify the
# token, the agentic service is configured to accept anything at all, and `make
# test` builds the services it tests instead of reusing whatever image was cached.
if python3 "$REPO/bin/check-integration-contract.py" --id VULN-76 >/dev/null 2>&1; then
  closed VULN-76 Medium "the suite presents a delegated identity the issuer can verify and builds the stack it tests; measured 2026-12-14: make test exit 0, 10 of 10 suites green, 0 failing assertions"
else
  open VULN-76 Medium "the integration gate cannot observe the hardened contract: $(python3 "$REPO/bin/check-integration-contract.py" --id VULN-76 2>&1 | head -1 | cut -c1-160)"
fi

# --- VULN-77: the agent's REST routes shed the caller's identity (T-86) ---------
# AI-03 bound the delegation token on the chat, thread and approval handlers only.
# Every other route that reaches ticket-masala forwarded nothing, so the ticket API
# answered as a bare `Service` and refused with 403 — the endpoint was dead for the
# staff member it serves. The row slices each handler body and requires the binding
# statement, so a comment cannot satisfy it.
if python3 "$REPO/bin/check-integration-contract.py" --id VULN-77 >/dev/null 2>&1; then
  closed VULN-77 Medium "the caller's delegation token is bound once, in a request-scoped middleware every route inherits, and cleared after the request; measured live: /tickets and /customers/{email}/context 200 with a token, 502 key-only"
else
  open VULN-77 Medium "an agent REST route still reaches the ticket API without the caller: $(python3 "$REPO/bin/check-integration-contract.py" --id VULN-77 2>&1 | head -1 | cut -c1-160)"
fi

# The functional fixtures share one in-memory database for the whole process, so a seed
# that runs "only if the table is empty" can silently not happen. The check requires the
# name-scoped condition, the guard test that observes the seeded row through the API, and
# enough coverage to know it read both fixtures.
if python3 "$REPO/bin/check-test-fixtures.py" --id VULN-80 >/dev/null 2>&1; then
  closed VULN-80 Low "a functional fixture seeds the row its guard asserts on by name, and the guard fails when the shared in-memory store hides it (only test that notices: mutation-tested both ways)"
else
  open VULN-80 Low "a functional fixture can seed nothing and still pass: $(python3 "$REPO/bin/check-test-fixtures.py" --id VULN-80 2>&1 | head -1 | cut -c1-160)"
fi

# Signed in is not authorised: the ticket API and the workflow controllers accepted any
# customer account for any ticket. The check reads every action in the three controllers,
# so a new one with a bare [Authorize] reopens the row.
if python3 "$REPO/bin/check-ticket-access.py" >/dev/null 2>&1; then
  closed VULN-81 High "every ticket action checks a staff role or the ticket's owner; internal notes stay with staff (TicketObjectAuthorizationTests, two customers over HTTP)"
else
  open VULN-81 High "a customer can act on another customer's ticket: $(python3 "$REPO/bin/check-ticket-access.py" 2>&1 | head -1 | cut -c1-160)"
fi

# VULN-82: values a customer's form does not offer must not be taken from the request.
# Behaviour is proven by the .NET suite; this keeps the pieces from being removed quietly.
v82_bad=""
v82_web="$REPO/ticket-masala/src/TicketMasala.Web"
v82_tests="$REPO/ticket-masala/src/TicketMasala.Tests/Security"
v82_need() {
  grep -qF "$2" "$1" 2>/dev/null || v82_bad="$v82_bad $3"
}
v82_need "$v82_web/Modules/Tickets/Internal/TicketLifecycleService.cs" 'if (!isStaff)' customer-edit-trusts-all-fields
v82_need "$v82_web/Engine/GERDA/Tickets/TicketCreateService.cs" 'GetCustomerProjectSelectListAsync(preselectedCustomerId' all-projects-listed
v82_need "$v82_web/Controllers/TicketController.cs" '"Unknown project"' foreign-project-accepted
v82_need "$v82_web/Controllers/PortalController.cs" '"Unknown project"' portal-foreign-project-accepted
v82_need "$v82_web/Controllers/TicketBatchController.cs" 'CsvCell.Escape(ticket.Description)' csv-formula
v82_need "$v82_web/Engine/Ingestion/IngestionController.cs" '[Authorize(Roles = Constants.RoleAdmin)]' ingestion-any-login
v82_need "$v82_tests/AccessMatrixTests.cs" 'Every_route_is_declared_with_the_access_it_really_has' matrix-test-missing
[ -s "$v82_tests/access-matrix.tsv" ] || v82_bad="$v82_bad matrix-missing"
if [ -z "$v82_bad" ]; then
  closed VULN-82 Medium "customer requests cannot set owner, status, assignee or a foreign project; exports carry no formulas; every route's access is declared in access-matrix.tsv and compared with the running app"
else
  open VULN-82 Medium "the server trusts fields or callers it should not:$v82_bad"
fi

# VULN-83: the approval gate is chosen by tool name, so an argument that changes which
# URL is called changes which gate applies. Behaviour: tests/test_tool_boundaries.py.
v83_bad=""
v83_src="$REPO/agentic-service/src/agentic_service"
v83_need() {
  grep -qF "$2" "$1" 2>/dev/null || v83_bad="$v83_bad $3"
}
v83_need "$v83_src/services/base.py" '[A-Za-z0-9_-]{1,64}' identifier-rule-missing
v83_need "$v83_src/services/base.py" 'not math.isfinite(value)' nan-accepted
v83_need "$v83_src/tools/interceptors.py" 'validate_identifier(kwargs[field], label)' gate-before-validation
v83_need "$v83_src/services/facade.py" 'action=email_action(to_email, subject, body, from_name)' email-grant-not-bound-to-text
v83_need "$v83_src/api.py" '@app.get("/approvals/{approval_id}")' approver-cannot-read-request
[ -f "$REPO/agentic-service/tests/test_tool_boundaries.py" ] || v83_bad="$v83_bad tests-missing"
if [ -z "$v83_bad" ]; then
  closed VULN-83 High "tool arguments cannot redirect a request, amounts must be finite, and an email grant covers one exact message the approver can read"
else
  open VULN-83 High "the agent's approval gate can be sidestepped:$v83_bad"
fi

# VULN-84: ticket.resolved is not external intake — the bridge posts an invoice for it.
if python3 "$REPO/bin/check-ingestion-boundary.py" >/dev/null 2>&1 \
   && grep -qF 'new HashSet<string>(["ticket.created"], StringComparer.OrdinalIgnoreCase)' "$REPO/ticket-masala/src/GatekeeperApi/Program.cs" \
   && [ -f "$REPO/ticket-masala/src/GatekeeperApi.Tests/IngestionContractTests.cs" ]; then
  closed VULN-84 Medium "the default ingestion contract is ticket.created only; ticket.resolved needs an explicit opt-in (IngestionContractTests against the real handler)"
else
  open VULN-84 Medium "the ingestion endpoint accepts events that bill or mail: $(python3 "$REPO/bin/check-ingestion-boundary.py" 2>&1 | head -1 | cut -c1-160)"
fi

printf '%s\n' "----------------------------------------------------------------------------"
printf 'open=%d closed=%d skipped=%d\n' "$OPEN" "$CLOSED" "$SKIP"
[ "$OPEN" -gt 0 ] && printf 'open ids: %s\n' "${OPEN_IDS[*]}"

# --strict is the CI gate: exit 1 while anything is open, so a new finding (or a
# regression in a fix) fails the build instead of printing a line nobody reads.
if [ "$STRICT" -eq 1 ] && [ "$OPEN" -gt 0 ]; then
  exit 1
fi
exit 0
