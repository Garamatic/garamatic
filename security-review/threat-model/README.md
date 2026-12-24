# Threat Model — Data Flow Diagrams and STRIDE

Objective 1 of the assignment. Scope: the full Garamatic platform as deployed by
`demo/docker-compose.yml` (Ticket Masala core, portal, gatekeeper, agentic
service + MCP + consumer, mailing, Odoo billing, monitoring). Every element and
flow below was traced to code or configuration, not taken from the README; the
evidence column names the file.

Status values used throughout: **Fixed** (implemented and tested in this
assignment), **Partial** (part of the threat mitigated, residual stated),
**Open** (documented with a recommended fix, not implemented).

## 1. Diagrams

| Diagram | Purpose | Files |
|---|---|---|
| Level 0 — context | The platform as one process with its 7 external entities | `dfd-level0.dot` → `.png`, `.svg` |
| Level 1a — request paths | Citizen, staff, email ingestion, AI and agent flows (F1–F17) | `dfd-level1a.dot` → `.png`, `.svg` |
| Level 1b — backbone | Event bus, billing, mailing, operations, telemetry (F4–F5, F15, F18–F25) | `dfd-level1b.dot` → `.png`, `.svg` |

Notation (Microsoft TMT / DeMarco style): **box** external entity · **ellipse**
process · **cylinder** data store · **dashed red frame** trust boundary.
Regenerate: `cd security-review/threat-model && for f in dfd-level0 dfd-level1a dfd-level1b; do dot -Tpng -Gdpi=150 $f.dot -o $f.png; dot -Tsvg $f.dot -o $f.svg; done`

### Trust boundaries

| ID | Boundary | Why it is a boundary |
|---|---|---|
| TB1 | Published ports (host / internet) | Anything here is reachable from outside the docker network (`ports:` in compose) |
| TB2 | Internal docker network | Containers trust each other; **it is a single flat network** (VULN-14), so TB2 offers no internal segmentation |
| TB3 | Model boundary | LLM output is attacker-influenced (it is computed from ticket/email text) and must be treated as untrusted input |
| TB4 | Third-party SaaS | Data leaves our control (LLM provider, SendGrid, IMAP host) |

## 2. Element catalogue

| ID | Element | Type | Evidence |
|---|---|---|---|
| E1 | Citizen / customer | External entity | `portal/` |
| E2 | Staff user (employee / admin) | External entity | ASP.NET Identity roles in `ticket-masala` |
| E3 | Email sender | External entity | `EmailIngestionService.cs` |
| E4 | MCP client (e.g. Claude Desktop) | External entity | `agentic-service/server.py` |
| E5 | Operator / DevOps | External entity | `demo/docs/ADMIN-PASSWORDS.md` |
| E6 | LLM API (OpenRouter / OpenAI) | External entity (TB4) | `llm_adapter.py`, `OpenAIGenerationAdapter.cs` |
| E7 | SendGrid | External entity (TB4) | `mailing-service/.../EmailService.cs` |
| E8 | IMAP mailbox | External entity (TB4) | `EmailIngestionService.cs` (MailKit) |
| P1 | portal (nginx SPA) | Process | `portal/nginx.conf` |
| P2 | gatekeeper-api | Process | `ticket-masala/src/GatekeeperApi/Program.cs` |
| P3 | ticket-masala (MVC + REST API) | Process | `ticket-masala/src/TicketMasala.Web` |
| P4 | agentic-service (FastAPI REST + LangGraph agent) | Process | `agentic-service/src/agentic_service/api.py` |
| P5 | agentic-mcp (MCP server) | Process | `server.py` |
| P6 | agentic-consumer | Process | `consumer.py` |
| P7 | mailing-service | Process | `mailing-service/src/MailingService/Worker.cs` |
| P8 | odoo-integration | Process | `odoo-integration/src/OdooIntegration.Worker` |
| P9 | Odoo 17 ERP | Process | `demo/docker-compose.yml` (`odoo:17.0`) |
| P10 | Admin planes (Grafana, RabbitMQ mgmt, Odoo UI, Prometheus) | Process | `demo/docker-compose.yml` |
| P11 | llama.cpp (local LLM) | Process (TB3) | `demo/docker-compose.yml` |
| D1 | ticket-masala SQLite `app.db` | Data store | `appsettings.json` `DefaultConnection` |
| D2 | agent SQLite (approvals, threads, LangGraph checkpoints) | Data store | `AGENT_DB_PATH`, `approval.py`, `thread_store.py` |
| D3 | RabbitMQ exchanges / queues | Data store | `DomainEventPublisher.cs`, `consumer.py`, `Worker.cs` |
| D4 | Odoo PostgreSQL | Data store | `odoo-db` (`postgres:15-alpine`) |
| D5 | Loki · Prometheus · Tempo | Data store | `monitoring/` |

## 3. Data flows

