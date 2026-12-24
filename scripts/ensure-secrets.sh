#!/usr/bin/env bash
# Generate and reconcile the credentials the stack requires into .env.
#
# Why this is a script and not a recipe: `make secrets` used to carry all of
# this inline, and it failed twice in ways only execution reveals.
#
#   1. A `#` comment inside a '\\'-continued recipe is handed to the shell, which
#      comments out the rest of the joined line and ends the command early
#      ("syntax error: unexpected end of file"). `make -n | sh -n` does not
#      catch it; the recipe has to actually run.
#   2. The all-or-nothing guard ("if .env already has RABBITMQ_PASSWORD, do
#      nothing") never repaired a *partially* initialised .env. When an existing
#      .env predated a newly required variable — METRICS_TOKEN — the target
#      printed "already holds generated credentials" and left compose unable to
#      start (${METRICS_TOKEN:?METRICS_TOKEN must be set}).
#
# So the contract here is: after this runs, .env holds every required variable
# with a non-empty value, no matter what state it started in, and
# .secrets/metrics_token agrees with .env.
#
# Idempotent: existing values are never rewritten (rotating a live credential
# must be deliberate), only missing ones are generated.
#
# Usage: scripts/ensure-secrets.sh [--quiet]
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

ENV_FILE=".env"
SECRETS_DIR=".secrets"
TOKEN_FILE="$SECRETS_DIR/metrics_token"
QUIET=0
[ "${1:-}" = "--quiet" ] && QUIET=1

say() { [ "$QUIET" -eq 1 ] || printf '%s\n' "$*"; }
gen() { openssl rand -hex "$1"; }

# name:generator:length — mirrors what docker compose refuses to start without.
# Keep this list in sync with the ':?' references in the compose files;
# bin/setup-check.py fails if it drifts.
#
# No comments inside REQUIRED: it is parsed with `IFS=: read`, which does not
# skip `#` lines — a comment there became a credential named "# One broker
# account ..." and was written into .env as one.
#
# One broker account per service (fixed username, generated password) so the
# broker is an authorisation boundary; the grants are in
# demo/rabbitmq/init-permissions.sh.
REQUIRED="
RABBITMQ_USER:fixed:garamatic
RABBITMQ_PASSWORD:hex:24
RABBITMQ_TICKETMASALA_PASSWORD:hex:24
RABBITMQ_GATEKEEPER_PASSWORD:hex:24
RABBITMQ_MAILING_PASSWORD:hex:24
RABBITMQ_ODOO_PASSWORD:hex:24
RABBITMQ_AGENTIC_PASSWORD:hex:24
RABBITMQ_HEARTBEAT_PASSWORD:hex:24
RABBITMQ_SEEDER_PASSWORD:hex:24
POSTGRES_PASSWORD:hex:24
ODOO_ADMIN_USER:fixed:admin
ODOO_ADMIN_PASSWORD:hex:24
ODOO_MASTER_PASSWORD:hex:24
GRAFANA_ADMIN_PASSWORD:hex:24
GATEKEEPER_API_KEY:hex:24
PORTAL_SECRET:hex:24
PORTAL_SESSION_KEY:hex:32
AGENTIC_API_KEY:hex:24
ODOO_BRIDGE_API_KEY:hex:24
AGENTIC_DELEGATION_KEY:hex:32
METRICS_TOKEN:hex:24
MAILING_SEND_TOKEN:hex:24
LLAMA_API_KEY:hex:24
MASALA_SEEDED_ADMIN_PASSWORD:policy:0
MASALA_SEEDED_EMPLOYEE_PASSWORD:policy:0
MASALA_SEEDED_CUSTOMER_PASSWORD:policy:0
"

value_for() {
  case "$1" in
    fixed) printf '%s' "$2" ;;
    hex)   gen "$2" ;;
    policy)
      # Must satisfy ASP.NET Identity's policy, not a generic strength rule:
      # a rejected password silently seeds zero users.
      ./scripts/seeded-password.sh
      ;;
    *) echo "internal error: unknown generator '$1'" >&2; return 1 ;;
  esac
}

current() { grep -m1 "^$1=" "$ENV_FILE" 2>/dev/null | cut -d= -f2- || true; }

touch "$ENV_FILE"
added=0
kept=0

while IFS=: read -r name kind len; do
  [ -z "$name" ] && continue
  if [ -n "$(current "$name")" ]; then
    kept=$((kept + 1))
    continue
  fi
  printf '%s=%s\n' "$name" "$(value_for "$kind" "$len")" >> "$ENV_FILE"
  added=$((added + 1))
done <<EOF
$(printf '%s\n' "$REQUIRED" | sed '/^$/d')
EOF

mkdir -p "$SECRETS_DIR"
# .env is the source of truth; the token file is a projection of it, so a stale
# file cannot outlive the value Prometheus is meant to present.
umask 077
current METRICS_TOKEN > "$TOKEN_FILE"
chmod 600 "$TOKEN_FILE"

if [ "$added" -gt 0 ]; then
  say "🔑 Added $added generated credential(s) to $ENV_FILE ($kept already present)"
else
  say "🔑 $ENV_FILE already complete ($kept credential(s))"
fi
say "🔑 Wrote $TOKEN_FILE (Prometheus scrape credential)"
