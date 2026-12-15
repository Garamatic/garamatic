# ═══════════════════════════════════════════════════════════════════════════
# Garamatic Meta-Repo — Makefile
# ═══════════════════════════════════════════════════════════════════════════
# Common commands for managing the entire microservices ecosystem.
#
# Usage:
#   make setup     # Initialize submodules and env
#   make up        # Start the demo stack
#   make down      # Stop the demo stack
#   make test      # Run integration tests
#   make update    # Pull latest from all submodules
#   make pull      # Pull root repo and submodules
#   make push      # Push root repo and submodule commits
#   make status    # Show current submodule commits
# ═══════════════════════════════════════════════════════════════════════════

.PHONY: setup secrets up down test update pull push sync status logs lint

# ─── Load .env ─────────────────────────────────────────────────────────────
ifneq (,$(wildcard .env))
    include .env
    export
endif

# ─── Setup ─────────────────────────────────────────────────────────────────
setup: secrets
	@echo "📦 Initializing submodules..."
	git submodule update --init --recursive
	@echo "✅ Setup complete. Run 'make up' to start the stack."

# Generate random credentials into .env. Compose requires these to be present:
# no service falls back to a known default any more (see security-review VULN-07).
#
# The logic lives in scripts/ensure-secrets.sh, not in a recipe, for two
# reasons that only execution reveals:
#   - a '#' comment inside a '\'-continued recipe is handed to the shell, which
#     comments out the rest of the joined line and kills the command with
#     'syntax error: unexpected end of file';
#   - an all-or-nothing guard never repaired a partially initialised .env, so a
#     newly required variable (METRICS_TOKEN) was missing while the target
#     reported success and compose refused to start.
# bin/setup-check.py exercises both paths.
secrets:
	@./scripts/ensure-secrets.sh

# ─── Docker Compose (Demo Environment) ─────────────────────────────────────
COMPOSE_FILE := demo/docker-compose.yml
COMPOSE_TUNNEL := docker-compose.tunnel.yml
MONITOR_SERVICES := prometheus loki promtail tempo cadvisor grafana health-dashboard
TENANT ?= desgoffe
export TENANT_CONFIG = $(CURDIR)/demo/config

up:
	@echo "🚀 Starting Garamatic stack (tenant: $(TENANT))..."
	TENANT=$(TENANT) TENANT_CONFIG=$(TENANT_CONFIG) docker compose -f $(COMPOSE_FILE) --env-file .env up --build -d
	@echo ""
	@echo "   Services:"
	@echo "   • Showcase        → http://localhost:8092"
	@echo "   • Ticket Masala   → http://localhost:8085"
	@echo "   • Gatekeeper      → http://localhost:8086"
	@echo "   • Mailing Service → http://localhost:8087"
	@echo "   • Agentic API     → http://localhost:3001"
	@echo "   • Odoo Bridge     → http://localhost:8089/health"
	@echo "   • Garamatic Web   → http://localhost:8090"
	@echo "   • Masala Web      → http://localhost:8091"
	@echo "   • Portal (Desgoffe) → http://localhost:8093"
	@echo "   • Odoo ERP        → http://localhost:8069  (127.0.0.1 only; $(or $(ODOO_ADMIN_USER),admin) / password in .env as ODOO_ADMIN_PASSWORD)"
	@echo "   • LLama.cpp LLM   → internal only (not published to the host)"
	@echo "   • RabbitMQ Mgmt   → http://localhost:15672  (127.0.0.1 only; $$RABBITMQ_USER)"
	@echo "   • Mailhog UI      → http://localhost:8025  (127.0.0.1 only)"
	@echo ""
	@echo "   Observability:"
	@echo "   • Grafana Dashboard    → http://localhost:3000  (127.0.0.1 only)"
	@echo "   • Prometheus Metrics   → http://localhost:9090"
	@echo "   • Loki Logs            → http://localhost:3100"
	@echo "   • Tempo Traces         → http://localhost:3200"
	@echo "   • cAdvisor Containers  → http://localhost:8094"
	@echo "   • Health Dashboard     → http://localhost:3003"
	@echo ""
	@echo "   💡 Run 'make pull-model' to download the local LLM"

down:
	@echo "🛑 Stopping Garamatic stack..."
	docker compose --env-file .env -f $(COMPOSE_FILE) down -v

