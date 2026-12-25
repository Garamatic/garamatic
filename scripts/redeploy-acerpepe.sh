#!/usr/bin/env bash
# Redeploy the core Garamatic stack on acerpepe.
#
# Run on the server (the checkout lives at ~/apps/garamatic/current):
#     ~/apps/garamatic/current/scripts/redeploy-acerpepe.sh
#
# It fast-forwards main, updates submodules, rebuilds/starts the core services
# with the server-local override, re-applies the RabbitMQ grants and reloads
# Caddy. Data stays in the named volumes; there is no `down` or `-v` here.
#
# The shared home-deploy hook (register-project / post-receive) cannot deploy
# this repository: it has no root compose file, classifies as static, and does
# not initialize submodules or provide the required .env secrets.
set -euo pipefail

APP_DIR="${GARAMATIC_DEPLOY_DIR:-$HOME/apps/garamatic}"
CURRENT="$APP_DIR/current"
OVERRIDE="$APP_DIR/compose.override.yml"
CADDYFILE="$CURRENT/Caddyfile"
SERVICES=(
  showcase rabbitmq mailhog ticket-masala gatekeeper-api
  mailing-service portal garamatic-web masala-web
)

log() { printf '[redeploy] %s\n' "$*"; }
die() { printf '[redeploy] ERROR: %s\n' "$*" >&2; exit 1; }

[ -d "$CURRENT/.git" ] || die "no checkout at $CURRENT"
[ -f "$OVERRIDE" ] || die "missing server override $OVERRIDE"
cd "$CURRENT"

# The submodules use https GitHub URLs; the server authenticates over SSH.
export GIT_SSH_COMMAND="${GIT_SSH_COMMAND:-ssh -o BatchMode=yes}"
export GIT_CONFIG_COUNT=1
export GIT_CONFIG_KEY_0='url.git@github.com:.insteadOf'
export GIT_CONFIG_VALUE_0='https://github.com/'

log "fast-forwarding main from origin"
git fetch --quiet origin main
git merge --ff-only FETCH_HEAD

log "updating submodules"
git submodule sync --recursive >/dev/null
git submodule update --init --recursive --quiet

if [ ! -s .env ]; then
  log "generating .env credentials"
  ./scripts/ensure-secrets.sh --quiet
fi
chmod 600 .env
[ -d .secrets ] && chmod 700 .secrets

COMPOSE=(
  docker compose
  -f demo/docker-compose.yml
  -f demo/docker-compose.prod.yml
  -f "$OVERRIDE"
  --project-name garamatic
  --env-file .env
)

log "validating compose configuration"
"${COMPOSE[@]}" config -q

log "building images"
"${COMPOSE[@]}" build "${SERVICES[@]}"

log "starting: ${SERVICES[*]}"
# Separate from build so --force-recreate is honored; this also reloads
# pulled bind-mounted tenant config changes.
"${COMPOSE[@]}" up -d --force-recreate "${SERVICES[@]}"

wait_running() {
  local name="$1" tries="${2:-60}" status i
  for i in $(seq 1 "$tries"); do
    status=$(docker inspect "$name" --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' 2>/dev/null || echo missing)
    if [ "$status" = healthy ] || [ "$status" = running ]; then
      log "$name: $status"
      return 0
    fi
    sleep 2
  done
  docker ps -a --format '{{.Names}}\t{{.Status}}' | grep garamatic || true
  die "$name did not become healthy (last: ${status:-missing})"
}

wait_running garamatic_demo_rabbitmq 60

# Idempotent: recreates the per-service broker accounts if RabbitMQ was reset.
log "applying RabbitMQ grants"
timeout 60 docker exec garamatic_demo_rabbitmq \
  /etc/rabbitmq/init-permissions.sh >/dev/null

wait_running garamatic_demo_ticket_masala 90
wait_running garamatic_demo_gatekeeper 60
wait_running garamatic_demo_mailing 60
wait_running garamatic_demo_portal 60

if [ -f "$CADDYFILE" ]; then
  log "reloading Caddy"
  caddy validate --config "$HOME/Caddyfile" >/dev/null
  systemctl --user reload caddy
fi

log "done: https://acerpepe.bonobo-fort.ts.net:8082 (ticket-masala), :8083 (portal)"