| Flow | From → To | Protocol / data | Authentication | Crosses |
|---|---|---|---|---|
| F1 | E1 → P1 | HTTPS, ticket form | Unverified email stored as session (VULN-04) | TB1 |
| F2 | P1 → P2 | HTTP `/api/`, ticket JSON | Static `X-Api-Key: demo-api-key` baked into nginx (VULN-05) | TB1 |
| F3 | P1 → P3 | HTTP `/api/portal/` | Portal email (unverified) | TB1 |
| F4 | P2 → D3 | AMQP, raw ticket JSON | RabbitMQ `guest:guest` (VULN-07) | TB2 |
| F5 | D3 → P3 | AMQP `ticket.created` | as F4 | TB2 |
| F6 | E2 → P3 | HTTPS, all ticket data | ASP.NET Identity cookie | TB1 |
| F7 | P3 → D1 | EF Core / SQLite | file access | — |
| F8a/b | E3 → E8 → P3 | SMTP, then IMAP poll; subject + body become a ticket | `Authentication-Results` evaluated (`SenderAuthentication`); unauthenticated and off-list senders refused; ticket owned by the sender | TB4, TB1 |
| F9 | P3 → P11 | OpenAI-compatible HTTP; prompt contains ticket text and comments | none (internal) | TB3 |
| F10 | P11 → P3 → E2 | Markdown rendered with `marked` into `innerHTML` (AI-01) | — | TB3 |
| F11 | E2 → P4 | HTTP `/agent/chat/stream`, `/agent/threads` from `AgentChat.cshtml` | Bearer key required since this assignment; the page sends none (see §6) | TB1 |
| F12 / F12' | P4 → P11 / E6 | Tool-calling prompts incl. ticket and customer data | provider key | TB3 / TB4 |
| F13 | P4 → P3 | REST, ticket CRUD | One shared `Agentic:ApiKey` for every caller (AI-03) | TB2 |
| F14 | P4 → P8 | REST, invoice queries | none | TB2 |
| F15 | P4 → D3 | AMQP `email.send`, `invoice.create_requested` | `guest:guest` | TB2 |
| F16 | P4 → D2 | SQLite, approvals + conversation state | file access | — |
| F17 / F17b | E4 → P5 → P3 | MCP streamable-HTTP, then REST | Bearer key (fail-closed, read-only tools by default — this assignment); shared key downstream | TB1→TB2 |
| F18 | P3 → D3 | AMQP `event.ticket.*` | `guest:guest` | TB2 |
| F19 / F19b | D3 ↔ P6 | AMQP `event.*` in, `email.send` out | `guest:guest` | TB2 |
| F20 / F21 | D3 → P7 → E7 | AMQP `mailing.queue`, then SendGrid HTTPS | SendGrid API key | TB2→TB4 |
| F22 | D3 → P8 | AMQP `invoice.create_requested`, `event.ticket.resolved` | `guest:guest` | TB2 |
| F23 / F23b | P8 → P9 → D4 | Odoo JSON-RPC, then SQL | Odoo `admin` password (VULN-07) | TB2 |
| F24 | E5 → P10 | HTTP admin consoles | Default credentials (VULN-07) | TB1 |
| F25 | P2–P8 → D5 | Container logs (promtail), `/metrics` scrape, OTLP traces | none on the flat network; `/metrics` public (DAST-01) | TB2 |

## 4. STRIDE per element

Applied per element type as in Microsoft's STRIDE-per-element (external entities:
S, R; processes: all six; data stores and flows: T, I, D; data stores also R
when they hold logs). Cells list threat IDs from §5.

| Element | S | T | R | I | D | E |
|---|---|---|---|---|---|---|
| E1 Citizen / P1 portal | T-01 | | | T-17 | | |
| E2 Staff / P3 ticket-masala | T-29, T-30, T-31, T-32 | T-07, T-10, T-12, T-33, T-34, T-35, T-38, T-40 | T-15, T-36 | T-18, T-19, T-37, T-38, T-39, T-40 | T-23, T-24, T-25, T-41 | T-25, T-42, T-43 |
| E3 Email sender (F8) | T-05 | T-07 | T-05 | | | |
| P2 gatekeeper / F2 | T-02 | | | | | |
| P4 agentic-service / P5 MCP | T-03, T-06 | T-08, T-09 | T-14, T-15 | T-18, T-20 | T-23 | T-26, T-27 |
| P11 LLM / F9, F10, F12 | | T-07 | | T-22 | T-23 | |
| D1 / D2 SQLite stores | | T-09, T-33 | T-14, T-36 | T-18 | | T-43 |
| D3 RabbitMQ / F4–F5, F15, F18–F22 | T-11 | T-11 | | | | T-11 |
| P10 admin planes / F24 | T-04 | | | T-19 | | T-04 |
| D5 telemetry / F25 | | T-15 | T-14 | T-19 | | |
| Build & repo (supply chain) | | T-13 | | T-16, T-21 | | |
| TB2 network as a whole | | | | | | T-28 |

## 5. Threat register

Severity uses the likelihood × impact matrix in `../risk-matrix.md`; the linked
finding holds the evidence and CVSS vector.

