#!/usr/bin/env bash
# Refuse to publish a stack that runs with ASPNETCORE_ENVIRONMENT=Development.
#
# Why this exists: the Cloudflare tunnel in docker-compose.tunnel.yml exposes
# ticket-masala on a public hostname. Development adds the developer exception
# page, so a 500 that is not filtered upstream returns a stack trace — type names,
# method names and file paths — to whoever caused it (VULN-32). Development was
# also the environment in which the global authorization fallback policy was
# skipped, which is what made /api/v1/work-containers anonymously readable and
# writable (VULN-31).
#
# A local, loopback-only demo may run in Development; anything reachable from the
# internet may not. This check is the gate on that difference.
#
# Usage: scripts/tunnel-preflight.sh [container-name]
# Exit:  0 if safe to expose, 1 if not, 2 if the stack is not running.
set -uo pipefail

CONTAINER="${1:-garamatic_demo_ticket_masala}"

if ! docker inspect "$CONTAINER" >/dev/null 2>&1; then
    echo "❌ $CONTAINER is not running — bring the stack up first (make up)."
    exit 2
fi

RUNNING_ENV=$(docker inspect "$CONTAINER" \
    --format '{{range .Config.Env}}{{println .}}{{end}}' 2>/dev/null \
    | grep '^ASPNETCORE_ENVIRONMENT=' | cut -d= -f2)

if [ "$RUNNING_ENV" = "Development" ]; then
    cat >&2 <<'MSG'
❌ Refusing to expose a stack running with ASPNETCORE_ENVIRONMENT=Development.

   Development enables the developer exception page, so an unfiltered 500 returns
   a stack trace (type names, method names, file paths) to the caller — VULN-32.
   It also used to disable the global authorization fallback policy, which is how
   /api/v1/work-containers became anonymously readable and writable — VULN-31.

   Run the exposed stack with Staging instead:

       ASPNETCORE_ENVIRONMENT=Staging make up
       make tunnel-up

MSG
    exit 1
fi

echo "✅ Environment: ${RUNNING_ENV:-unset} — safe to expose."
exit 0