pull-model:
	@echo "📥 Models are bundled locally in ./models/"
	@echo "   Current model: qwen3.5-2b-q4_k_m.gguf (1.9GB)"
	@echo "✅ LLama.cpp server loads the model at startup. No manual pull needed."

dev:
	@echo "🚀 Starting Garamatic stack (attached, tenant: $(TENANT))..."
	TENANT=$(TENANT) TENANT_CONFIG=$(TENANT_CONFIG) docker compose --env-file .env -f $(COMPOSE_FILE) up --build

rebuild:
	@echo "🔨 Rebuilding ticket-masala image (no cache)..."
	TENANT=$(TENANT) TENANT_CONFIG=$(TENANT_CONFIG) docker compose --env-file .env -f $(COMPOSE_FILE) build --no-cache ticket-masala
	@echo "✅ Rebuild complete. Run 'make up' to start."

logs:
	docker compose --env-file .env -f $(COMPOSE_FILE) logs -f

# ─── Testing ───────────────────────────────────────────────────────────────
test:
	@echo "🧪 Running integration tests..."
	@mkdir -p integration-tests/docker/test-results integration-tests/docker/test-logs
	@# Build every service under test, not just the runner. This recipe built
	@# only `test-runner` and then ran `up`, so the suite exercised whatever
	@# images happened to be cached: a fix in a service could not be observed by
	@# the tests meant to verify it, and nothing said so (VULN-76).
	docker compose --env-file .env -f integration-tests/docker/docker-compose.test.yml build
	@# The runner is non-root; bind mounts arrive root-owned (virtiofs/colima,
	# and fresh dirs on Linux), so hand the two writable paths to its uid first.
	@docker compose --env-file .env -f integration-tests/docker/docker-compose.test.yml run --rm \
		--no-deps --user 0:0 --entrypoint sh test-runner \
		-c 'chown -R 1000:1000 /test-results /test-logs'
	docker compose --env-file .env -f integration-tests/docker/docker-compose.test.yml up \
		--abort-on-container-exit

test-local:
	@echo "🧪 Running integration tests against local services..."
	cd integration-tests && npm test

# ─── Submodule Management ──────────────────────────────────────────────────
update:
	@echo "⬆️  Updating all submodules to latest remote..."
	git submodule update --remote
	@echo ""
	@echo "⚠️  Review changes before committing!"

pull:
	@echo "⬇️  Pulling root repo and submodules..."
	@scripts/pull.sh

push:
	@echo "⬆️  Pushing root repo and submodule commits..."
	@scripts/push.sh

sync: pull push
	@echo "✅ Repo and submodules synced."

status:
	@echo "📊 Submodule status:"
	@git submodule status

bump:
	@echo "🔖 Bumping all submodules to latest and committing..."
	git submodule update --remote
	git add -A
	git commit -m "bump: update all submodules to latest" || echo "No changes to commit"

# ─── Development ───────────────────────────────────────────────────────────
pre-commit-install:
	@echo "🔧 Installing pre-commit..."
	@uv tool install pre-commit 2>/dev/null || true
	@pre-commit install
	@echo "✅ Pre-commit hooks installed. Run 'pre-commit run --all-files' to test."

lint:
	@echo "🔍 Running code quality checks across services..."
	@echo "   Python (agentic-service)..."
	@uv run --directory agentic-service ruff check .
	@echo "   Node.js (masala-web)..."
	@cd masala-web && npm run lint
	@echo "✅ Lint checks complete."

# ─── Monitoring ────────────────────────────────────────────────────────────
monitor-up:
	@echo "📊 Starting observability stack (Prometheus + Loki + Tempo + Grafana)..."
	docker compose --env-file .env -f $(COMPOSE_FILE) up -d $(MONITOR_SERVICES)
	@echo ""
	@echo "   Observability Services:"
	@echo "   • Grafana Dashboard    → http://localhost:3000  (127.0.0.1 only)"
	@echo "   • Prometheus Metrics   → http://localhost:9090"
	@echo "   • Loki Logs            → http://localhost:3100"
	@echo "   • Tempo Traces         → http://localhost:3200"
	@echo "   • cAdvisor Containers  → http://localhost:8094"
	@echo "   • Health Dashboard     → http://localhost:3003"
	@echo ""
	@echo "   💡 Dashboards: Garamatic — Observability, Logs, Traces"
	@echo "   💡 Default login: admin / password in .env as GRAFANA_ADMIN_PASSWORD"