| ID | STRIDE | Element / flow | Threat | Finding | Status |
|---|---|---|---|---|---|
| T-01 | S | E1, F1, F3 | A citizen "logs in" by typing any email; the portal stores it unverified and fetches that address's tickets — impersonation of any citizen | VULN-04 | **Fixed** — login is a signed 15-minute single-use link mailed to the address, exchanged for an HttpOnly session cookie; tickets are read from the cookie, never a parameter |
| T-02 | S | F2, P2 | `demo-api-key` is baked into the public nginx image; anyone who reaches the portal can call gatekeeper as the portal | VULN-05 | **Fixed** (runtime `envsubst` template via `GATEKEEPER_API_KEY`; hardcoded key removed from image, compose and scripts) |
| T-03 | S, E | F13, F17b | Every agent and MCP action reaches ticket-masala with one shared key; no end-user identity reaches the tools (confused deputy), so one customer's chat can read or act on another's data | AI-03, VULN-50 | **Fixed** — the staff proxy mints a signed 15-minute token naming the member and their roles; the API-key handler verifies it and builds the principal from it rather than inventing `system`; a key-only `Service` principal cannot read the general work-item DTO and can access only the notification-recipient projection needed by the event consumer |
| T-04 | S, E | F24, P10 | Default admin credentials on Grafana, RabbitMQ, Odoo, published in `ADMIN-PASSWORDS.md` | VULN-07 | **Fixed** — random per-machine secrets from `make secrets`; no literals or `:-` fallbacks; management ports loopback-only; `ADMIN-PASSWORDS.md` no longer lists them |
| T-05 | S, R | F8, E3 | Email sender is not authenticated (no SPF/DKIM/DMARC check); a forged `From:` creates a ticket attributed to someone else | new (this model), VULN-55 | **Fixed** — the receiver's `Authentication-Results` is evaluated (aligned `dmarc=pass`, or `spf=pass` + `dkim=pass`), an allow-list of sender domains is enforced, the forged case (no header) fails closed, and the ticket is owned by the sender's own account |
| T-06 | S | P4 `/approvals/{id}/approve` | Approver identity comes from the client-supplied `X-Approver-Id` header; any key holder can record any name | DAST D-15, VULN-52 | **Fixed** — the approver and the rejecter are the delegated subject; the header is gone, a key-only caller gets 403, and a rejection records `rejected_by` |
| T-07 | T | F8 → F9 → F10 | Indirect prompt injection: attacker text in an email or ticket steers the summary/roadmap model; output rendered through `marked` into `innerHTML` with a no-op `sanitize` option → stored XSS in a staff session | AI-01, AI-05 | **Partial** — output now sanitised (allowlist DOMPurify; the no-op `sanitize` flag is gone) and captured text is framed as data; injection itself cannot be shown impossible, so steering remains |
| T-08 | T, E | P4 tools | Agent could approve its own high-value actions (`approve_request` tool) and reuse grants for any amount; invoice/payment/email tools ungated | AI-02 | **Fixed** |
| T-09 | T | P4, D2 | Conversation threads are client-chosen and unscoped; text written into a thread is replayed into later prompts (persistent injection) | AI-04 | **Fixed** — every thread key is `subject:client_id` from the issuer-verified subject; the store filters by owner, checkpoint and cache namespaces are scoped, and a key-only caller is refused |
| T-10 | T | P3 triage | Keywords in ticket prose ("urgent", "broken") deterministically raise priority and trigger auto-dispatch | AI-08, VULN-43 | **Fixed** — prose-derived priority is capped at the Medium band and written through `SetPriorityScore`; dispatch is triggered by the enrichment type, not by the score; the direct body channel is VULN-43 |
| T-11 | S, T, E | D3, all AMQP flows | RabbitMQ `guest:guest` on a flat network with AMQP port published; anyone reaching it can publish forged `invoice.create_requested` or `email.send` events | VULN-07, VULN-14 | **Fixed** — named broker user from `RABBITMQ_DEFAULT_USER/PASS`, no `guest` account, AMQP + management bound to `127.0.0.1`, broker on the app network only |
| T-12 | T | P3 | `domainId` combined unsanitised into a file path (path traversal) | VULN-12 | **Fixed** (segment regex validation + `Path.GetFullPath` root containment in `ModelPersistenceService`) |
| T-13 | T | Build | Image tags and submodule refs can move: builds are not reproducible and can change silently | VULN-17 | **Fixed** — every compose image and Dockerfile base is pinned to its index digest (33 references, 11 files), asserted offline by `bin/pin-images.py --check`; no submodule declares `branch`, so each resolves to its committed SHA. Residual: digests must be refreshed deliberately (the gate refuses a floating reference, it cannot tell you a newer image exists) |
| T-14 | R | P4, D2, D5 | Successful agent tool calls leave no structured audit record; approvals had no approver identity | AI-09, VULN-53 | **Fixed** — every call writes `agent.tool_call` with the delegated subject, the tool, the argument names and the outcome, on the async path LangGraph uses; approvals record the subject |
| T-15 | R, T | P4, D5 | Client `X-Request-ID` echoed and logged unvalidated → log forging / injection into log viewers | DAST-05 | **Fixed** — unsafe ids are replaced (`api.py:_safe_request_id`); verified live: `<script>…` comes back as a generated id |
| T-16 | I | Repo | OpenAI API key in git history | VULN-01 | Open (rotate + history rewrite) |
| T-17 | I | P1 bundle | `VITE_PORTAL_SECRET` compiled into public JavaScript | VULN-03 | **Fixed** — the variable is gone from the SPA; nginx injects `X-Portal-Secret` at request time via `envsubst` |
| T-18 | I | P4 tools, P3 `GenerateAiRoadmap` | Cross-tenant read: tools take customer email/ID from the model; the roadmap endpoint lacks an ownership check for the Customer role | AI-03, VULN-46, VULN-50 | **Fixed** — the roadmap enforces `CanAccessProject`, and no non-staff identity can reach the tools at all: the agent is staff-only and every call carries the member's subject. A staff member may still read any customer's tickets, which is the job, and the audit trail now names them. The MCP surface has no session, so its cross-customer tool fails closed |
| T-19 | I | P3, P4, P10, F25 | Wildcard CORS on ticket-masala; public `/metrics` and `/docs`; missing security headers | VULN-08, VULN-15, VULN-29, DAST-01..06 | **Fixed** — CORS restricted on both services; portal CSP/HSTS/Permissions-Policy added; agentic `/docs`, `/redoc` and `/openapi.json` require the key; `/metrics` requires the scrape token on all five back-end services; ticket-masala's six response headers were measured live (`dast/results/response-headers-live.txt`) and are all present, with no product banner. Accepted residual: `/metrics` is still reachable from any private peer, but only answers with the bearer token — closing the port needs a network policy, not code |
| T-20 | I | P4 errors | Raw exception text in streaming error events | AI-09 | **Fixed** (DAST D-12, D-13) |
| T-21 | I | Repo | Committed `.vs/` artifacts incl. session keys | VULN-13 | **Fixed** (untracked via `git rm -r --cached .vs`; earlier commits remain in git history) |
| T-22 | I | F12' | Ticket and customer data sent to a third-party LLM provider when `LLM_PROVIDER=openrouter/openai` | new (this model), VULN-56 | **Partial** — the provider defaults to the local server and a third-party one is refused unless `ALLOW_THIRD_PARTY_LLM=1` acknowledges it (both enforced in `llm_adapter` and at the model call); what a third party sees is minimised — emails, phone numbers and IBANs are replaced. Residual: the acknowledgement is an operator assertion, not proof of a signed DPA, and redaction cannot make ticket prose itself non-identifying |
| T-23 | D | P3, P4, P11 | Unbounded LLM consumption: no recursion limit, caller-chosen model, no rate limits | AI-07, VULN-44 | **Fixed** — recursion limit, model allowlist and cache cap in the agent; the two AI generation endpoints carry a fixed-window budget that now actually fires (10 per 10 min, verified 429 on the 11th call) |
| T-24 | D | P3 | `HtmlSanitizer` 9.0.892 CSS-removal DoS (GHSA-464h-4j8h-q5mf) | VULN-10 | **Fixed** (`HtmlSanitizer` 9.0.967, `Microsoft.AspNetCore.Identity.EntityFrameworkCore` 10.0.16; `bin/osv-dotnet.py` reports 0 advisories) |
| T-25 | D, E | P3 | `SeedController` exposes `DeleteAllUsers` / `ResetDatabase` as anonymous GETs guarded only by environment name | VULN-11 | **Fixed** (`[Authorize(Roles = "Admin")]`; `DeleteAllUsers` and `ResetDatabase` removed; `RunSeed` changed to CSRF-protected POST) |
| T-26 | E | P4 | `/agent/*` exempt from authentication; empty `API_KEY` disabled auth entirely | VULN-02, VULN-06 | **Fixed** (DAST D-01/D-02; `tests/test_auth_security.py`) |
| T-27 | E | P5, F17 | MCP server published with a default key, failing open, exposing every write tool | AI-06 | **Fixed** (fail-closed, constant-time, read-only by default, internal-only port) |
| T-28 | E | TB2 | One flat network: compromise of any container reaches every database, broker and admin plane | VULN-14 | **Fixed** — three networks (`garamatic_edge`, `garamatic_app`, `garamatic_data`); `odoo-db` and `odoo` on the data tier only; the tunnel joins edge + app, never data |
| T-29 | S | P3 | Email confirmation not required for accounts | VULN-16 | **Fixed** (`options.SignIn.RequireConfirmedEmail = true`) |
| T-30 | S | P3 login, F6 | Brute force / credential stuffing: lockout is configured but `PasswordSignInAsync(..., lockoutOnFailure: false)` never triggers it, so guesses are bounded only by the login rate limit | `../../../report/draft-claim-check.md` T1, VULN-47 | **Fixed** — `lockoutOnFailure: true` at both call sites in `Login.cshtml.cs`, activating the 5-attempt / 5-minute Identity lockout alongside the password policy and login rate limit |
| T-31 | S | E2 → P3, F6 | Session cookie theft: `SameSite=Lax` and an 8 h sliding lifetime widen the replay window | claim check T2 | **Partial** — HttpOnly is on; `Secure` is `Always` in Production and `SameAsRequest` otherwise (corrected: the record said "only in Production", which understated it); HSTS and HTTPS redirect are in place. `SameSite=Strict` on the staff cookie (VULN-61 — the magic link issues `portal_session`, not this cookie, and no external provider is registered; that link keeps `Lax` for the cross-site first hop), the idle timeout is 8 h sliding and is now bounded by an absolute cap of 12 h (`Session:AbsoluteLifetimeMinutes`, VULN-60), so a session in continuous use no longer renews forever; Residual: behind the tunnel the app only sees HTTPS once the proxy is named in `ForwardedHeaders:KnownProxies` — until then `SameAsRequest` emits no `Secure` attribute |
| T-32 | S | P3 reset flow | Password-reset abuse: token guessing or mail bombing through the reset form | claim check T3 | **Fixed** — Identity single-use expiring tokens, reset page rate-limited |
| T-33 | T | P3 → D1 | SQL injection through search and filters | claim check T4 | **Fixed** — EF Core/LINQ; the single raw FTS5 query is parameterised |
| T-34 | T | E2 → P3, F6 | CSRF on state-changing requests: no global anti-forgery filter; 8 of 41 POST actions carry no token | claim check T5, VULN-49 | **Fixed** — `[ValidateAntiForgeryToken]` added to all 8 unguarded MVC POST actions (including `Areas/Admin/Controllers/UsersController.ToggleLock`), enforced by an assembly reflection test |
| T-35 | T | P3 | Over-posting / mass assignment through bound models | claim check T6 | **Fixed** — actions bind view models, never entities |
| T-36 | R | P3, D1 | A user disputes a ticket change | claim check T7 | **Fixed** — `AuditService` records user, action, property, old/new value, time |
| T-37 | I | P3 attachments, `GenerateAiRoadmap` | IDOR: any logged-in user downloads an attachment by id; the roadmap endpoint loads any project for the Customer role | claim check T8, AI-03, VULN-46 | **Fixed** — `TicketAttachmentsController` enforces `ticket.CanBeViewedBy` + `IsPublic` visibility on upload, download and preview; `ProjectsController` enforces customer ownership on `Details` and `GenerateAiRoadmap` and restricts `Edit` to staff (14 unit tests) |
| T-38 | I, T | P3 views | Stored XSS: ticket prose and AI output reach the DOM, and the CSP permitted `'unsafe-inline'`/`'unsafe-eval'` in `script-src`, so injected script ran anyway | AI-01, VULN-57 | **Fixed** — `script-src` carries a per-response nonce and neither token; 31 inline handlers became dispatched `data-csp-*` actions and the one `hx-on` left is evaluated by our own listener. Residual: `style-src` keeps `'unsafe-inline'` (style attributes cannot be nonced and cannot execute script) and `img-src https:` permits beaconing |
| T-39 | I | P3 error path | Stack traces and internal details in error responses | claim check T10 | **Fixed** — developer page only in Development |
| T-40 | T, I | P3 uploads | Unvalidated uploads: the `SafeFileUpload` validator is applied nowhere, the anonymous portal writes into `wwwroot/uploads/portal`, nothing is scanned | claim check T11, VULN-48, VULN-59 | **Partial** — the validator enforces a 10 MB limit and an extension allowlist on both upload paths, **and now inspects the bytes**: content must match the extension, executable containers are refused outright, and the stored MIME type is sniffed rather than taken from the client (VULN-59). Portal uploads live under `App_Data` with generated names and unsafe types are forced to download. The serving path also re-derives the type from the stored file rather than trusting the `Documents.ContentType` column, because rows written before this change carry whatever the uploader sent. Residual: **no antivirus/signature scan** — a well-formed malicious PDF or OOXML document is still accepted |
| T-41 | D | P3 | Request flooding of ticket creation, uploads and the AI routes; rate limits cover 5 endpoints only | claim check T12, AI-07, VULN-44, VULN-45, VULN-54 | **Fixed** — every request now carries a partitioned global budget, so an endpoint cannot be un-throttled by being forgotten (39 POST actions had none); the per-action policies remain stricter. Residual: behind the tunnel the partition is the proxy address until an operator names it in `ForwardedHeaders:KnownProxies`, VULN-62 |
| T-42 | E | P3 | Missing role checks: the authenticated-user fallback is disabled in Development, and anonymous `SeedController` actions delete all users | claim check T13, VULN-11, VULN-31 | **Fixed** — both halves are closed and asserted: the fallback policy is unconditional (scorecard VULN-31) and `SeedController` carries `[Authorize(Roles = "Admin")]` with the destructive actions removed (scorecard VULN-11, whose row now fails if either the actions or the attribute returns) |
| T-43 | E | D1 | Over-privileged database account | claim check T14 | **N/A** — production runs SQLite, which has no database users; equivalent control is a non-root container and restrictive file permissions |
| T-44 | D,E | Live scan (2026-12-13) | Generated demo credentials fail the app's own password policy | VULN-21 | **Fixed** — see `../../findings-register.md` |
| T-45 | S | Live scan (2026-12-13) | Culture cookie issued without HttpOnly/SameSite | VULN-22 | **Fixed** — see `../../findings-register.md` |
| T-46 | I | Live scan (2026-12-13) | Static assets served without nosniff or CSP | VULN-23 | **Fixed** — see `../../findings-register.md` |
| T-47 | T,E | Live scan (2026-12-13) | CDN scripts loaded without Subresource Integrity | VULN-24 | **Fixed** — see `../../findings-register.md` |
| T-48 | T, E | Build → image | Container images ship base packages with published fixes never taken (218 CRITICAL/HIGH across seven images, none from our own code) | VULN-25 | **Fixed** — base patched at build; residual upstream lag recorded in `../../sca/accepted.tsv` |
| T-49 | T, E | Build → Python runtime | `agentic-service` had no dependency audit; its lock carried 97 advisories across 23 packages (`starlette`, `mcp`, `pyjwt`, `cryptography`), all with published fixes | VULN-26 | **Fixed** — lock upgraded, `bin/python-audit.sh` audits from `uv.lock`; 0 advisories |
| T-50 | E | Build → container config | Six Dockerfiles declared no `USER` (images ran as root) and one floated on `:latest`; nothing in the source shows it | VULN-27 | **Fixed** — non-root `USER` in all ten, tags pinned, accepted-list empty; gate mutation-tested |
| T-51 | S, I | F14, D1 (`odoo`) | Odoo master password left at the image default: any password posted to `/web/database/backup` is installed as the master password and then verified against itself, so an unauthenticated caller gets a full dump or can drop the ERP database | VULN-28 | **Fixed** — `ODOO_MASTER_PASSWORD` required, pinned into `odoo.conf` at start, `list_db=False`, `dbfilter` set |
| T-52 | I | P1–P5 `/metrics` | Prometheus metrics reachable without a credential on all five back-end services, published on `0.0.0.0`: counters, latencies, memory, internal names (no PII) | VULN-29 | **Fixed** — bearer token required (`METRICS_TOKEN`), Prometheus scrapes with a mounted credentials file; verified live (401/200/401) and all targets `up` |

