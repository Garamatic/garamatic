#!/usr/bin/env bash
# Create one RabbitMQ account per service and grant it only what it uses.
#
# Why: every service used one shared credential, so the broker was a
# transport with an authentication step bolted on — the holder of that
# credential could publish `email.send` under the transaction-mail identity,
# or forge `event.invoice.created` and make the ERP post an invoice. The
# grants below turn the broker into an authorisation boundary.
#
# Run inside the broker container after the server is up. Idempotent: users are
# created or their password reset, then permissions are replaced.
#
# Shape of a grant, per service:
#   configure  which resources it may declare (exchanges, its own queues)
#   write      which exchanges it may publish to
#   read       which queues it may consume from
#   topic      routing keys it may publish per exchange (RabbitMQ allows this
#              only on topic exchanges; without it `write` would allow any key)
#
# The table is the single source of truth: bin/check-broker-grants.py reads this
# file and fails if the compose file hands a service a credential that is not
# defined here, or if a service is given the operator account.
set -euo pipefail

VHOST="/"
ADMIN_USER="${RABBITMQ_USER:?RABBITMQ_USER must be set}"

say() { printf 'rabbitmq-init: %s\n' "$*"; }

# add-or-change, with no parsing in between: a `list_users` check is one more
# thing that can disagree with reality, and under `set -e` it aborted the script
# halfway through (one account created, the rest never granted).
ensure_user() {
  local user="$1" pass="$2"
  [ -n "$pass" ] || { echo "rabbitmq-init: no password for $user" >&2; exit 1; }
  if rabbitmqctl -q add_user "$user" "$pass" >/dev/null 2>&1; then
    return 0
  fi
  rabbitmqctl -q change_password "$user" "$pass" >/dev/null
}

# Delimiter is ';' — patterns use '|' for alternation, and a '|' delimiter
# silently truncated them ("missing )" from rabbitmqctl).
#
# service; username; password env; configure; write; read
# Binding a queue is a *write* to that queue, so `write` carries the service's
# own queue names as well as the exchanges it publishes to. Publish authority is
# still pinned by TOPICS below — a service cannot publish a routing key it was
# not granted, whatever queues it may bind.
# RabbitMQ checks all three patterns for the operations this stack performs:
#   declaring/consuming queue  -> configure on the queue, read on the queue
#   binding a queue to exchange -> write on the queue, read on the exchange
#   publishing                  -> write on the exchange (+ TOPICS pattern)
# So each service's own queues appear in configure and write, and the exchanges
# it binds to appear in read. Publish authority stays pinned by TOPICS below.
GRANTS=(
  "ticket-masala;ticket-masala;RABBITMQ_TICKETMASALA_PASSWORD;^(event_exchange|ticketmasala\..*)$;^(event_exchange|ticketmasala\..*)$;^(ticketmasala\..*|event_exchange)$"
  "gatekeeper-api;gatekeeper;RABBITMQ_GATEKEEPER_PASSWORD;^event_exchange$;^event_exchange$;^none-allowed$"
  "mailing-service;mailing;RABBITMQ_MAILING_PASSWORD;^(event_exchange(\..*)?|mailing\..*)$;^(event_exchange|event_exchange\.dlx|mailing\..*)$;^(mailing\..*|event_exchange|event_exchange\.dlx)$"
  "odoo-integration;odoo-bridge;RABBITMQ_ODOO_PASSWORD;^(event_exchange(\..*)?|odoo-bridge\.?.*|retry-.*)$;^(event_exchange|event_exchange\.dlx|event_exchange\.retry.*|odoo-bridge\.?.*|retry-.*)$;^(odoo-bridge\.?.*|retry-.*|event_exchange|event_exchange\.dlx|event_exchange\.retry.*)$"
  "agentic;agentic;RABBITMQ_AGENTIC_PASSWORD;^(event_exchange(\..*)?|agentic_consumer\.?.*|retry-.*)$;^(event_exchange|event_exchange\.dlx|agentic_consumer\.?.*|retry-.*)$;^(agentic_consumer\.?.*|retry-.*|event_exchange|event_exchange\.dlx|event_exchange\.retry.*)$"
  "heartbeat;heartbeat;RABBITMQ_HEARTBEAT_PASSWORD;^(heartbeat|amq\.gen.*)$;^(heartbeat|amq\.gen.*)$;^(amq\.gen.*|heartbeat)$"
)

