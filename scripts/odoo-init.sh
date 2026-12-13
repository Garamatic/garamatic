#!/usr/bin/env bash
# ═══════════════════════════════════════════════════════════════════════════
# Odoo Auto-Init — Initialize the database on first run + seed demo data
# ═══════════════════════════════════════════════════════════════════════════
set -e

# Odoo's env carries PASSWORD (the DB password) from compose; refuse to start
# with an empty value rather than falling back to a known default.
: "${PASSWORD:?PASSWORD (database password) must be set}"

# ── Database manager hardening (VULN-28) ───────────────────────────────────
# The stock odoo:17.0 image ships `; admin_passwd = admin` — commented out, so
# Odoo's default master password applies. With that default, the unauthenticated
# controllers in web/controllers/database.py do this:
#
#     insecure = verify_admin_password('admin')     # True while still default
#     if insecure and master_pwd:
#         change_admin_password('admin', master_pwd) # <- caller's value wins
#     check_super(master_pwd)                        # ...and then passes
#
# So the *first* password anyone posts to /web/database/backup, /drop or
# /restore both sets and satisfies the check: an unauthenticated caller gets a
# full SQL dump, or drops the ERP database outright. Pin the master password,
# stop advertising database names, and bind the instance to its one database.
: "${ODOO_MASTER_PASSWORD:?ODOO_MASTER_PASSWORD must be set}"
ODOO_CONF=/etc/odoo/odoo.conf
if grep -qE '^;?[[:space:]]*admin_passwd' "$ODOO_CONF"; then
  sed -i -E "s|^;?[[:space:]]*admin_passwd.*|admin_passwd = ${ODOO_MASTER_PASSWORD}|" "$ODOO_CONF"
else
  echo "admin_passwd = ${ODOO_MASTER_PASSWORD}" >> "$ODOO_CONF"
fi
grep -qE '^list_db' "$ODOO_CONF" || echo "list_db = False" >> "$ODOO_CONF"
grep -qE '^dbfilter' "$ODOO_CONF" || echo "dbfilter = ^odoo$" >> "$ODOO_CONF"
echo "Pinned Odoo master password and disabled database listing."

cleanup() {
  echo "Received signal, shutting down Odoo..."
  kill $ODOO_PID 2>/dev/null || true
  wait $ODOO_PID 2>/dev/null || true
  exit 0
}
trap cleanup SIGTERM SIGINT

# Wait for PostgreSQL
until pg_isready -h odoo-db -U odoo; do
  echo "Waiting for PostgreSQL..."
  sleep 2
done

# Check if the database exists
if psql -h odoo-db -U odoo -d odoo -c "SELECT 1 FROM ir_module_module WHERE name='base'" 2>/dev/null | grep -q 1; then
  echo "Odoo database already initialized."
else
  echo "Initializing Odoo database..."
  # Install base + account modules (account is required for invoicing)
  odoo -i base,account -d odoo \
    --db_host=odoo-db \
    --db_user=odoo \
    --db_password="${PASSWORD}" \
    --stop-after-init \
    --no-http
  echo "Odoo database initialized."
fi

# Start Odoo in background
echo "Starting Odoo..."
odoo --db_host=odoo-db --db_user=odoo --db_password="${PASSWORD}" &
ODOO_PID=$!

# Wait for Odoo to be ready
for i in $(seq 1 60); do
  if curl -sf http://localhost:8069/web > /dev/null 2>&1; then
    echo "Odoo is ready"
    break
  fi
  sleep 2
done

# Seed Odoo with demo data
if [ -f "/odoo-seed.py" ]; then
  echo "Seeding Odoo with demo data..."
  python3 /odoo-seed.py || echo "Odoo seeding failed (non-critical)"
fi

# Keep running until Odoo exits
wait $ODOO_PID