| T-53 | D | Build → first run | The documented setup path could not produce credentials: `make secrets` died on a `#` comment inside a continued recipe, and its all-or-nothing guard left a partially initialised `.env` incomplete, so `${METRICS_TOKEN:?}` stopped `docker compose` for anyone whose `.env` predated the variable | VULN-30 | **Fixed** — logic moved to `scripts/ensure-secrets.sh`, which reconciles per variable; `bin/setup-check.py` runs both the clean and the partial path |
| T-54 | S, E | P3 `/api/v1/work-containers` | The project API carried no `[Authorize]`, and the global fallback policy was installed only outside Development — the environment the demo runs in — so project records were readable *and* writable with no credentials at all | VULN-31 | **Fixed** — fallback policy unconditional, explicit `[Authorize(Roles = "Admin,Employee")]`; verified live (anonymous 401, staff 200) and mutation-tested |
| T-55 | I | P3 error path → internet | Development adds the developer exception page, so an unfiltered exception returns type names, method names and file paths to the caller; the tunnel publishes that same stack | VULN-32 | **Fixed** — `ASPNETCORE_ENVIRONMENT` overridable and `scripts/tunnel-preflight.sh` refuses to publish a Development stack; verified live (400, `details:null`, no internals) |
| T-56 | R | Assurance, not runtime | The functional suite registers an `IAuthenticationService` stub that answers every scheme successfully, making authorization inert — so the tests covering this controller could not have detected T-54 | VULN-33 | **Fixed** — anonymous-access suite uses the real pipeline; mutation-tested (`200/404/500` when the fix is reverted) |
| T-57 | D | Build → P5 agentic sidecars | Moving the images to `USER app` (T-50) while their tmpfs data mounts stayed root-owned made the MCP server and the consumer crash-loop on `sqlite3.OperationalError: unable to open database file`: approvals and tool execution were down | VULN-34 | **Fixed** — every agentic data mount carries `uid=10001,gid=10001,mode=0700`; all three containers healthy |
| T-58 | D, E | P5 → broker | Removing the `guest` account (T-04) left the agentic trio and the seeding orchestrator authenticating as the deleted user: `ACCESS_REFUSED` in three containers and a 401 readiness probe that aborted the seed, leaving the demo empty | VULN-35 | **Fixed** — credentials bound in every consumer; `proofs/amqp-credential-check.py` asserts the structure, not the string |
| T-59 | D | Build → seeding | The seed script created `/app/data` itself; as the seeder's non-root user that failed with EACCES under `set -e`, turning a healthy seed into `Failed: 1` and a non-zero exit | VULN-36 | **Fixed** — the LiteDB directory belongs to the container that owns it; the seeder no longer creates it |
| T-60 | D | P1–P5 `/metrics` after T-54 | Making the fallback policy unconditional (T-54) put an authorization challenge in front of `/metrics`, so a valid scrape token received a 302 and Prometheus lost the target — fixing one finding silently disabled monitoring | VULN-37 | **Fixed** — the endpoint opts out and its token guard decides; measured on port 8085: `none=302 token=302` without the opt-out, `401/200/401` with it. The row that should have caught it was vacuous and has been rewritten |
| T-61 | I | Build → terminal / CI log | A make target echoed a credential value, sending it to stdout and into any captured log | VULN-38 | **Fixed** — banners name the variable, never its value; the row dry-runs every target with a canary in each credential |
| T-62 | T | P1 `/api/portal/submit` | The portal binds `WorkItemType` and the submit action discarded it, so every demande was stored with no type code and rendered as “Demande générale”: the routing and the SLA shown to the citizen were wrong | VULN-39 | **Fixed** — the action persists the posted type (trimmed, upper-cased, length-capped); verified in a browser (`Demande F6A944EA, Propreté`) |
| T-63 | I | P1 login copy | The login page and the email claimed the link "ne fonctionne qu'une seule fois". It does not: the same token verified three times. A false security claim invites a citizen to treat a reusable link as harmless once used | VULN-40 | **Fixed (copy)** — the claim is removed; single use needs a consumption store and stays a recorded gap |
| T-64 | D | P3 `/Home/AgentChat` | Requiring the key on `/agent/*` (T-26) broke the staff chat page: it called the agent directly from the browser with no credential, so the page rendered and every action returned 401. The only alternative to hand was putting the key in the page, which would have re-opened T-26 | VULN-41 | **Fixed** — `AgentProxyController` at `/api/agent/*` authorised by the staff Identity session adds the key server-side; `connect-src` narrowed to `'self'`; verified in a browser |
| T-65 | D | P3 agent chat | Every chat message returned **400 “Model override is not allowed”**: the page always sends the selected model, and the agent's caller-model allowlist was empty by default | VULN-42 | **Fixed** — `ALLOWED_LLM_MODELS` carries exactly the configured model; a streamed answer with a tool call is the evidence |
| T-66 | T | P1 `/api/portal/submit` | A citizen submission carried its own priority: the view model bound `PriorityScore` and `Submit` filed the ticket with it, so a crafted POST set its own place in the triage queue and the urgency staff saw | VULN-43 | **Fixed** — the field is unbound and every portal submission is filed at a named constant (`DefaultPortalPriorityScore = 5`); above that is a staff decision |
| T-67 | D | P3 middleware | `UseRateLimiter()` was registered before `UseRouting()`, so no endpoint was selected and no `[EnableRateLimiting]` policy was read: the login, external-submission, api and general budgets were all inert | VULN-44 | **Fixed** — the limiter runs after authorisation, `login` is partitioned per client address, budgets are configurable and an execution test proves the 429. Residual: the partition key is the connection address, which behind the tunnel is the proxy |
| T-68 | D | P3 sign-in | The sign-in page and the credential POST shared one per-address rate-limit bucket, so six reloads of `/Identity/Account/Login` spent the attempt budget and the page answered 429 to everything afterwards — a household, an office, or every citizen behind the tunnel could not sign in | VULN-51 | **Fixed** — the partition key is `address:METHOD` and page loads get 20× the attempt budget; attempts keep the configured cap |
| T-69 | D | P5 health probe → ticket API | The agent's health probe called `list_tickets(limit=1)` and reported any failure as an outage, so once the service credential was (correctly) refused that list, a healthy dependency reported itself as down | VULN-50 | **Fixed** — the probe calls the API's own unauthenticated liveness route; 5xx and network errors are failures, and a refused business call is no longer part of the question |
| T-70 | D | Detection | The review listed "no alert rules" as a weakness and left it as advice: `prometheus.yml` had no `rule_files`, so not one recommended alert had ever been evaluated | VULN-58 | **Fixed** — seven rules (target down, 5xx ratio, metrics missing, 401 spike, failed-password spike, 403 spike, 429 saturation) loaded by the running config; `bin/check-alert-rules.sh` proves each fires on its traffic shape and stays quiet below threshold, and a real 401 burst fired `AuthenticationFailureSpike` live. Residual: no Alertmanager receiver, so an alert is visible but pages nobody |
| T-71 | S, E | P3, P5 entry | `ForwardedHeaders` had both trust lists cleared, which the middleware reads as *trust every peer* rather than trust none: one header let a caller choose the client address that every rate limiter partitions on, and the code comment said the opposite | VULN-62 | **Fixed** — no named proxy switches the feature off (`ForwardedHeaders.None`); measured, a forged `X-Forwarded-For` is ignored by default and honoured only from a named proxy |
| T-72 | S, E | P4 mailing-service, P5 entry | `POST /send` mailed any recipient, subject and body with no credential, from the service's configured sender; and one shared RabbitMQ credential let any service publish `email.send` or `event.invoice.created` | VULN-63, VULN-72 | **Fixed** — the route requires a fixed-time bearer token and refuses display-name recipients; every service now holds its own broker account, scoped to its own queues with publish keys pinned by topic permission (measured live: 4/4 denials hold, 4/4 consumers under their own account). Residual closed by T-82: the relay accepts a declared event-type contract instead of anything |
| T-73 | T, I | P4 mailing-service | Transactional email HTML was assembled by interpolating broker event data raw: a citizen's ticket title reached `EmailTemplateService` through `ticket.created` and became markup in mail sent under the service's own verified sender, so a 41-character `<a href>` was a working phishing link inside a trusted notification. The Python composer in agentic-service escaped every field; the C# one escaped none | VULN-64 | **Fixed** — every string parameter of every builder is HTML-encoded (25 across 7 methods), checked by `bin/check-mail-template-escaping.py` in `just sec`; measured end to end, a title of `<img src=x onerror=alert(1)>` was delivered as `&lt;img ...&gt;`. The service also gained its first test project (51 tests) |
| T-74 | T, I | P2 invoice pipeline | Concurrent redelivery of one resolved ticket created duplicate posted invoices: the consumer starts a task per delivery, the deduplication check and the creation are check-then-act, and Odoo has no unique constraint on the `ref` field crash recovery searches | VULN-65 | **Fixed** — a refcounted per-ticket gate is taken before the check; measured 3 concurrent deliveries → 1 invoice (3 without it). Residual: per process, so two replicas would still race |
| T-75 | D, R | P2 detectability | `odoo-integration`'s test project stopped compiling in June — two `IPendingInvoiceStore` members were added and the fake was never updated — so no test in it ran for six months, and nothing constructed the invoice state machine at all | VULN-66 | **Fixed** — the fake matches the interface, the three tests that had gone stale pass, and `bin/check-odoo-tests-build.sh` compiles and runs the suite inside `just sec` |
| T-76 | T, I | P2 invoice boundary | Monetary values arrived on a broker message and were posted unvalidated: negative unit prices, €0 totals (the demo's own seeder publishes `amount: 0`), VAT typed as a percentage, four extra zeroes, with auto-posting on by default | VULN-67 | **Fixed** — the boundary validates quantity, price, VAT range, non-positive totals and a configurable ceiling before any RPC; zero is an explicit `NothingToInvoice` outcome; measured live: 0 → nothing, 150 → posted invoice, −75 → refused and dead-lettered |
| T-77 | R, D | P2 retry decisions | Retryability was inferred by substring-matching the exception message, which interpolates Odoo's own error text: a deterministic rejection containing "connection" was retried, and a genuine timeout worded differently was dead-lettered as permanent | VULN-68 | **Fixed** — `OdooException.Retryable` is set by the thrower that knows (the circuit breaker), and no message text is inspected |
| T-78 | T, I | P3 static site | nginx replaces rather than merges `add_header`, and `masala-web`'s cache location set its own `Cache-Control` — so every `/assets/*.js` and `/assets/*.css` was served with no nosniff, no X-Frame-Options and no CSP while `/` had them. The site had no CSP, no `Referrer-Policy`, no HSTS, and published its nginx version | VULN-69 | **Fixed** — the header set is repeated in every location that declares one and `server_tokens` is off; `location /health` used `add_header Content-Type` (same defect, found by the checker) and now uses `default_type`; `bin/check-web-headers.py` asserts the property and its own parse coverage |
| T-79 | T | P3 static site | `config-viewer.html` shipped on the published site and loaded `cdn.tailwindcss.com` — an unpinned in-browser compiler — plus four cdnjs resources with no `integrity`, with no CSP to constrain either. Eleven inline `onclick` handlers in the nav forced any future policy to allow `'unsafe-inline'` | VULN-70 | **Fixed** — Tailwind compiles at build time, viewer logic is a bundled module, handlers are one delegated listener over `data-` attributes, and every cdnjs resource is SRI-pinned after proving UA-invariance; `script-src` has no `'unsafe-inline'`. Verified in headless Chromium: modules and Prism execute under the policy, no violation logged |
| T-80 | T, I | P3 static site | `garamatic-web` declared no security header of any kind and published its nginx version. No server-side code and no untrusted client input, so this is missing hardening rather than an exploitable path | VULN-71 | **Fixed** — full header set at server level, nothing shadows it, `server_tokens off`, 50x page `internal`; the page was rendered under the policy with no violation |

| T-81 | S, E | P6 portal, P5 entry | `portal/nginx.conf` proxied `/api/` to the gatekeeper **and injected the machine key**, so the citizen-facing web server authenticated itself on the caller's behalf: an anonymous `POST :8093/api/ingest` published any event the caller named, and mailing-service delivered `payment.received` to the address in the payload | VULN-73 | **Fixed** — the proxy is gone, the portal holds no gatekeeper credential, and `location ^~ /api/` answers 404 instead of falling through to the SPA shell. Measured live: anonymous ingest 404, SPA 200, `/api/portal/` still gated |
| T-82 | T, S | P5 entry, P2 gatekeeper | The ingestion endpoint republished any `event_type` it was handed, deliberately ("unknown types pass through for forward-compatibility"), so a key holder could assert `payment.received` or `invoice.created` — facts only the ERP and the payment provider can know | VULN-74 | **Fixed** — `Gatekeeper:AllowedEventTypes` declares the accepted set (default: the intake contract), anything else is 400, absent and empty are distinguished, the legacy template path is bound too, and the broker's topic permission is exactly that set. Measured live: invented type 400, allowlisted 202, default profile refuses `payment.received` |

| T-83 | D, R | P7 test harness | The integration harness could not start: the `odoo` healthcheck called `wget` (absent from `odoo:17`), so `integration_runner` was never started; and `ticket-masala`/`gatekeeper-api` were given a broker host with no credentials, so ingestion could never publish. `make test` reported a dependency failure rather than a test result | VULN-75 | **Fixed** — the probe uses `curl` (verified present) and both services get the broker account; measured: 6 of 10 suites now execute where none did |
| T-84 | T | P7 test harness | The suite spoke a **retired auth model** (one shared key that *was* the identity, which AI-03 removed) and ran against **whatever images were cached**, so it neither gated the hardened contract nor could observe a fix in a service. Eleven assertions and four configuration defects were behind two reported symptoms | VULN-76 | **Fixed** — the harness mints the delegation token the issuer mints, presents it with the key, `make test` builds the stack it tests, and every probe that expects a challenge reads it with `redirect: 'manual'` |
| T-85 | D | P2 gatekeeper, P7 | `odoo-bridge`'s grant omitted `event_exchange.dlx`, but declaring a queue whose dead-letter exchange is that exchange needs write on it — so on a **cold** broker the worker died and `make up` failed, while a warm-broker proof showed every grant working | VULN-72 | **Fixed** — the grant includes the dead-letter and retry exchanges; `make up` from a recreated broker brings the worker up healthy with its queue present

T-01…T-29 come from the integration and platform analysis (§2–§3); T-30…T-43
are the core-application threats, checked claim by claim against the code in
`report/draft-claim-check.md` and numbered to match it (`T-30` = draft `T1`).

| T-86 | E | P6 agentic, P1 ticket API | The agent's REST routes forwarded **no caller identity**: AI-03 bound the delegation token on the chat, thread and approval handlers only, so `/tickets`, `/tickets/{id}`, `/tickets/{id}/resolve` and `/customers/{email}/context` reached the ticket API as a bare `Service` principal and were refused 403 — dead for the staff member they serve. The unit suite stubs the client, so no HTTP hop existed for it to see | VULN-77 | **Fixed** — the token is bound once, in a request-scoped middleware, so a new route inherits it; measured live 200 with a token, 502 key-only |
| T-87 | R | P1 ticket API | A refused state transition was reported as **500 INTERNAL_ERROR** and logged at Error. Three layers: `DomainException` had no arm in the mapping, the mapping itself was **dead** (the pipeline re-executes `/Home/Error`, a page that always answered HTML), and `TicketResult.Fail(Exception)` discarded the exception type so the controller could only guess 500 | VULN-78 | **Fixed** — one `ApiErrorMapping` table behind the handler, the page and the controller; `TicketResult` carries the exception; measured live 409 |
| T-88 | R | P6 agentic | The gateway mapper had two branches and only one translated the upstream status: a raw `httpx.HTTPStatusError` was answered **502 whatever it said**, so "this ticket does not exist" looked like a gateway fault and a retry policy would retry it forever | VULN-79 | **Fixed** — both branches share one mapper; an invoice for an unknown ticket answers 404 |
| T-89 | I, E | P1 ticket API, P3 workflow | Any signed-in customer could read, resolve with a billable amount, review, reassign and comment on another customer's ticket: the controllers required a login, not a role or ownership | VULN-81 | **Fixed** — staff role or `Ticket.CanBeViewedBy` on every ticket action; proven with two customers over HTTP. |
| T-90 | T, I | P3 ticket pages | A customer's request could set the owner, status, assignee and project the page hides, and the create page listed every customer's projects; ticket text reached staff spreadsheets as formulas | VULN-82 | **Fixed** — management fields are ignored from customers, projects are limited to their own, exports are escaped, and every route's access is declared and compared with the running app |
| T-91 | T, E | P6 agentic tools | Arguments chosen by the model could sidestep human approval: a crafted invoice id turned a payment into *post invoice*, an email grant covered any text to the recipient, and `nan` passed the threshold | VULN-83 | **Fixed** — identifiers and amounts are validated before the gate and email grants are bound to the exact message. Residual: the threshold is per call, and the requester may approve |
| T-92 | E, T | P5 gatekeeper → P2 bridge | Gatekeeper's default contract accepted `ticket.resolved`, which the bridge turns into a posted invoice from a caller-chosen amount, with no approval step | VULN-84 | **Fixed** — default intake contract is `ticket.created` only; broader lists are an explicit deployment choice |
Totals (script-checked): 92 threats — **86 fixed**, **4 partial**, **1 open**, **1 not applicable**.
All six STRIDE categories are represented (S 18, T 29, R 10, I 24, D 20, E 24;
a threat can carry more than one letter).

## 6. A functional regression the fix introduced, now repaired

Fixing T-26 (requiring the API key on `/agent/*`) broke the staff **agent chat
page** (F11): `AgentChat.cshtml` called `/agent/chat/stream` and `/agent/threads`
directly from the browser with no `Authorization` header, so every call returned
401 — the page rendered and then failed on the first action. Putting the key into
the page would have re-opened T-26 to anyone with a browser.

**Repaired (VULN-41).** `AgentProxyController` now sits at `/api/agent/*`,
`[Authorize(Roles = "Admin,Employee")]`, and adds the key server-side; the page
calls same-origin paths only. `connect-src` narrowed to `'self'`, because no
cross-origin connection is needed any more, and `window.__AGENTIC_URL__` was
removed from the layout — it advertised an agent origin to every page script.
Verified in the browser: `/api/agent/threads` → `200` for a staff session, `302`
to the login page without one, and a real streamed answer with a tool call
(`get_customer_context done`) in French over the seeded data.

While verifying, a second defect appeared: every message came back
**400 “Model override is not allowed”** (VULN-42), because the page always sends
the selected model and the agent's allowlist was empty. `ALLOWED_LLM_MODELS` now
carries exactly the configured model, so the selector works and a caller still
cannot pick an arbitrary one.