monitor-down:
	@echo "🛑 Stopping monitoring stack..."
	docker compose --env-file .env -f $(COMPOSE_FILE) stop $(MONITOR_SERVICES)
	docker compose --env-file .env -f $(COMPOSE_FILE) rm -f $(MONITOR_SERVICES)

monitor-logs:
	docker compose --env-file .env -f $(COMPOSE_FILE) logs -f $(MONITOR_SERVICES)

# ─── Cloudflare Tunnel ───────────────────────────────────────────────────
# Exposes the demo stack via a locally managed Cloudflare Tunnel.
# Routes are configured in cloudflared/config.yml (local file).
# Dashboard modifications are not possible for this tunnel.
#
# First time setup:
#   1. Install cloudflared CLI: https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/downloads/
#   2. Authenticate: cloudflared tunnel login
#   3. Create tunnel: cloudflared tunnel create garamatic
#   4. Add to .env:  CLOUDFLARE_TUNNEL_ID=<tunnel-id>
#   5. Add to .env:  CLOUDFLARE_DOMAIN=your-domain.com
#   6. Run:          make tunnel-setup
#   7. Run:          make tunnel-up

tunnel-setup:
	@echo "🔧 Generating Cloudflare Tunnel config..."
	@./scripts/setup-tunnel.sh

tunnel-up:
	@echo "🌐 Starting Cloudflare Tunnel..."
	@if [ -z "$(CLOUDFLARE_TUNNEL_ID)" ]; then \
		echo "❌ CLOUDFLARE_TUNNEL_ID not set in .env"; \
		echo "   Create a tunnel: cloudflared tunnel create garamatic"; \
		echo "   Add to .env:      echo 'CLOUDFLARE_TUNNEL_ID=<id>' >> .env"; \
		echo "   Then run:          make tunnel-setup"; \
		exit 1; \
	fi
	@if [ ! -f "cloudflared/credentials.json" ]; then \
		echo "❌ cloudflared/credentials.json not found."; \
		echo "   Run: make tunnel-setup"; \
		exit 1; \
	fi
	@if [ ! -f "cloudflared/config.yml" ]; then \
		echo "❌ cloudflared/config.yml not found."; \
		echo "   Run: make tunnel-setup"; \
		exit 1; \
	fi
	@NETWORK=$$(docker network ls --filter name=garamatic_edge --format '{{.Name}}' | head -1); \
		[ -z "$$NETWORK" ] && { echo "❌ Demo network not found. Run 'make up' first."; exit 1; }; \
		echo "🔗 Attaching to network: $$NETWORK"; \
		echo "   Tunnel ID: $(shell echo '$(CLOUDFLARE_TUNNEL_ID)' | cut -c1-20)...";
	@./scripts/tunnel-preflight.sh garamatic_demo_ticket_masala
	@docker compose -f $(COMPOSE_TUNNEL) up -d
	@echo "   Exposing (from cloudflared/config.yml):"
	@echo "   • Portal        → portal.$(CLOUDFLARE_DOMAIN)        → http://portal:80"
	@echo "   • Garamatic Web → web.$(CLOUDFLARE_DOMAIN)             → http://garamatic-web:8080"
	@echo "   • Masala Web    → masala.$(CLOUDFLARE_DOMAIN)          → http://masala-web:8080"
	@echo "   • Showcase      → showcase.$(CLOUDFLARE_DOMAIN)       → http://showcase:80"
	@echo "   • Gatekeeper    → api.$(CLOUDFLARE_DOMAIN)             → http://gatekeeper-api:8080"
	@echo "   • Ticket Masala → tickets.$(CLOUDFLARE_DOMAIN)         → http://ticket-masala:8080"
	@echo "   • Agentic       → agentic.$(CLOUDFLARE_DOMAIN)          → http://agentic-service:3001"
	@echo "   • Odoo Bridge   → odoo-bridge.$(CLOUDFLARE_DOMAIN)     → http://odoo-integration:8080"
	@echo "   • Mailhog       → mailhog.$(CLOUDFLARE_DOMAIN)         → http://mailhog:8025"
	@echo "   • RabbitMQ      → rabbitmq.$(CLOUDFLARE_DOMAIN)        → http://rabbitmq:15672"
	@echo "   • Odoo ERP      → odoo.$(CLOUDFLARE_DOMAIN)            → http://odoo:8069"
	@echo "   • MCP           → mcp.$(CLOUDFLARE_DOMAIN)              → http://agentic-mcp:3001"
	@echo "   • Monitor       → monitor.$(CLOUDFLARE_DOMAIN)          → http://grafana:3000"
	@echo "   • Prometheus    → prometheus.$(CLOUDFLARE_DOMAIN)       → http://prometheus:9090"
	@echo "   • Loki          → loki.$(CLOUDFLARE_DOMAIN)            → http://loki:3100"
	@echo "   • Tempo         → tempo.$(CLOUDFLARE_DOMAIN)           → http://tempo:3200"
	@echo ""
	@echo "✅ Tunnel container started."
	@echo "   💡 Check status: make tunnel-status"
	@echo "   💡 View logs:     make tunnel-logs"
	@echo "   💡 Add DNS:       cloudflared tunnel route dns <id> <subdomain>"

