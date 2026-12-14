# Admin credentials — Garamatic Demo Stack

> **Reviewing this project?** Start with
> [`ACCESS-FOR-REVIEW.md`](ACCESS-FOR-REVIEW.md) — the same information as a
> per-system sheet, with the seeded account names and the two commands that get
> you into every surface.

> **This file used to list every password in the stack.** It was committed to git
> and shipped with the images, which is a textbook default-credential exposure:
> the same root cause as the compromised-vendor handling opening in the
> cold-chain sabotage case (see the security review, finding VULN-07).

## Where the credentials live now

All credentials are generated per machine and are **not** stored in the repository:

```bash
make secrets    # writes random values to .env (gitignored)
```

That writes `RABBITMQ_USER`, `RABBITMQ_PASSWORD`, `POSTGRES_PASSWORD`,
`ODOO_ADMIN_USER`, `ODOO_ADMIN_PASSWORD`, `GRAFANA_ADMIN_PASSWORD`, `GATEKEEPER_API_KEY`,
`PORTAL_SECRET`, `AGENTIC_API_KEY`, `LLAMA_API_KEY` and the three
`MASALA_SEEDED_*` passwords into `.env`.

To read a generated value on your own machine:

```bash
grep -E '^(RABBITMQ_USER|ODOO_ADMIN_USER)=' .env
grep -E '_PASSWORD=|_API_KEY=' .env
```

There are no fallbacks: `docker compose` fails with
`<VAR> must be set` if a required value is missing, so a forgotten variable
stops the stack instead of silently starting with a known password.

## Where each credential is used

| Service | Variable | Login surface |
|---|---|---|
| RabbitMQ (AMQP + management UI) | `RABBITMQ_USER` / `RABBITMQ_PASSWORD` | `127.0.0.1:15672` only |
| Odoo ERP | `ODOO_ADMIN_USER` / `ODOO_ADMIN_PASSWORD` | `127.0.0.1:8069` only |
| Odoo database | `POSTGRES_PASSWORD` | internal `garamatic_data` network only |
| Grafana | `GRAFANA_ADMIN_PASSWORD` | `127.0.0.1:3000` only |
| Gatekeeper API | `GATEKEEPER_API_KEY` | via the portal nginx proxy |
| Portal ticket lookup | `PORTAL_SECRET` | injected by the portal nginx proxy; never shipped to the browser |
| Portal login links | `PORTAL_SESSION_KEY` | signs the emailed login token and the session cookie; `make secrets` generates 32 bytes |
| Agentic service / MCP | `AGENTIC_API_KEY` | required; the service fails closed without it |
| Agent tool calls | `AGENTIC_DELEGATION_KEY` | signs the token that says *which staff member* an agent tool call is made for; 32 bytes, `make secrets` generates it. Distinct from `AGENTIC_API_KEY`, which only identifies the service |

## Services that deliberately have no login

These are demo surfaces bound to loopback or the internal network and carry no
real user data (all seed data is synthetic):

| Service | URL | Notes |
|---|---|---|
| Showcase | http://localhost:8092 | static page |
| Portal | http://localhost:8093 | **verified magic link.** Enter an address, then open the link that arrives in Mailhog (http://localhost:8025). The link carries a signed 15-minute token; the session is an HttpOnly cookie |
| Ticket Masala | http://localhost:8085 | seeded Identity accounts, passwords set by the seeder |
| Gatekeeper API | http://localhost:8086 | API key only, no user login |
| Mailing service | http://localhost:8087 | no direct login |
| Mailhog | http://localhost:8025 | loopback only; captures all demo mail |
| llama.cpp | internal only | no host port published |