# Topic permissions: user; exchange; pattern. Restricts *publish* keys, which
# `write` on its own cannot do. Derived from the publish call sites:
#   gatekeeper  -> $"event.{eventType}" for the types in Gatekeeper:AllowedEventTypes
#   ticket-masala -> event.ticket.* (DomainEventContractMapper)
#   odoo-integration -> invoice/payment events it emits after posting
#   agentic -> email.send plus the events it re-publishes on retry
#
# The gatekeeper row is the *exact* alternation of demo/docker-compose.yml's
# Gatekeeper__AllowedEventTypes (sorted). It used to be
# `^event\.(ticket|invoice|payment)\..*$`, which let one account publish any
# key in three namespaces — the "ingest says ticket, broker says anything"
# gap. bin/check-broker-grants.py compares this pattern with the compose
# allow-list and fails if either drifts.
TOPICS=(
  "gatekeeper;event_exchange;^event\.(email\.send|invoice\.create_requested|invoice\.created|invoice\.overdue|payment\.received|ticket\.assigned|ticket\.created|ticket\.resolved|user\.created)$"
  "ticket-masala;event_exchange;^event\.(ticket|email)\..*$"
  "ticket-masala;ticketmasala.ticket.created.retry.exchange;^ticket\.created\.retry.*$"
  "odoo-bridge;event_exchange;^event\.(invoice|payment)\..*$"
  "agentic;event_exchange;^(email\.send|event\.email\.send|event\.(ticket|invoice|payment)\..*)$"
  "agentic;event_exchange.dlx;.*"
  "mailing;event_exchange;^(email\.send|event\.email\.send|event\.(ticket|invoice|payment)\.(created|assigned|resolved|overdue)|event\.user\.created)$"
  "mailing;event_exchange.dlx;.*"
  "heartbeat;heartbeat;.*"
)

say "waiting for the broker"
for _ in $(seq 1 60); do
  rabbitmqctl -q await_startup >/dev/null 2>&1 && break
  sleep 1
done

if ! rabbitmqctl -q await_startup >/dev/null 2>&1; then
  say "broker did not report ready; continuing anyway — permissions are applied by the caller"
fi

for row in "${GRANTS[@]}"; do
  IFS=';' read -r _service user pw_env configure write read <<<"$row"
  pass="${!pw_env:-}"
  ensure_user "$user" "$pass"
  rabbitmqctl -q set_permissions -p "$VHOST" "$user" "$configure" "$write" "$read" >/dev/null
  say "granted ${user}: configure=${configure} write=${write} read=${read}"
done

for row in "${TOPICS[@]}"; do
  IFS=';' read -r user exchange pattern <<<"$row"
  # `set_topic_permissions user exchange WRITE READ` — both patterns are
  # required; passing only the publish pattern fails with "not enough
  # arguments", which the first version swallowed into a WARNING.
  rabbitmqctl -q set_topic_permissions -p "$VHOST" "$user" "$exchange" "$pattern" '.*' >/dev/null 2>&1 ||
    say "WARNING: could not set topic permission for ${user} on ${exchange}"
done

# The seeder only prints the management URL; it needs no AMQP access at all, so
# it gets an account that can read statistics and touch nothing.
if [ -n "${RABBITMQ_SEEDER_PASSWORD:-}" ]; then
  ensure_user seeder "$RABBITMQ_SEEDER_PASSWORD"
  rabbitmqctl -q set_user_tags seeder monitoring >/dev/null
  rabbitmqctl -q set_permissions -p "$VHOST" seeder '^none-allowed$' '^none-allowed$' '^none-allowed$' >/dev/null
  say "granted seeder: monitoring tag, no vhost permissions"
fi

say "done; ${#GRANTS[@]} service accounts"
