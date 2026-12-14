# Access for review — every system, every login

This is the sheet the assignment asks for ("aanmeldgegevens voor alle systemen"),
written so that a reviewer who has just unzipped the repository can reach every
surface without asking us anything.

It deliberately does **not** contain passwords. It contains the one command that
generates them, the file they land in, and the exact variable that feeds each
system. That is a decision, not an oversight — see
[Why the passwords are generated and not committed](#why-the-passwords-are-generated-and-not-committed)
at the end, which also states the cost of that decision.

## 1. One command

```bash
make secrets     # ~2 s, no network; writes .env (gitignored)
make up          # ~5 min cold, builds every image and seeds the demo tenant
```

`make secrets` is idempotent: it reconciles `.env` variable by variable and
never overwrites a value that is already there, so running it again after
pulling new work adds whatever variables are new. Both compose files fail with
`<VAR> must be set` rather than starting with a default, so a forgotten value is
a stop, not a silent weak password.

Read any generated value on your machine:

```bash
grep -E '^(MASALA_SEEDED_ADMIN_PASSWORD|ODOO_ADMIN_PASSWORD)=' .env
```

## 2. Application surfaces

All ports are published on `localhost`. Seeded accounts come from
`demo/tenants/desgoffe/config/seed_data.json`.

| # | System | URL | Account | Password comes from |
|---|---|---|---|---|
| 1 | **Portal** (citizen) | http://localhost:8093 | any seeded customer email, e.g. `jean.dupont@citoyen.be` | none — passwordless. Enter the address, open the link in Mailhog (#8) |
| 2 | **Ticket Masala** (staff back office) | http://localhost:8085 | admin `gustave@desgoffe.gov`<br>employee `serge@desgoffe.gov`<br>customer `jean.dupont@citoyen.be` | `.env` → `MASALA_SEEDED_ADMIN_PASSWORD`<br>`MASALA_SEEDED_EMPLOYEE_PASSWORD`<br>`MASALA_SEEDED_CUSTOMER_PASSWORD` |
| 3 | **Gatekeeper API** | http://localhost:8086 | no user login; `Authorization: Bearer` | `.env` → `GATEKEEPER_API_KEY` |
| 4 | **Mailing service** | http://localhost:8087 | no user login; `POST /send` needs `Authorization: Bearer` | `.env` → `MAILING_SEND_TOKEN` |
| 5 | **Agentic service / MCP** | http://localhost:3001 | no user login; `X-Api-Key` | `.env` → `AGENTIC_API_KEY` |
| 6 | **Odoo ERP** | http://localhost:8069 | `ODOO_ADMIN_USER` (default `admin`) | `.env` → `ODOO_ADMIN_PASSWORD` |
| 7 | **Odoo database manager** | http://localhost:8069/web/database/manager | master password | `.env` → `ODOO_MASTER_PASSWORD` (this is VULN-28's fix; it is *not* the old default `admin`) |
| 8 | **Mailhog** (all demo mail) | http://localhost:8025 | none | — |
| 9 | **RabbitMQ management** | http://localhost:15672 | `.env` → `RABBITMQ_USER` | `.env` → `RABBITMQ_PASSWORD` |
| 10 | **Grafana** | http://localhost:3000 | `admin` | `.env` → `GRAFANA_ADMIN_PASSWORD` |
| 11 | **Prometheus** | http://localhost:9090 | none | — |
| 12 | **Showcase** | http://localhost:8092 | none | — |
| 13 | **masala-web** | http://localhost:8091 | none | — |
| 14 | **garamatic-web** | http://localhost:8090 | none | — |

Surfaces 6–11 (Odoo, its DB manager, RabbitMQ, Grafana, Prometheus) are bound to
`127.0.0.1` only. That is finding VULN-07's fix: they used to be published on
every interface, behind the Odoo built-in admin login and the broker's stock
`guest` account.

> Note for editors: this file deliberately does not spell out those credentials,
> even as history. The VULN-07 check greps every file under `demo/` for the
> literal forms, so a doc that quotes them turns the finding red — and a check
> that has to allow exceptions is one nobody reads.

## 3. The staff chat (the AI surface)

1. Sign in at http://localhost:8085 as `gustave@desgoffe.gov`.
2. Open **AI Agent** in the sidebar (or the floating chat button, bottom right).
3. Ask, for example, *"Combien de tickets ouverts avons-nous ?"*.

The page calls `/api/agent/*` on the Ticket Masala origin. nginx forwards to the
agentic service and adds the service key server-side; the browser never holds
it. Every tool call carries a signed 15-minute token naming the staff member it
is made for (`AGENTIC_DELEGATION_KEY`), so the agent's writes are attributed to
that person rather than to a shared `system` identity.

Model: `llama.cpp` inside the stack by default, so no third-party key and no
cost. A hosted provider is refused unless `ALLOW_THIRD_PARTY_LLM=1` is set
deliberately.

## 4. API calls, if you prefer curl

```bash
# Gatekeeper: create a ticket through the ingestion API
curl -sS -X POST http://localhost:8086/api/ingest \
  -H "Authorization: Bearer $(grep -oP '(?<=^GATEKEEPER_API_KEY=).*' .env)" \
  -H 'Content-Type: application/json' \
  -d '{"eventType":"ticket.created","data":{"title":"Probe","customerEmail":"jean.dupont@citoyen.be"}}'

# Ticket Masala: list work items with the machine key
curl -sS http://localhost:8085/api/v1/work-items \
  -H "X-Api-Key: $(grep -oP '(?<=^AGENTIC_API_KEY=).*' .env)"
```

On macOS the `grep -oP` above is GNU-only; use
`sed -n 's/^GATEKEEPER_API_KEY=//p' .env` instead.

## 5. Rate limits you will meet

Documented so a reviewer does not read a `429` as a broken service:

| Surface | Budget |
|---|---|
| Sign-in attempts (`POST`) | 5 per 15 minutes per client address |
| Sign-in page loads (`GET`) | 100 per 15 minutes per client address — reloading is not trying |
| Every request (global limiter) | 50 in a burst, then 10 more every 10 seconds, partitioned per user or address |
| Portal submission, attachment upload, ticket creation | 30 per 5 minutes per user or address |
| External ticket submission | 3 per 5 minutes |
| AI summary / roadmap | 10 per 10 minutes, application-wide (it is a spend ceiling) |

After five sign-in attempts wait out the window, or restart the container
(`docker compose up -d --force-recreate ticket-masala`), which clears the
in-process buckets.

## Why the passwords are generated and not committed

The assignment asks for login credentials. This repository previously satisfied
that by committing every password: the Odoo admin login, the broker's stock
account, a fixed portal customer password, and a `.env` in git. Finding **VULN-07** in
`security-review/findings-register.md` treats that as a Critical risk, because a
password in a public repository is a default credential: the same root cause as
the vendor-account exposure in the cold-chain case study.

The resolution is a trade-off, and it is the reviewer's call whether it is the
right one for a graded demo:

- **What we did:** generate per machine, fail closed when unset, and hand over a
  one-command path to every credential (§1–§2). A reviewer gets in without
  asking us anything, and the repository contains no working password.
- **The cost:** a grader who opens the zip expecting a printed password table
  finds a procedure instead. That is why this file exists, and why
  `ADMIN-PASSWORDS.md` names the exact variable behind every surface rather than
  listing values.
- **The alternative we rejected:** commit a demo-only credential set as an
  explicit fixture. It reads better for grading and reintroduces exactly the
  finding the review spends a chapter on — and a fixture is indistinguishable
  from a leak to anyone who greps the repository afterwards.

Everything seeded is synthetic: no real citizen, no real ticket, no real
postal address. Nothing here protects personal data; it protects the pattern.

## See also

- `demo/docs/ADMIN-PASSWORDS.md` — the same variables, grouped by service, with
  notes on which surfaces have no login at all.
- `demo/docs/DEMO-FLOW.md` — the scripted walkthrough, including the magic-link
  beat.
- `security-review/findings-register.md` — VULN-07 (credentials), VULN-28 (Odoo
  master password), VULN-03/VULN-04 (portal secret and session), AI-03
  (delegated agent identity).