tunnel-down:
	@echo "🛑 Stopping Cloudflare Tunnel..."
	@docker compose -f $(COMPOSE_TUNNEL) down

tunnel-logs:
	@docker compose -f $(COMPOSE_TUNNEL) logs -f

tunnel-status:
	@echo "📊 Cloudflare Tunnel status:"
	@docker compose -f $(COMPOSE_TUNNEL) ps

# ─── Full Stack (App + Monitoring) ─────────────────────────────────────────
# stack-up and stack-down are aliases — make up / make down now handle everything
stack-up: up
stack-down: down

# ─── Backup & Restore ──────────────────────────────────────────────────────
backup:
	@echo "💾 Creating backup..."
	@scripts/backup.sh

restore:
	@echo "📦 Available backups:"
	@ls -1 backups/*_* 2>/dev/null | grep -oE '[0-9]{8}_[0-9]{6}' | sort -u | head -10 || echo "No backups found"
	@echo ""
	@echo "Usage: make restore TIMESTAMP=YYYYMMDD_HHMMSS"
	@if [ -n "$(TIMESTAMP)" ]; then scripts/restore.sh $(TIMESTAMP); fi

# ─── Help ──────────────────────────────────────────────────────────────────
help:
	@echo "Garamatic Meta-Repo Commands"
	@echo ""
	@echo "  make setup        Initialize submodules and env"
	@echo "  make up           Start the demo stack (detached)"
	@echo "  make up TENANT=default   Start with generic config"
	@echo "  make dev          Start the demo stack (attached)"
	@echo "  make pull-model   Show current bundled model info"
	@echo "  make down         Stop and remove the demo stack"
	@echo "  make logs         Tail Docker logs"
	@echo "  make test         Run integration tests in Docker"
	@echo "  make test-local   Run integration tests against local services"
	@echo "  make monitor-up   Start monitoring stack (Grafana + health dashboard)"
	@echo "  make monitor-down Stop monitoring stack"
	@echo "  make monitor-logs Tail monitoring logs"
	@echo "  make tunnel-setup Generate tunnel config + copy credentials"
	@echo "  make tunnel-up    Start Cloudflare Tunnel (Docker container)"
	@echo "  make tunnel-down  Stop Cloudflare Tunnel"
	@echo "  make tunnel-status Check tunnel container status"
	@echo "  make tunnel-logs  Tail Cloudflare Tunnel logs"
	@echo "  make stack-up     Start full stack (services + monitoring)"
	@echo "  make stack-down   Stop full stack"
	@echo "  make backup       Create backup of all volumes and databases"
	@echo "  make restore      Restore from backup (TIMESTAMP=YYYYMMDD_HHMMSS)"
	@echo "  make update       Pull latest commits for all submodules"
	@echo "  make pull         Pull root repo and submodules"
	@echo "  make push         Push root repo and submodule commits"
	@echo "  make sync         Pull then push root repo and submodules"
	@echo "  make status       Show current submodule commits"
	@echo "  make bump         Update submodules and commit the root repo"
	@echo "  make lint         Run code quality checks"
	@echo "  make help         Show this help message"
