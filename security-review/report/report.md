---
title: "Software Security — Ticket Masala"
subtitle: "Security review of a delivered application"
author: "Juan Benjumea Moreno · Charlotte Schröer"
date: "January 2027"
---

<!-- toc -->

<div class="toc">

# Contents

| Section | Page |
|:------------------------------------------------------------|-----:|
| Summary | 3 |
| 1. Introduction | 4 |
| 2. Data flow diagram | 6 |
| 3. Threat modeling | 10 |
| 4. Risk assessment | 27 |
| 5. Secure coding | 32 |
| 6. Security testing | 37 |
| 7. Dependency management (SCA) | 63 |
| 8. Secrets management | 66 |
| 9. Logging and monitoring | 68 |
| 10. What we did not apply, and why | 70 |
| 11. Conclusion | 72 |
| Team contributions | 73 |
| References | 75 |
| Appendix A — Reproducing the evidence | 76 |
| Appendix B — Verification of the first-draft mitigation claims | 78 |

</div>

<!-- /toc -->

# Summary

Ticket Masala is a ticketing application we built over two earlier courses (IT
Project, Integrations). For Software Security we reviewed the delivered
application and the services it was integrated with, applied the seven required
practices, fixed the highest-risk problems we could fix and test, and documented
the rest with a concrete recommendation.

| Practice | What we did | Main result |
|---|---|---|
| DFD + STRIDE | 3 data flow diagrams traced from code and configuration; STRIDE per element | 92 threats (14 core, 78 integration/platform): 86 fixed, 4 partial, 1 open, 1 N/A |
| Risk management | Likelihood × impact (1–4 each), four bands | Inherent, current and target rating per threat |
| Secure coding | 8 fixes implemented and tested in `agentic-service`; claims in our own draft checked against code | AI agent can no longer approve its own payments; auth fails closed |
| SAST / DAST | semgrep, ruff, ShellCheck; OWASP ZAP 2.17.1 + 15 targeted HTTP checks; nuclei 3.11.1 over the live stack | DAST confirmed the fixes at runtime and found 6 new issues; nuclei found the Odoo database-manager takeover (T-51) |
| Runtime verification | Full stack started with Docker; the citizen flow driven over HTTP | 3 defects that every static pass missed, all fixed and re-tested |
| SCA | `npm audit`, OSV for 59 NuGet packages, `pip-audit` from `uv.lock`, `trivy image`, `trivy config` | All four scans clean: JS, NuGet, Python (was 97 advisories) and images (was 218); 6 root Dockerfiles and one floating tag fixed |
| Secrets management | gitleaks over full history; compose defaults removed | Leaked API key in git history; shared keys baked into images |
| Logging & monitoring | Reviewed what is logged and what is watched | Good telemetry stack; alerting was **advice until this review made it code** (§6.17), and gaps remain in security events |

The most important lesson: our own first draft described mitigations in the
present tense that the code did not have (account lockout, a CSP that blocks
inline scripts, upload scanning). Checking every claim against the code
(Appendix B) changed 9 of 14 mitigation statements. We now separate what is
**in place** from what is **recommended** throughout this report.

# 1. Introduction

Ticket Masala is a web application for managing projects and support tickets.
Customers can create tickets for a project, project managers assign them to
employees, and the employees work on them until they are solved. Along the way,
people can leave comments on a ticket and add attachments such as screenshots.

## 1.1 Background

We first built it as a small web-based application for the IT Project course and
delivered that version in January 2026. The application was written by a
three-person team (the two of us and Maarten Gortz); this security audit is a
separate assignment, done by the two of us. At that point the goal was simply to
get a working ticket system with projects, users and roles.

In the Integrations course we kept working on the same application and connected
it to other systems and services: a citizen portal, an event ingestion API, a
message broker, an email service, an ERP for invoicing, and an AI agent. We
delivered that version in June 2026. Each new connection made the application
more useful, but it also added new places where data enters and leaves the
system.

For Software Security we used Ticket Masala as our base once more. This review
therefore comes after the project was delivered: we look back at the finished
application with a security mindset, rather than designing security in from the
start. We know the code well, which makes it easier to judge where the weak spots
are. It is also a realistic case, because the application grew over two courses
and large parts of it were written before security was something we actively
thought about.

## 1.2 Architecture

| Layer | Technology (as found in the code) |
|---|---|
| Core web application | ASP.NET Core MVC with Razor views, HTML, CSS, JavaScript |
| Backend | ASP.NET Core (C#), controllers and services; `GatekeeperApi` for event ingestion |
| Authentication | ASP.NET Core Identity, cookie authentication, four roles (Admin, Project Manager, Employee, Customer) |
| Data access / database | Entity Framework Core on **SQLite** (`appsettings.Production.json`: `/app/data/masala.db`). SQL Server is supported in code but not configured. |
| File storage | Local disk, `App_Data/Uploads` (staff attachments); `wwwroot/uploads/portal` (portal uploads) |
| Integrations | RabbitMQ, mailing service (SendGrid / SMTP), Odoo 17 ERP via `odoo-integration`, AI agent (`agentic-service`, Python FastAPI + LangGraph + MCP), local LLM (llama.cpp) or OpenRouter |
| Observability | OpenTelemetry, Prometheus, Loki + promtail, Tempo, Grafana |
| Hosting | Docker Compose (`demo/docker-compose.yml`); deployed by git push to self-hosted Debian servers behind Caddy, reachable over Tailscale |

## 1.3 Scope

**In scope:** the core application and every integration added in the
Integrations course, because that is where data crosses into and out of the
system (portal, gatekeeper, RabbitMQ, mailing, Odoo bridge, AI agent and MCP
server, monitoring stack).

**Out of scope, with reason:**

| Not covered | Why |
|---|---|
| Physical security of the hosting servers, our laptops | Not part of the software; controlled by the hosting owner |
| Internal security of SendGrid, OpenRouter, the IMAP provider | Third-party SaaS; we only assess what we send them (threat T-22) |
| Odoo 17 core code | Upstream product; assessed through our integration and its exposed ports |
| `garamatic-web`, `masala-web` business logic | Static marketing sites; covered by SCA only (section 7) |

# 2. Data flow diagram

We drew the system at two levels. Every element and flow was traced to code or
configuration (compose files, `nginx.conf`, connection strings, queue names),
not taken from the README. Full catalogue of elements and flows:
`security-review/threat-model/README.md`.

Notation: rectangles are external entities, ellipses processes, cylinders data
stores, and red dashed frames trust boundaries.

![Figure 1 — Level 0 (context): the platform and its seven external entities](../threat-model/dfd-level0.png)

<div class="landscape">
<figure>
<img src="../threat-model/dfd-level1a.png" alt="Level 1a: user, email-ingestion and AI request paths">
<figcaption>Figure 2 — Level 1a: user, email-ingestion and AI request paths (F1–F17). Trust boundaries TB1–TB4 are the red dashed frames.</figcaption>
</figure>
</div>

<div class="landscape">
<figure>
<img src="../threat-model/dfd-level1b.png" alt="Level 1b: event bus, billing, mailing and operations">
<figcaption>Figure 3 — Level 1b: event bus, billing, mailing and operations (F4–F5, F15, F18–F25).</figcaption>
</figure>
</div>

| Boundary | What it separates | Why it matters |
|:----------|:------------------------------|:----------------------------------------|
| TB1 | Internet to published container ports | Anything here is reachable from outside |
| TB2 | Internal docker network | One flat network: internal services trust each other with no segmentation |
| TB3 | Application to language model | Model output is computed from attacker-controlled text and must be treated as untrusted input |
| TB4 | Our system to third-party SaaS | Data leaves our control |

Key flows for the threat analysis:

| Flow | Path | Authentication |
|:----------|:--------------------------------------|:------------------------------|
| F1–F3 | Citizen → portal → gatekeeper / ticket-masala | Unverified email as identity; static API key baked into nginx |
| F6 | Staff → ticket-masala | Identity cookie session |
| F8 | Email sender → IMAP → ticket-masala | **None** — sender not verified |
| F9–F10 | ticket-masala → LLM → staff browser | Model output rendered as HTML |
| F11 | Staff browser → agent API | Bearer key (since this review) |
| F13, F17b | Agent / MCP → ticket-masala | One shared service key for every caller |
| F15, F18–F22 | Services to RabbitMQ | `guest:guest` |
| F24 | Operator → Grafana, RabbitMQ, Odoo consoles | Default credentials |

# 3. Threat modeling

We went through each diagram element by element and asked which STRIDE
categories applied (spoofing, tampering, repudiation, information disclosure,
denial of service, elevation of privilege), following the STRIDE-per-element
approach. That produced **92 threats**: 78 from the integrations, the platform,
the live scans, runtime verification and the build (T-01 – T-29 and T-44 – T-92)
and 14 from the core application (T-30 – T-43).

| Status | Count | Meaning |
|---|---|---|
| Fixed | 82 | Control verified in the code, or the vulnerability no longer exists |
| Partial | 4 | Some control in place; the threat is reachable through what is missing |
| Open | 1 | No control, or the control does not do what it appears to do |
| N/A | 1 | The threat does not apply to this system (T-43, SQLite) |

These are the counts at the end of this review. The statuses moved as fixes
landed: the first pass recorded 9 fixed and 23 open, and each wave below states
what it changed. A status is only raised when a check in
`security-review/proofs/scorecard.sh` or a test asserts the property, because the
recurring defect in this review was a record that outlived its code.

"Fixed" is a statement about the code we reviewed, not a claim that every
deployment is safe. The full register — every threat with its element, flow,
status and per-element STRIDE matrix — is in
`security-review/threat-model/README.md`; the file-and-line evidence for the core
threats is in `security-review/report/draft-claim-check.md`.

For each threat we separate **in place** (verified in the code) from
**recommended**. In our first draft these were mixed, and several "mitigations"
turned out not to exist.

## 3.1 Core application (T-30 – T-43)

Numbered to match the claim check: T-30 is the draft's T1, T-43 its T14.

| ID | STRIDE | Element | Threat | In place (verified) | Recommended | Status |
|:-----|:---------|:-------------|:----------------|:---------------------------|:--------------------------|:----------|
| T-30 | S | P3 login | Brute force / credential stuffing | Password policy (8+ chars, four classes); partitioned login rate limit; 5-attempt / 5-minute Identity lockout (`lockoutOnFailure: true`, VULN-47) | 2FA for Admin and PM | **Fixed** |
| T-31 | S | E2 → P3 | Session cookie theft | HttpOnly; `Secure` = `Always` in Production, `SameAsRequest` otherwise; HSTS + HTTPS redirect; absolute 12 h session cap stamped in the ticket and enforced on every request (VULN-60), so sliding renewal cannot extend a session forever; `SameSite=Strict` on the staff cookie, with the portal cookie kept `Lax` for the mailed link's cross-site first hop (VULN-61) | Name the tunnel proxy so `SameAsRequest` sees HTTPS | **Partial** |
| T-32 | S | P3 reset | Password-reset abuse | Identity single-use expiring tokens; reset page rate-limited | Require confirmed email (`RequireConfirmedEmail` is `false`) | **Fixed** |
| T-33 | T | P3 → D1 | SQL injection | EF Core + LINQ; the single raw FTS5 query passes its term as a parameter | Keep raw SQL in one reviewed repository | **Fixed** |
| T-34 | T | E2 → P3 | CSRF | `[ValidateAntiForgeryToken]` on all MVC POST actions (incl. Admin `UsersController.ToggleLock`, VULN-49) enforced by assembly reflection test; `SameSite=Lax` | — | **Fixed** |
| T-35 | T | P3 | Over-posting | View models; no action binds an entity directly | — | **Fixed** |
| T-36 | R | P3, D1 | User denies a ticket change | `AuditService` records user, action, property, old/new value, time | Make audit rows append-only | **Fixed** |
| T-37 | I | P3 attachments, AI roadmap | IDOR: another customer's data by id | `CanView` on ticket detail and AI summary; `CanBeViewedBy` + `IsPublic` on attachment upload/download/preview; `CanAccessProject` on `Details`/`GenerateAiRoadmap` and staff-only `Edit` (VULN-46, 14 unit tests) | — | **Fixed** |
| T-38 | I, T | P3 views | Stored XSS in ticket prose and AI output | Razor encoding for prose; AI output sanitised at all three sinks (AI-01); CSP carries a per-response nonce with no `'unsafe-inline'`/`'unsafe-eval'` and 31 inline handlers became dispatched actions (VULN-57) | `img-src https:` still permits beaconing; `style-src` keeps `'unsafe-inline'` | **Fixed** |
| T-39 | I | P3 errors | Stack traces in production | Developer page only in Development | — | **Fixed** |
| T-40 | T, I | P3 uploads | Harmful or oversized uploads | `SafeFileUpload` (10 MB + extension allowlist) enforced on portal and ticket attachments, and the **bytes are inspected**: content must match the extension, executable containers are refused, and the stored MIME type is sniffed instead of taken from the client (VULN-48, VULN-59); portal uploads under `App_Data` with generated names; `Preview` forces download for unsafe types; `Preview`/`Download` re-derive the type from the stored file rather than trusting the column (pre-fix rows carry the uploader's claim) | Antivirus / signature scanning of a well-formed malicious document | **Partial** |
| T-41 | D | P3 | Request flooding | A partitioned global budget on every request (VULN-54), plus stricter per-action limits on ticket creation, uploads, portal submission and the AI routes (VULN-44, VULN-45) | — | **Fixed** — no endpoint can be left un-throttled by omission; 39 `[HttpPost]` actions had no limit before the global limiter. Residual: behind the tunnel the partition is the proxy address until it is named in `ForwardedHeaders:KnownProxies` |
| T-42 | E | P3 | Missing role checks | Fallback policy unconditional (VULN-31); `SeedController` carries `[Authorize(Roles = "Admin")]` with the destructive actions removed (VULN-11, scorecard-asserted) | — | **Fixed** |
| T-43 | E | D1 | Over-privileged database account | **N/A**: production runs SQLite, which has no database users | Equivalent control: non-root container user, restrictive permissions on `/app/data` | **N/A** |

## 3.2 Integrations and platform (T-01 – T-29)

| ID | STRIDE | Element / flow | Threat | Finding | Status |
|:-----|:---------|:---------------|:---------------------------------------------|:----------------|:---------|
| T-01 | S | E1, F1, F3 | A citizen "logs in" by typing any email; the portal fetches that address's tickets | VULN-04 | **Fixed** |
| T-02 | S | F2, P2 | `demo-api-key` baked into the public nginx image | VULN-05 | **Fixed** |
| T-03 | S, E | F13, F17b | Every agent and MCP call reaches ticket-masala with one shared key; no end-user identity reaches the tools | AI-03, VULN-50 | **Fixed** — every tool call carries a signed subject |
| T-04 | S, E | F24, P10 | Default admin credentials on Grafana, RabbitMQ and Odoo | VULN-07 | **Fixed** |
| T-05 | S, R | F8, E3 | Forged `From:` creates a ticket in someone else's name (no SPF/DKIM/DMARC check) | new, VULN-55 | **Fixed** — `Authentication-Results` is evaluated (aligned `dmarc=pass`, or `spf=pass` + `dkim=pass`), sender domains are allow-listed, the headerless forged case fails closed, and the ticket is owned by the sender's own account |
| T-06 | S | P4 `/approvals/{id}/approve` | Approver identity comes from a client-supplied `X-Approver-Id` header | DAST D-15, VULN-52 | **Fixed** — approve and reject take the approver from the delegated subject; the header is deleted, a key-only caller gets 403, and a rejection records `rejected_by` |
| T-07 | T | F8 → F9 → F10 | Prompt injection steers the AI summary; output rendered through `marked` into `innerHTML` | AI-01, AI-05 | **Partial** — output sanitised (DOMPurify allowlist) and captured text framed as data; steering remains |
| T-08 | T, E | P4 tools | Agent could approve its own payments and reuse a grant for any amount | AI-02 | **Fixed** |
| T-09 | T | P4, D2 | Client-chosen threads are replayed into later prompts | AI-04 | **Fixed** |
| T-10 | T | P3 triage | Keywords in ticket prose raise priority and trigger auto-dispatch | AI-08, VULN-43 | **Fixed** — prose-derived priority capped at Medium; dispatch driven by enrichment type |
| T-11 | S, T, E | D3, all AMQP flows | RabbitMQ `guest:guest` on a published port: forged invoice or email events | VULN-07, VULN-14 | **Fixed** |
| T-12 | T | P3 | `domainId` concatenated into a file path | VULN-12 | **Fixed** |
| T-13 | T | Build | Image tags and submodule refs can move between builds | VULN-17 | **Fixed** — 33 compose images and Dockerfile bases pinned to index digests, gated offline by `bin/pin-images.py --check`; no submodule declares `branch`. Residual: refreshes are a deliberate act, not an automatic one |
| T-14 | R | P4, D2, D5 | Successful agent tool calls leave no structured audit record | AI-09, VULN-53 | **Fixed** — every tool call writes `agent.tool_call` with subject, thread, tool, argument names and outcome; recorded on the async path LangGraph actually uses |
| T-15 | R, T | D5 | `X-Request-ID` echoed into logs unvalidated | DAST-05 | **Fixed** |
| T-16 | I | Repository | OpenAI API key in git history | VULN-01 | Open |
| T-17 | I | P1 bundle | `VITE_PORTAL_SECRET` compiled into the browser bundle | VULN-03 | **Fixed** |
| T-18 | I | P4 tools, P3 roadmap | Cross-tenant read: tools take the customer email from the model; the roadmap has no ownership check | AI-03, VULN-46, VULN-50 | **Fixed** — roadmap ownership enforced; the agent is staff-only and every call is attributable |
| T-19 | I | P3, P4, P10, F25 | Wildcard CORS; public `/metrics` and `/docs`; missing security headers | VULN-08, VULN-15, VULN-29, DAST-01..06 | **Fixed** — CORS restricted, headers added and measured live, `/docs` key-gated, `/metrics` token-gated; peer reachability accepted |
| T-20 | I | P4 errors | Raw exception text in streaming error events | AI-09 | **Fixed** |
| T-21 | I | Repository | Committed `.vs/` artefacts including session keys | VULN-13 | **Fixed** |
| T-22 | I | F12' | Ticket and customer data sent to a third-party LLM provider | VULN-56 | **Partial** — the provider defaults to the local server; a hosted one is refused unless `ALLOW_THIRD_PARTY_LLM` acknowledges it, and what it receives has emails, phone numbers and IBANs replaced. Residual: the acknowledgement is an operator assertion, and ticket prose is still operational content |
| T-23 | D | P3, P4, P11 | Unbounded LLM use: no recursion limit, caller-chosen model, no rate limits | AI-07, VULN-44 | **Fixed** — recursion limit, model allowlist and cache cap; the AI endpoints carry a budget that fires |
| T-24 | D | P3 | `HtmlSanitizer` 9.0.892 CSS-removal DoS | VULN-10 | **Fixed** |
| T-25 | D, E | P3 | Anonymous `SeedController` deletes users and resets the database | VULN-11 | **Fixed** |
| T-26 | E | P4 | `/agent/*` exempt from authentication; an empty key disabled auth entirely | VULN-02, VULN-06 | **Fixed** |
| T-27 | E | P5, F17 | MCP server with a default key, failing open, every write tool exposed | AI-06 | **Fixed** |
| T-28 | E | TB2 | One flat network: any container reaches every store and admin plane | VULN-14 | **Fixed** |
| T-29 | S | P3 | Email confirmation not required for accounts | VULN-16 | **Fixed** |

## 3.3 Live-scan, runtime, and build findings (T-44 – T-92)

These five were not visible to any static pass. They came from running the stack,
scanning it with ZAP, and trying to log in.

| ID | STRIDE | Element / flow | Threat | Finding | Status |
|---|---|---|---|---|---|
| T-44 | D, E | P3 seeding | Generated demo credentials are rejected by the application's own password policy: `openssl rand -hex 16` has no uppercase letter and no symbol, so Identity refuses every seeded account and the stack starts with **zero** users while the seeder logs success | VULN-21 | **Fixed** |
| T-45 | S | P3 `Culture/SetCulture` | The culture cookie was written from an unvalidated query parameter, without `HttpOnly` or `SameSite` (ZAP 10010/10054) | VULN-22 | **Fixed** |
| T-46 | I | P1 static assets | The nginx asset `location` set its own `add_header`, and nginx does not merge them, so every `/assets/*.js` and `.css` shipped with no `nosniff`, no CSP and no `X-Frame-Options` | VULN-23 | **Fixed** |
| T-47 | T, E | Build → P1, P3 | Seven CDN resources from four origins, only one with `integrity`: a compromised CDN delivers arbitrary script to staff sessions | VULN-24 | **Fixed** |
| T-48 | T, E | Build → container image | Base images shipped 218 CRITICAL/HIGH advisories with published fixes never taken — none of them from our source code | VULN-25 | **Fixed** |
| T-49 | T, E | Build → Python runtime | `agentic-service` had no dependency audit; its lock carried 97 advisories across 23 packages (`starlette`, `mcp`, `pyjwt`, `cryptography`), every one with a published fix | VULN-26 | **Fixed** |
| T-50 | E | Build → container config | Six Dockerfiles declared no `USER`, so the images ran as root; one floated on `:latest`. Nothing in the source shows either | VULN-27 | **Fixed** |
| T-51 | S, I | F14, D1 (`odoo`) | Odoo's master password left at the image default. The unauthenticated `/web/database/*` controllers install the posted password as the master password and then verify against it, so any non-empty value returns a full dump | VULN-28 | **Fixed** |
| T-52 | I | P1–P5 `/metrics` | Prometheus metrics readable without a credential on all five back-end services, published on `0.0.0.0` | VULN-29 | **Fixed** |
| T-53 | D | Build → first run | The documented setup path could not produce credentials: `make secrets` died on a `#` comment inside a continued recipe, and its all-or-nothing guard left a partially initialised `.env` incomplete | VULN-30 | **Fixed** |
| T-54 | S, E | P3 `/api/v1/work-containers` | The project API carried no `[Authorize]`, and the global fallback policy was installed only outside Development — which is the environment the demo runs in — so project records were readable *and* writable with no credentials | VULN-31 | **Fixed** |
| T-55 | I | P3 error path → internet | Development adds the developer exception page, so an unfiltered exception returns type names, method names and file paths to the caller; the tunnel publishes that same stack | VULN-32 | **Fixed** |
| T-56 | R | Assurance, not runtime | The functional suite registers an `IAuthenticationService` stub that answers every scheme successfully, making authorisation inert, so the tests covering this controller could not have detected T-54 | VULN-33 | **Fixed** |
| T-57 | D | Build → P5 agentic sidecars | Moving the images to `USER app` (T-50) while their tmpfs data mounts stayed root-owned made the MCP server and the consumer crash-loop on `unable to open database file`: approvals and tool execution were down | VULN-34 | **Fixed** |
| T-58 | D, E | P5 → broker | Removing the `guest` account (T-04) left the agentic trio and the seeding orchestrator authenticating as the deleted user: `ACCESS_REFUSED` and a readiness probe that aborted the seed, so the demo started empty | VULN-35 | **Fixed** |
| T-59 | D | Build → seeding | The seeder created `/app/data` as a non-root user, failed with EACCES under `set -e`, and reported a healthy seed as failed | VULN-36 | **Fixed** |
| T-60 | D | P1–P5 `/metrics` after T-54 | Making the fallback policy unconditional put an authorisation challenge in front of `/metrics`, so a valid scrape token received a 302 and Prometheus lost the target | VULN-37 | **Fixed** |
| T-61 | I | Build → terminal / CI log | A make target echoed a credential value, sending it to stdout and into any captured log | VULN-38 | **Fixed** |
| T-62 | T | P1 `/api/portal/submit` | The form binds `WorkItemType` and the submit action discarded it, so every demande was stored untyped and shown as “Demande générale” whatever service the citizen chose — wrong routing, wrong SLA | VULN-39 | **Fixed** |
| T-63 | I | P1 login copy | The login page and the email claimed the link "ne fonctionne qu'une seule fois"; the same token verified three times | VULN-40 | **Fixed (copy)** |
| T-64 | D | P3 `/Home/AgentChat` | Requiring the key on `/agent/*` broke the staff chat page: it called the agent from the browser with no credential, so the page rendered and every action returned 401 | VULN-41 | **Fixed** |
| T-65 | D | P3 agent chat | Every chat message returned **400 “Model override is not allowed”**: the page always sends the selected model and the allowlist was empty | VULN-42 | **Fixed** |
| T-66 | T | P1 `/api/portal/submit` | A citizen submission carried its own priority: the view model bound `PriorityScore` and `Submit` filed the ticket with it | VULN-43 | **Fixed** |
| T-67 | D | P3 middleware | `UseRateLimiter()` was registered before `UseRouting()`, so no endpoint was selected and no policy was read: every budget was inert | VULN-44 | **Fixed** |
| T-68 | D | P3 sign-in | The sign-in page and the credential POST shared one per-address rate-limit bucket, so a handful of reloads left the form answering 429 to everyone at that address | VULN-51 | **Fixed** |
| T-69 | D | P5 health probe | The agent's health probe reported any failure of `list_tickets(limit=1)` as an outage, so a correctly refused service list made a healthy dependency report itself down | VULN-50 | **Fixed** — the probe calls the API's unauthenticated liveness route; 5xx and network errors are failures |
| T-70 | D | Detection | The review's alert recommendations were prose: `monitoring/prometheus/prometheus.yml` carried no `rule_files`, so Prometheus had never evaluated a single rule and nothing would have said a service had stopped answering | VULN-58 | **Fixed** — seven rules loaded by the running config; a promtool unit test asserts each fires on the traffic shape it is written for and stays quiet below it; a real 401 burst fired `AuthenticationFailureSpike`. Residual: no Alertmanager receiver |
| T-71 | S, E | P3/P5 entry | The forwarded-header trust lists were cleared and the comment claimed that silenced `X-Forwarded-For`; an empty list means trust every peer, so a caller chose the address the rate limiters partition on | VULN-62 | **Fixed** |
| T-72 | S, E | P4 mailing-service, P5 entry | `POST /send` mailed any recipient, subject and body with no credential, from the service's configured sender — an open relay once a SendGrid key is set; and one shared broker credential let any service publish `email.send` or a forged invoice event | VULN-63, VULN-72 | **Fixed** |
| T-73 | T, I | P4 mailing-service | Transactional email HTML interpolated broker event data raw, so a citizen's ticket title became markup in mail sent under the service's own verified sender | VULN-64 | **Fixed** |
| T-74 | T, I | P2 invoice pipeline | Concurrent redelivery of one resolved ticket created duplicate posted invoices — the consumer starts a task per delivery, deduplication and creation are check-then-act, and Odoo has no unique constraint on `ref` | VULN-65 | **Fixed** |
| T-75 | D, R | P2 detectability | The invoice test project stopped compiling in June and nothing constructed the state machine, so the money path had no working tests | VULN-66 | **Fixed** |
| T-76 | T, I | P2 invoice boundary | Monetary values arrived on a broker message and were posted unvalidated: negative prices, €0 totals, VAT typed as a percentage | VULN-67 | **Fixed** |
| T-77 | R, D | P2 retry decisions | Retryability was inferred from words in an exception message that carries Odoo's own error text | VULN-68 | **Fixed** |
| T-78 | T, I | P3 static site | nginx replaces rather than merges `add_header`, so `masala-web`'s cache location dropped every security header from its JavaScript and CSS; the site had no CSP, no `Referrer-Policy`, no HSTS and published its version | VULN-69 | **Fixed** |
| T-79 | T | P3 static site | `masala-web/config-viewer.html` loaded an unpinned in-browser Tailwind compiler and four cdnjs resources with no `integrity`, with no CSP to constrain them; 12 inline handlers forced any policy to allow `'unsafe-inline'` | VULN-70 | **Fixed** |
| T-80 | T, I | P3 static site | `garamatic-web` declared no security header of any kind and published its nginx version | VULN-71 | **Fixed** |
| T-81 | S, E | P6 portal, P5 entry | `portal/nginx.conf` proxied `/api/` to the gatekeeper **and injected the machine key**, so the citizen-facing web server authenticated itself for the caller: an anonymous `POST :8093/api/ingest` published any event the caller named, and mailing-service delivered `payment.received` to the address in the payload | VULN-73 | **Fixed** |
| T-82 | T, S | P5 entry, P2 gatekeeper | The ingestion endpoint republished any `event_type` it was handed, so a key holder could assert `payment.received` or `invoice.created` — facts only the ERP and the payment provider can know | VULN-74 | **Fixed** |

| T-83 | D, R | P7 test harness | The integration harness **could not start**: the `odoo` healthcheck called `wget`, absent from `odoo:17`, and two services were given a broker host with no credentials — so `make test` printed a dependency failure and never ran a test | VULN-75 | **Fixed** |
| T-84 | T | P7 test harness | The suite authenticated with one shared key that *was* the identity (removed by AI-03) and ran against whatever image was cached, so it neither gated the hardened contract nor could observe a service fix | VULN-76 | **Fixed** |
| T-85 | D | P2 gatekeeper, P7 | `odoo-bridge`'s grant omitted `event_exchange.dlx`, and declaring a queue bound to it needs write on it — so a cold broker left the worker dead and `make up` failing, while a warm-broker proof showed every grant working | VULN-72 | **Fixed** |
| T-86 | E | P6 agentic, P1 ticket API | The agent's REST routes forwarded no caller identity, so the ticket API answered them as a bare `Service` and refused with 403 — dead for the staff member they serve | VULN-77 | **Fixed** |
| T-87 | R | P1 ticket API | A refused state transition was answered 500 and logged at Error: `DomainException` had no arm, the mapping was never invoked, and the lifecycle result discarded the exception type | VULN-78 | **Fixed** |
| T-88 | R | P6 agentic | The gateway mapper had two branches and only one translated the upstream status, so an unknown ticket looked like a gateway fault | VULN-79 | **Fixed** |
| T-89 | I, E | P1 ticket API, P3 workflow | Any signed-in customer could read, resolve with a billable amount, review and reassign another customer's ticket: the controllers required a login, not a role or ownership | VULN-81 | **Fixed** — found and fixed on 2026-12-24 |
| T-90 | T, I | P3 ticket pages | A customer's request could set the owner, status, assignee and project the page hides; the create page listed every customer's projects; ticket text reached staff exports as formulas | VULN-82 | **Fixed** — found and fixed on 2026-12-24 |
| T-91 | T, E | P6 agentic tools | Arguments chosen by the model could sidestep human approval: a crafted invoice id turned a payment into *post invoice*, an email grant covered any text, and `nan` passed the threshold | VULN-83 | **Fixed** — found and fixed on 2026-12-24 |
| T-92 | E, T | P5 gatekeeper → P2 bridge | Gatekeeper's default contract accepted `ticket.resolved`, which the bridge turns into a posted invoice from a caller-chosen amount, with no approval step | VULN-84 | **Fixed** — found and fixed on 2026-12-24 |

# 4. Risk assessment

To decide which threats to deal with first, we scored each one on likelihood and
impact. We based this on the OWASP Risk Rating Methodology, where risk =
likelihood × impact, which is also the basis of NIST SP 800-30. OWASP rates each
factor from 0 to 9; because the assignment asks for four levels, we simplified
both factors to a scale from 1 to 4.

| Score | Likelihood | Impact |
|---|---|---|
| 1 | Rare: insider access or a very unusual flaw | Minor: no data exposed, quick recovery |
| 2 | Possible: needs skill and a specific weakness | Moderate: one user's data exposed, or a short outage |
| 3 | Likely: a well-known technique against a common weakness | Major: data of many users exposed or changed |
| 4 | Almost certain: automated tools or a trivial attack | Severe: full compromise, admin takeover, GDPR breach |

Bands: **1–3 Low**, **4–6 Medium**, **8–9 High**, **12–16 Critical**.

Every threat is rated three times: **inherent** (no controls), **current** (the
controls verified in the code today) and **target** (after our
recommendations). Earlier drafts gave only "after mitigation" and assumed
controls that were not there; the *current* column is what changed. All 92
ratings are in `security-review/risk-matrix.md`, generated by
`bin/risk-matrix.py` from the same table as Figure 4, and that script fails if
the IDs or statuses disagree with the register.


Current distribution: **0 Critical, 2 High, 20 Medium, 65 Low, 1 not applicable.** The Critical and High rows:

| ID | Threat | Treatment | Inherent | Current | Current | Target | Target |
|:-----|:----------------------------|:--------------------|:-----------|:-----------|:-----------|:-----------|:-----------|
| T-28 | One flat network | Reduce (segmented) | 3×4=12 | 2×4=8 | High | 1×4=4 | Medium |
| T-40 | Unvalidated uploads | Reduce | 3×4=12 | 1×4=4 | Medium | 1×4=4 | Medium |
| T-38 | Stored XSS in ticket prose and AI output | Reduce | 3×3=9 | 1×3=3 | Low | 1×3=3 | Low |
| T-16 | API key in git history | Reduce, residual accepted | 3×3=9 | 3×3=9 | High | 1×3=3 | Low |
| T-18 | Cross-tenant read via tools and roadmap | Reduce | 3×3=9 | 1×3=3 | Low | 1×3=3 | Low |
| T-07 | Prompt injection into rendered output | Reduce, residual accepted | 3×3=9 | 2×3=6 | Medium | 2×2=4 | Medium |
| T-47 | CDN scripts without SRI | Reduce | 3×3=9 | 1×3=3 | Low | 1×3=3 | Low |
| T-51 | Odoo master password at the image default | Reduce | 4×4=16 | 1×4=4 | Medium | 1×4=4 | Medium |
| T-52 | `/metrics` without a credential | Reduce (token) | 3×1=3 | 1×1=1 | Low | 1×1=1 | Low |
| T-53 | Setup path could not generate credentials | Reduce (script + check) | 3×2=6 | 1×2=2 | Low | 1×2=2 | Low |
| T-54 | Anonymous full CRUD on the project API | Reduce (attributes + unconditional fallback) | 4×4=16 | 1×4=4 | Medium | 1×4=4 | Medium |
| T-55 | Stack traces to unauthenticated callers | Reduce (environment + publish gate) | 3×2=6 | 1×2=2 | Low | 1×2=2 | Low |
| T-56 | Authorisation-inert test harness | Reduce (test without the auth stub) | 2×2=4 | 1×2=2 | Low | 1×2=2 | Low |
| T-30 | Brute force with lockout switched off | Reduce | 3×4=12 | 1×4=4 | Medium | 1×4=4 | Medium |
| T-42 | Missing role checks | Reduce | 3×4=12 | 1×4=4 | Medium | 1×4=4 | Medium |
| T-03 | Confused deputy: shared agent key | Reduce | 3×4=12 | 1×4=4 | Medium | 1×4=4 | Medium |
| T-68 | Sign-in page reloads spent the attempt budget | Reduce | 3×2=6 | 1×2=2 | Low | 1×2=2 | Low |
| T-69 | Health probe read a refused list as an outage | Reduce | 2×2=4 | 1×2=2 | Low | 1×2=2 | Low |
| T-70 | No alert rules loaded | Reduce (rules + unit test) | 3×2=6 | 1×2=2 | Low | 1×2=2 | Low |
| T-71 | Forwarded headers trusted from any peer | Reduce (switch off with no proxy named) | 3×3=9 | 1×3=3 | Low | 1×3=3 | Low |
| T-72 | `/send` relayed mail for anyone who asked | Reduce (token + address guard) | 4×4=16 | 1×4=4 | Medium | 1×4=4 | Medium |
| T-73 | Email HTML built from unescaped event data | Reduce (encode every parameter) | 3×3=9 | 1×3=3 | Low | 1×3=3 | Low |
| T-74 | Duplicate posted invoices for one resolution | Reduce (per-ticket gate) | 4×4=16 | 1×4=4 | Medium | 1×4=4 | Medium |
| T-75 | Invoice tests did not compile for six months | Reduce (build gate in `just sec`) | 3×3=9 | 1×3=3 | Low | 1×3=3 | Low |
| T-76 | Unvalidated money posted to the ledger | Reduce (boundary validation) | 4×3=12 | 1×3=3 | Low | 1×3=3 | Low |
| T-77 | Retry decided by message wording | Reduce (typed flag) | 3×2=6 | 1×2=2 | Low | 1×2=2 | Low |
| T-78 | masala-web assets served with no security header | Reduce (repeat headers) | 3×2=6 | 1×2=2 | Low | 1×2=2 | Low |
| T-79 | Unpinned compiler and SRI-less CDN scripts | Reduce (build-time CSS, SRI, CSP) | 3×3=9 | 1×3=3 | Low | 1×3=3 | Low |
| T-80 | garamatic-web served no security headers | Reduce (header set) | 2×2=4 | 1×2=2 | Low | 1×2=2 | Low |
| T-81 | Portal published a machine credential | Eliminate (no proxy, no key) | 4×2=8 | 1×2=2 | Low | 1×2=2 | Low |
| T-82 | Ingestion accepted any event type | Reduce (declared contract) | 3×2=6 | 1×2=2 | Low | 1×2=2 | Low |

| T-83 | Harness could not start | Repair (probe binary, credentials) | 3×3=9 | 1×3=3 | Low | 1×3=3 | Low |
| T-84 | Assertions predate the hardening | Repair (mint a delegated identity; build the stack tested) | 3×2=6 | 1×2=2 | Low | 1×2=2 | Low |
| T-85 | Grant omitted the dead-letter exchange | Repair (add to the write pattern) | 3×3=9 | 1×3=3 | Low | 1×3=3 | Low |
| T-86 | Agent REST routes shed the caller | Repair (bind at the edge) | 2×3=6 | 1×3=3 | Low | 1×3=3 | Low |
| T-87 | Domain refusal answered 500 | Repair (one mapping table) | 2×3=6 | 1×2=2 | Low | 1×2=2 | Low |
| T-88 | One mapper branch discarded the status | Repair (share the mapper) | 2×2=4 | 1×2=2 | Low | 1×2=2 | Low |
| T-89 | Customer acts on another customer's ticket | Reduce (role or ownership on every action) | 4×4=16 | 1×4=4 | Medium | 1×4=4 | Medium |
| T-90 | Customer sets hidden ticket fields | Reduce (ignore them server-side; declare every route's access) | 3×3=9 | 1×3=3 | Low | 1×3=3 | Low |
| T-91 | Tool arguments sidestep approval | Reduce (validate before the gate; bind grants to content) | 3×4=12 | 1×4=4 | Medium | 1×4=4 | Medium |
| T-92 | Intake declares a ticket resolved | Reduce (intake contract is ticket.created only) | 3×4=12 | 1×4=4 | Medium | 1×4=4 | Medium |
<div class="landscape">
<figure>
<img src="risk-matrix.png" alt="Risk matrix, current ratings">
<figcaption>Figure 4 — Likelihood × impact matrix for the 92 threats, current ratings. Each cell lists the threats rated there and the cell's score.</figcaption>
</figure>
</div>

**Treatment.** Every row above is *reduced* by a recommendation in §5.3 or §8. We
chose not to *transfer* any risk: a course project has no insurer or contractual
cover to transfer to. We *avoid* one exposure rather than reduce it: sending
ticket data to a third-party model (T-22) is avoided by keeping the local model
the default. Two rows accept a residue the planned fix does not remove: T-16
(revoking the key does not un-leak it from history) and T-07 (no complete defence
exists against a model being persuaded). T-28 carries a residue of a different
kind: three networks stop lateral movement, but a shared container runtime is
still one host.

**Reading the result.** Two risks are Critical *today*, and both are about
identity rather than secrets: the portal accepts a typed email as proof of who
the citizen is (T-01), and uploads are unvalidated (T-40). Both need a design
change we did not make — a verified session and a real upload validator — and
both are listed in §5.3. Every other risk that started Critical — default admin
credentials (T-04), the flat network (T-28), the unauthenticated `/agent/*` and
MCP endpoints (T-26, T-27), the agent approving its own payments (T-08), the
static gatekeeper key in the nginx image (T-02), the anonymous `SeedController`
(T-25) and the secret shipped to the browser (T-17) — is now Medium or Low
because we fixed and verified it. `just sec` reports 1 open finding, down from 17.

**Accepted residual risk.** Some targets stay Medium because impact cannot be
reduced, only likelihood (T-30: a successful admin takeover is still severe).
T-41 stays Medium: in-app rate limiting cannot stop a distributed attack. T-07 stays Partial because no sanitiser can be shown
complete, and T-38 keeps two residues (no script execution, but `style-src`
inline styles and `img-src https:` beaconing remain). T-22 (ticket text leaves the premises for a third-party
model) is half code and half contract: the code now defaults to the local model,
refuses a hosted provider without an explicit acknowledgement and replaces direct
identifiers before anything leaves (VULN-56), but whether a data processing
agreement covers the remaining content is the data controller's decision, not a
patch. We accept these and rely on monitoring (§9).

# 5. Secure coding

## 5.1 Principles we applied

| Principle | Where it shows |
|---|---|
| **Fail closed** | Missing API key now refuses requests (503) instead of allowing all |
| **Least privilege** | MCP server exposes read-only tools by default; write tools need an explicit flag |
| **Never trust the model** | The LLM proposes; the backend decides. Approvals are bound to action and amount and can only be granted out of band by a human |
| **Complete mediation** | Every financial and outbound tool is checked at both the tool layer and the service layer |
| **Defence in depth** | Approval check in the interceptor *and* in `GaramaticService` |
| **Secure defaults** | No default secrets in compose files; empty CORS allow-list by default |
| **Minimal disclosure** | Error responses return a generic message and a request id; details only in debug |

## 5.2 Implemented and tested (agentic-service)

We implemented fixes in the service where we could also run the tests: the
Python `agentic-service` (264 tests passed at this stage; the suite grew to 333
by §11; 12 regression proofs pass).

**1. Approval bound to action and amount, single use (T-08 / AI-02).**
Before, a human-approval grant was checked by status and expiry only, and the
model itself could approve requests through an `approve_request` tool.

```python
# before — approval.py
async def is_approved(self, approval_id: str) -> bool:
    ... SELECT status, expires_at FROM approvals WHERE id = ?
```

```python
# after — approval.py: atomic, bound, single-use
UPDATE approvals SET status = 'consumed', consumed_at = ?
WHERE id = ? AND status = 'approved'
  AND action = ?
  AND (? IS NULL OR estimated_amount >= ?)
```

`approve_request` was removed from the model's tool set; approval happens only
through `POST /approvals/{id}/approve`, and the approver is recorded.
`create_invoice`, `post_invoice`, `register_payment` and `send_email` now require
approval at both the interceptor and the service layer.

**2. Authentication fails closed and compares in constant time (T-26, T-27 / VULN-02, VULN-06, VULN-18).**

```python
# before — api.py
if request.url.path.startswith("/agent/"):      # whole agent API exempt
    return await call_next(request)
if not expected:                                # no key configured → allow all
    return await call_next(request)
if token != expected: ...                       # timing-dependent comparison
```

```python
# after — api.py (same pattern in the MCP server)
if not expected:
    return JSONResponse(status_code=503,
        content={"error": "API authentication is not configured"})
if not token or not hmac.compare_digest(token, expected):
    return JSONResponse(status_code=401, content={"error": "Invalid or missing API key"})
```

**3. MCP server: read-only by default, internal only (AI-06).** Write tools are
registered only when `MCP_ALLOW_WRITES=true`; the compose files no longer publish
the MCP port.

**4. No default secrets (secrets management, §8).**

```yaml
# before — demo/docker-compose.yml
- API_KEY=${AGENTIC_API_KEY:-garamatic-agentic-secret-key}
# after — compose refuses to start without a real value
- API_KEY=${AGENTIC_API_KEY:?AGENTIC_API_KEY must be set}
```

**5. CORS:** default allow-list is empty; credentials are never combined with `*`.

**6. Bounded LLM use (T-23 / AI-07):** explicit LangGraph `recursion_limit` (6),
model override only from an allow-list, agent cache capped at 20.

**7. No raw exception text to clients (AI-09):** streaming errors now return
`"Agent failed"` plus a request id.

**8. Approver identity recorded (AI-09, VULN-52):** `approver_id` and
`rejected_by` columns, both taken from the delegated subject; a caller that
presents only the shared key is refused with `403`.

**Evidence:** `agentic-service/tests/test_approval_security.py`,
`agentic-service/tests/test_auth_security.py`, `agentic-service/tests/test_ai07_bounds.py`; `security-review/proofs/`
(regression tests that first reproduced each bug, then were flipped to assert
the fix).

## 5.3 ticket-masala: what we applied, what we only recommend

We installed the .NET 10 SDK and built the solution. It compiles with **0 errors**
and **452 tests pass** (73 domain, 379 web; 523 by the final snapshot, §11). That is worth stating plainly because
the earlier draft of this report could not say it: the C# was applied but never
compiled, which is how a security change quietly fails to work.

Installing the SDK immediately paid for itself — the first `dotnet build` failed
with `NU1605: package downgrade` in four projects, because the earlier dependency
bump moved `Microsoft.AspNetCore.Identity.EntityFrameworkCore` to 10.0.16 while
the rest of the EF Core family stayed at 10.0.7. Fixing it meant moving all 21
package references together, which is the correct fix and one no amount of
reading would have produced.

| Fix | Change | Threat | Status |
|:------------|:-------------------------------------------------------------|:-------|:-------|
| Remove seed endpoints | `[Authorize(Roles="Admin")]`; `DeleteAllUsers` and `ResetDatabase` deleted; `RunSeed` now `POST` + anti-forgery | T-42 | applied |
| Restrict CORS | `Cors:AllowedOrigins` allowlist instead of `AllowAnyOrigin/AnyMethod/AnyHeader` | T-19 | applied |
| Path validation | Segment regex + `Path.GetFullPath` containment in `ModelPersistenceService` | T-12 | applied |
| Dependency bumps | `HtmlSanitizer` 9.0.967, `Identity.EntityFrameworkCore` 10.0.16 | T-24 | applied, OSV-verified |
| Require confirmed email | `SignIn.RequireConfirmedEmail = true` | T-29 | applied |
| Portal secret fails closed | `ValidatePortalSecret` returns `false` when `Portal:Secret` is unset; `FixedTimeEquals` | T-01 | applied, tested |
| Verified portal session | Magic link → `PortalSessionService` (HMAC) → HttpOnly cookie; tickets read the cookie | T-01 | applied, 15 tests |
| Random portal customer password | 32 random bytes instead of the literal `Portal@123` | T-04 | applied |
| Turn on lockout | `lockoutOnFailure: true` in `Login.cshtml.cs:135,169` | T-30 | applied (VULN-47) |
| Validate uploads | Apply `[SafeFileUpload(10, ".png", ".jpg", ".pdf", …)]`; store portal uploads under `App_Data` | T-40 | applied (VULN-48, VULN-59 — content inspected, not just named; malware scan residual) |
| Check access on download | Call `CanBeViewedBy` + `IsPublic` in attachment upload/download/preview | T-37 | applied (VULN-46, 9 tests) |
| Ownership on AI roadmap | `CanAccessProject` on `Details`/`GenerateAiRoadmap` and staff-only `Edit` | T-37, T-03 | applied (VULN-46, 5 tests) |
| Safe AI rendering | `content.textContent = data.summary` (or DOMPurify) | T-38, T-07 | applied — `renderAiMarkdown` (marked → DOMPurify) at all three sinks |
| Strict CSP | Nonce-based `script-src`, drop `'unsafe-inline'` / `'unsafe-eval'` | T-38 | applied (VULN-57) — nonce per response, 31 handlers dispatched, `hx-on` replaced |
| Global CSRF filter | `[ValidateAntiForgeryToken]` on all MVC POST actions + assembly reflection test | T-34 | applied (VULN-49) |
| Agent chat proxy | Server-side proxy for the agent chat (see 5.4) | T-03, T-09, T-64 | **applied** — `AgentProxyController`, verified in a browser |

The six rows left unapplied are the ones that change request handling in ways a
compiler and the test suite must confirm; the five applied rows either cannot
break a build (a package version) or fail loudly at startup (CORS configuration
deserialising into the wrong type).

## 5.4 A regression we introduced, and the repair

Requiring the API key on `/agent/*` (fix 2) broke the staff **agent chat page**:
`Views/Home/AgentChat.cshtml` called the agent API directly from the browser and
sent no key, so the page rendered and every action failed with 401. Putting the
key in the page would have undone the fix.

The repair is the design we described earlier as a follow-up and have now built
and exercised (VULN-41): `AgentProxyController` at `/api/agent/*`, authorised by
the staff member's Identity session, adds the key server-side and streams the
agent's events back unchanged. The page calls same-origin paths, `connect-src`
narrowed to `'self'`, and the layout no longer publishes an agent origin.

Verifying it in the browser exposed a second defect (VULN-42): the page always
sends the selected model, and the agent refuses caller-supplied models unless
they are allowlisted, so every message returned **400 “Model override is not
allowed”**. `ALLOWED_LLM_MODELS` now carries exactly the configured model — the
control stays (no arbitrary model) and the selector works. A real streamed answer
with a tool call over the seeded data is the evidence.

## 5.5 Portal identity: a verified session, not a typed email

`GET /api/portal/tickets` used to return every ticket belonging to whatever
`email` the caller supplied. The fix replaces a value the caller chooses with one
the server signs:

**Login flow.** `POST /api/portal/session/request` mails a link containing an
HMAC-SHA256 token — payload `login|<email>|<expiry>`, 15-minute lifetime — to the
address the citizen typed. The endpoint answers identically whether or not the
address has tickets, and malformed addresses get the same response, so it cannot
be used to enumerate citizens; it is rate-limited by the existing `login` policy
(5 per 15 minutes). `GET /api/portal/session/verify` checks the signature, the
expiry and the token's purpose, then sets `portal_session`: `HttpOnly`,
`SameSite=Lax`, `Secure` over HTTPS, 2-hour lifetime, and redirects to `/requests`.
`DELETE /api/portal/session` signs out; `GET /api/portal/session` is what the SPA
asks to learn who is signed in.

**Lookup.** `GET /api/portal/tickets` now takes no identity parameter at all. It
reads the cookie, validates the signature, and queries for *that* address. The
`X-Portal-Secret` header remains as a second gate, still injected by the proxy.

**Why no token table.** Single-use enforcement would normally need a store, and a
store needs a migration. The token is instead bound to its purpose and minutes, so
replay is bounded rather than impossible — the honest trade-off. It is written
down here rather than hidden, and it is the first item in §5.3's follow-up list.

**What we removed.** `ValidatePortalSecret` returned `true` when `Portal:Secret`
was unset, so one forgotten variable served every citizen's tickets; it now fails
closed and compares with `FixedTimeEquals`. Portal-created customer accounts no
longer get the literal `Portal@123`.

**Evidence.** Three layers, because unit tests alone would not have caught a
wiring mistake:

- `PortalSessionServiceTests` (15 unit tests) — round-trips, expiry, purpose
  confusion (a login token is not a session token and vice versa), a tampered
  payload, a signature from a different key, malformed input, and the
  unconfigured/fail-closed case.
- `just sec-e2e` — the real app on a throwaway database, driven over HTTP:
  request → link from the logged mail body → follow it → cookie is `HttpOnly` and
  `SameSite=Lax` → `GET /api/portal/tickets` is **401 without the cookie, 401
  even with `?email=` supplied, and 200 with it** → wrong secret 401 → tampered
  token rejected. 14 checks, all passing.
- `just sec` — the scorecard reads the controller *and* the service, so a
  front-end-only edit cannot turn it green.

The whole solution builds with 0 errors and 449 tests pass (523 by the final
snapshot, §11).

# 6. Security testing

## 6.1 SAST

| Tool | Scope | Result |
|---|---|---|
| semgrep (`p/csharp`, `p/python`, `p/typescript`, `p/javascript`) | All service trees, 694 files | Findings triaged into the register (e.g. VULN-12 path traversal, VULN-08 CORS) |
| gitleaks 8.30.1 | Full git history + working tree, 8 repositories | 1 live secret in history (VULN-01) |
| ruff | agentic-service | Clean on all changed files |
| ShellCheck | review scripts | Clean |
| Manual review | Auth, sessions, uploads, SQL, prompts | Appendix B; `security-review/findings-register.md` |

## 6.2 DAST

We ran DAST against a locally started `agentic-service` with a random per-run
key and all backends and the LLM pointed at closed ports (no real data, no LLM
cost). One command reproduces it: `just dast`.

- **OWASP ZAP 2.17.1** (downloaded and checked against the official SHA-256):
  OpenAPI import, unauthenticated passive scan, then authenticated active scan
  of all 18 documented URLs.
- **15 targeted HTTP checks**, each with a stated expectation.

**Lesson learned.** Our first authenticated scan used ZAP's header replacer. The
scan "succeeded", but the server log showed 7,528 of ~7,600 requests answered
401 — the header was never added, so we had only scanned the login wall. We
discarded that run, switched to ZAP's built-in auth-header variables, and made
the script fail if fewer than 80 % of requests pass authentication. Final run:
**3,459 of 3,459** requests authenticated.

| Result | Detail |
|---|---|
| Fixes confirmed at runtime | All 15 protected operations reject missing and wrong keys; foreign-origin CORS refused; model override rejected; errors leak nothing |
| ZAP alerts | 0 High, 0 Medium, 2 Low: missing `X-Content-Type-Options` (true positive); "Application Error Disclosure" (false positive — evidence is only the 500 status line) |
| New findings, then fixed | DAST-01 `/metrics` public · DAST-02 `/docs` + schema public · DAST-03 no security headers · DAST-04 `Server: uvicorn` banner · DAST-05 unvalidated `X-Request-ID` reflected · DAST-06 upstream errors as 500 |
| **Re-run against the live stack (2026-12-13)** | The same 15 checks, this time against the container: **10 pass, 0 fail, 4 info** (was 8 pass, 5 fail). DAST-03/04/05 fixed and confirmed; DAST-02 fixed by requiring the key for the docs routes; DAST-01 narrowed to private scrape networks |
| **Gateway status and header sweep (2026-12-13)** | DAST-06 fixed and measured end to end: upstream `400`→400, `404`→404, `5xx`→502, unreachable→503, internal bug stays 500. The first attempt answered 502 to *every* non-404 upstream error, disguising "your id is malformed" as a gateway fault — found by measuring, not by reasoning. DAST-04 widened from `uvicorn` to all three servers (`Kestrel` and `nginx/1.27.5` banners found by the same sweep; portal now `Server: nginx`, ticket-masala none). ticket-masala response headers measured for the first time: all six present, and its CSP still allows `'unsafe-inline'`/`'unsafe-eval'` (T-38, recorded not hidden) |

![Figure 5 — OWASP ZAP report for the authenticated scan of `agentic-service`. Captured from `security-review/dast/results/zap-report.html`; the alert detail below the fold repeats the two Low alerts once per affected URL.](fig-zap-summary.png)

**Now covered (2026-12-13):** `portal` and `ticket-masala` were scanned for the
first time, using the official ZAP container — the host has no working JVM, which
is why earlier runs omitted them. `ticket-masala` 0 FAIL / 10 WARN / 58 PASS,
`portal` 0 FAIL / 5 WARN / 63 PASS, no High or Medium alerts on either. Four
findings came out of it (T-44–T-47); transcripts and the accepted-alert rationale
are in `security-review/dast/results/zap-live-README.md`. the MCP server (ZAP has no MCP support; covered by unit
tests); real LLM behaviour (cut off on purpose). Details:
`security-review/dast/README.md`.

The two source artefacts behind the table above are plain text in the repository,
so a reader can check them without rerunning the scan:
`security-review/dast/results/http-checks.txt` (the 15 targeted checks, one line each) and
`security-review/dast/results/zap-auth-coverage.txt` (the per-status-code breakdown behind the
3,459/3,459 figure).

The live re-run of the same checks against the containerised stack is
`security-review/dast/results/http-checks-live.txt` (**11 pass, 0 fail, 4 info**
after the gateway-status fix added check D-16), and the header and gateway-status
measurement behind the DAST-04/DAST-06 rows is
`security-review/dast/results/response-headers-live.txt`.

### Active scanning — attack payloads, not just the spider

Every ZAP result until now was a **baseline**: spider plus passive rules. The
question that matters for this review — *does the application resist injection?* —
needs the active rule set, so we ran it through the ZAP container's Automation
Framework (`just dast-active`, `just dast-active-portal`).

Getting there took three false starts, which are the useful part:

* `zap-full-scan.py` exits at its `pre_exit` hook **without writing a report** —
  reproducibly, with the scan still running and no summary line.
* Passing absolute report paths makes it worse: the scripts prefix `/zap/wrk`
  themselves, so an absolute -r path becomes /zap/wrk/zap/wrk/… and the
  report job dies with `NoSuchFileException`.
* `zap-baseline.py` writes reports fine with a relative name, which isolates the
  fault to the full-scan driver rather than the mount or permissions.

An explicit `activeScan` + `report` job in the Automation Framework works.

| Target | URLs reached | High | Medium | Low |
|---|---|---|---|---|
| `portal:8080` | 6 | **0** | 2 (CSP `style-src`, SRI) | 0 |
| `ticket-masala:8080` | 10 | **0** | 5 (CSP ×4, SRI) | 1 (cross-domain JS) |

**No SQL injection, XSS, command injection, SSTI, path traversal, XXE or open
redirect was found.** That includes the parameterised FTS5 raw query the register
calls out as done correctly. It is a negative result and it is reported as one:
"we attacked and nothing held less well than the code review predicted" is a
different claim from "we found nothing".

Two alerts the active rules re-raised were tested rather than accepted:
`Bypassing 403` on `/assets%20/` is the SPA `try_files` fallback (any unknown path
returns the SPA shell, never directory contents), and `Insecure HTTP
Method — DELETE` is the citizen logout, which clears a cookie and returns 204.

### The authenticated staff surface — reached at last

Both ZAP authentication mechanisms failed against ticket-masala, and the run that
"passed" the login wall was reported as a gap rather than as coverage. The way past
it was not another ZAP configuration: the session is injected **on the wire**, by a
small reverse proxy on the compose network that adds the `Identity.Application`
cookie to every upstream request and publishes no port. ZAP scans the proxy and
never models the login form. `just dast-active-staff` reproduces it.

That reached **1,375 URLs** behind authentication, against the 5–10 the
unauthenticated passes could see: ticket lists and detail pages, search, the batch
export, the knowledge base, projects and the admin screens. Result: **no SQL
injection, no reflected or DOM XSS, no command injection, no SSTI, no XXE, no open
redirect** on the surface that holds the data.

Two High alerts were raised and both were **tested and rejected** rather than
reported:

| Alert | Why it is not a finding |
|---|---|
| `40014 Cross Site Scripting (Persistent)` at `/TicketBatch/ExportTickets` | The response is `text/csv` with `Content-Disposition: attachment` and `nosniff`, and the payload is not in the body at all. A file download with `nosniff` is not rendered as HTML |
| `6 Path Traversal`, 16 instances on `/KnowledgeBase/Edit/{id}` | Empty evidence in every instance; sending traversal payloads to the route returns `404` because `{id}` binds to a `Guid`. No file content, no error detail |

**This scan writes, and that is the standout operational fact.** A full run created
812 work items and deleted the 7 seeded projects, because an active scan must send
`POST`/`PUT`/`DELETE` and the demo has no read-only mode. The database was rebuilt
by recreating the container. Read the other way, that is the impact statement for
VULN-31: the scan needed a session to destroy the dataset — before that finding was
fixed, an anonymous caller did not. Details and the exact commands:
`security-review/dast/active-scan.md`.

### Nuclei over the live stack

`nix run nixpkgs#nuclei` needs no installation, so there was no longer a reason to
leave signature scanning undone. Nine published endpoints, `-severity
critical,high,medium`, `-no-interactsh` (no callback channel out, no data sent to
a third party), 4,824 signed templates each.

It found **one Critical, on a service no other tool had looked at**: Odoo's
database manager. `odoo-unprotected-database` matched `/web/database/manager`;
reading Odoo's own controller then showed *why* it mattered — while the master
password is still the image default, `/web/database/{backup,drop,restore}` install
the caller's password as the master password and verify against it, so any
non-empty value authorises a full dump. Reproduced on a throwaway container:
**9.5 MB `dump.sql` returned to an unauthenticated POST**, and the same route can
drop the ERP database. That is T-51 / VULN-28, closed by pinning
`ODOO_MASTER_PASSWORD` and setting `list_db = False`; nuclei then reports 0
findings for that target.

It also found, on five back-end services, unauthenticated `/metrics`
(T-52 / VULN-29). That one needed a scrape token across five services plus a
Prometheus credentials file rather than a patch; it is now closed and verified
live — `401` without a token, `200` with the right one, `401` with a wrong one,
and all five guarded scrape targets report `up`.

Two limits of the method are worth stating. Signature scanning finds *known*
shapes: it did not flag the SRI gap, the seeded-password policy failure or the
bundle-inlined secret, all of which needed targeted checks. And a match is a
hypothesis — the Odoo alert was only worth a Critical after it was executed.

Transcript: `security-review/dast/results/nuclei-live.txt`.

## 6.3 Runtime verification — the first end-to-end run

Static analysis had been the only evidence until we finally started the stack on
2026-12-13 (local Docker, Apple Silicon/arm64). It found three defects that
semgrep, gitleaks, the dependency scans and two review passes had all missed. The
full transcript is `security-review/proofs/RUNTIME.md`; this is what it changed.

| Found by running | Why static analysis could not see it |
|---|---|
| **VULN-19** Four Dockerfiles published `-r linux-x64`, so every .NET container died at startup on arm64 (`The assembly architecture is not compatible…`). The stack had never run on the machines most of the team uses | The source is correct; only the build is wrong. No source-level tool models "which CPU was this compiled for" |
| **VULN-19, second condition** `masala-web`'s builder was still `node:18` after the SCA fix raised it to `vite 8`; the bundler imports a Node 20 API, so the image did not build while the app built fine on a developer laptop | The `masala-web/package.json` and its Dockerfile are both valid in isolation; only their combination is wrong |
| **VULN-20** `EmailService` forced SMTP STARTTLS, which a plain relay does not offer. Every notification silently failed inside a `try/catch` while the endpoint answered `202 Accepted` | The code compiles, the unit tests pass, and the failure is deliberately swallowed |
| **VULN-07 regression** Removing `guest:guest` left two AMQP consumers with no credentials; `RabbitMqPublisher` fell back to the deleted account and the broker refused them | Our own check grepped for *literal* passwords — it reported CLOSED while the messaging layer was dead |
| **VULN-29 was green and false** The published `/metrics` ports answered `200` with no credential while the scorecard said CLOSED: the images on the host predated the gate, and the row only grepped compose for the variable name | A structural check cannot see which build is running. Both halves are now required, and `security-review/proofs/RUNTIME.md` carries the live result |
| **VULN-30 `make secrets` could not run** A `#` comment inside a continued recipe killed the command; the all-or-nothing guard then left a partially initialised `.env` incomplete, so compose refused to start | The defect exists only in the shell make builds from the recipe. `make -n | sh -n` reported success against the broken version — the recipe has to execute |

All four are fixed and re-verified. We also tightened the checks rather than the
prose: VULN-07 now asserts that every service declaring a broker host also
declares credentials, and each new check was mutation-tested by reintroducing the
defect and confirming the check fails.

**The citizen flow, proven over HTTP through the real containers** (nginx →
ticket-masala → Mailhog → back):

| Step | Result |
|---|---|
| Submit a request | `200`, ticket created |
| Request a login link | `202`, uniform answer |
| Mail reaches the relay | yes — link extracted from the message body |
| Follow the link | `302` to `/requests`, sets `portal_session` (`HttpOnly`, 2 h) |
| Tickets **with** the session | `200`, exactly that citizen's ticket |
| Tickets **without** a session | `401` |
| The old hole: `?email=<another citizen>` | `401` — the parameter is ignored |
| Another citizen's session | `200 []` — not the other citizen's data |

The last two rows are the point of §5.5: the horizontal access-control gap is
closed in a running system, not just in the controller source.

**The authentication fix, confirmed in a container.** Until this run, VULN-02 and
VULN-06 were proven only by pytest inside one process. Against the running
`agentic-service`:

| Request | Without a key | With the key |
|---|---|---|
| `GET /tickets` | `401` | `200` |
| `GET /agent/threads` | `401` | `200` |
| `POST /agent/chat` | `401` | — |
| `DELETE /agent/threads/{id}` | `401` | — |
| `GET /health`, `/metrics` | `200` (public by design, see DAST-01) | `200` |

**And `odoo-integration` really does reach Odoo**: `Using cached Odoo UID: 2`, all
three health checks passing, ERP metadata loaded — so the credential work in §8 is
verified against a live ERP, not only in configuration.

**Segmentation holds** (VULN-14). With a control listener on the `data` network:
a peer on `data` reached it, a peer on `edge` could not. The first attempt at this
test had a broken control that also failed, and was discarded.

**Limits of this run, stated rather than implied.** `llama` turned out to be
running — it is a compose dependency of `agentic-service` — so the model's greeting
path is exercised, but no multi-turn ticket-resolution conversation was played
through it; prompt injection, tool selection and answer quality stay unit-tested.
Odoo was reached for authentication and health only, with no record pushed
through the ERP. x86-64 was **not executed**: building the image under emulation
segfaults inside the .NET SDK (`dotnet restore`, exit 139), which is an emulator
limit rather than a repository one. What was verified instead is the property
VULN-19 was about — every .NET entry assembly in the shipped images is IL-only
(`machine 0x014c`, not `0x8664`), so the runtime resolves the right pack on either
architecture (`bin/image-assembly-check.py`, §6.7). The stack in this run was assembled from explicit service
lists rather than one `make up`; the documented single-command path was executed
separately (section 6.5) and failed in three places, which is why it is now the gate
rather than the convenience.

## 6.4 Authorisation testing — reaching past the login wall

While the scans in §6.2 were still stuck at the login wall, a cheaper question
turned out to be the productive one: not "what happens when you attack as an
authenticated user", but "does this endpoint answer at all without credentials?".
Enumerating the routes and asking each one, with no cookie and no key, is a
five-minute exercise that needs no tooling.

That probe found **VULN-31**, the most serious defect in this review. `GET
/api/v1/work-containers` returned `200` with seven project records — names,
descriptions, customer and manager identifiers — to a caller with no cookie and no
key. `POST`, `PUT` and `DELETE` were equally open, so the endpoint was one chain:
the anonymous read hands over exactly the foreign keys the create requires. It was
reproduced end to end (`201` create, `204` update, `204` delete) against a record
the review created and then removed, leaving the dataset unchanged.

The cause is worth recording because it is invisible from either side alone: the
controller carried no `[Authorize]`, and the global fallback policy that covered it
was installed **only outside Development** — the environment the demo runs in. Read
the controller and it looks protected by the default; read the policy and it looks
global. The defect is the combination.

| Probe (no credential) | Before | After |
|---|---|---|
| `GET /api/v1/work-containers` | `200`, 7 records | `401` |
| `POST /api/v1/work-containers` | `201` created | `401` |
| `PUT /api/v1/work-containers/{id}` | `204` | `401` |
| `DELETE /api/v1/work-containers/{id}` | `204` | `401` |
| `GET /api/v1/work-containers` (staff cookie) | `200` | `200` |

The same request also exposed **VULN-32**: in Development an unfiltered exception
returns the developer exception page, which included `System.ArgumentException`,
`ProjectWorkflowService.CreateProjectAsync`, the controller action and the call
order. `docker-compose.tunnel.yml` publishes that stack, so the disclosure path was
designed rather than hypothetical. `ASPNETCORE_ENVIRONMENT` is now overridable and
`scripts/tunnel-preflight.sh` refuses to publish a Development stack; re-measured in
Staging, the same failing request returns `{"error":"VALIDATION_ERROR",
"details":null}` with no internals.

Finally **VULN-33**, which is about our own evidence: the functional suite covering
this controller replaces `IAuthenticationService` with a stub that answers every
scheme with an `Employee` principal, which makes authorisation inert in the whole
test host. Proof: `/Employee`, protected by `[Authorize(Roles = "Employee,Admin")]`
for months, returns `200` to a Customer principal through that harness, while
`WorkContainersApiAnonymousAccessTests` — which registers no stub — observes the
refusal. The suite therefore could not have caught VULN-31. The replacement test
registers no mock, and reverting the fix turns it red (`200 / 404 / 500`).

That explanation was asserted twice before it was measured, and the measurement
nearly went the wrong way. A first experiment replaced the stub's blanket `Success`
with `NoResult()` and still saw `200`, which we wrote up as a retraction. The
retraction was wrong: probing the same fixture four ways in one run — stub present
or absent, crossed with the request's `Authorization: Test` header present or absent
— gives `200` exactly when the stub is there and `401` when it is not, with the
header making no difference at all. The first run was not reproducible and its cause
was never established. Two things changed as a result: the fixture no longer sets
that header, which implied an authentication no handler performs, and the retraction
became its own documented finding — **a negative result from a single run is weaker
evidence than a positive one, because there is no output to inspect**. The register
carries the full sequence.

The same fixture family produced **VULN-80**, which is about setup rather than
assertions. The two functional fixtures run in the `Testing` environment, where the
database is one in-memory store named `MasalaInMemoryDb` for the whole process —
every other test isolates itself with a new `Guid`. Their seeding ran through a
second `BuildServiceProvider()` and inserted a row only `if (!db.Projects.Any())`,
so when an earlier test had written to that shared store the seed silently did
nothing and the suite still passed, because an empty list is a valid answer. Both
facts are now pinned: the seed is name-scoped, a guard asserts the row is visible
through the API, and `bin/check-test-fixtures.py` fails if either disappears.
Mutation-tested in both directions — restoring the `Any()` condition, and pointing
the seeding provider at a different database, each fail **only** the guard, out of
523 tests. That the other six tests pass in both cases is the measurement that the
defect was invisible, and the reason it is worth a finding at all.

Transcript: `security-review/proofs/RUNTIME-2026-12-13-anonymous-crud.md`.


## 6.5 The documented startup path, run once

Every run before this one assembled the stack from explicit service lists. That
is a different program from `make up`, and `make up` had never been executed. It
failed in three places, two of which had been "healthy" in the assembled stack
because the assembled stack did not include them:

| What failed | Why it was invisible | Finding |
|---|---|---|
| Two of three agentic containers restart-looped on `unable to open database file` | the images run as `USER app` (§7) while their tmpfs data mounts were still root-owned; only the API container carried `uid`/`gid` options | VULN-34 |
| The seeding orchestrator and the agentic trio authenticated as the deleted `guest` account | the readiness probe returned `401` sixty times and the seed aborted, so the demo came up empty; a grep for literal passwords still said CLOSED | VULN-35 |
| The seeder exited 1 with `Failed: 1` | it created `/app/data` itself as a non-root user, which failed with EACCES under `set -e` | VULN-36 |

Two more surfaced while fixing those, and both were regressions *we* introduced:
the unconditional fallback policy (§6.4) can put an authorisation challenge in
front of `/metrics`, so a valid scrape token receives a `302` and Prometheus
loses the target (VULN-37); and a banner could reach a credential value
(VULN-38).

VULN-37 was briefly recorded as *latent* here, because a re-test said the `302`
no longer reproduced. The re-test had measured port 8086, which is
`gatekeeper-api`. Rebuilt and measured on port 8085, `ticket-masala` without the
opt-out answers `302` for both an absent and a valid token, redirecting to
`/Identity/Account/Login?ReturnUrl=%2Fmetrics`; with the opt-out, `401`/`200`/
`401`. The finding stands as reproduced and fixed, and the correction is kept in
the record because the mistake — trusting a port label instead of `docker ps` —
is the same one the review warns about elsewhere.

After: 26 containers up, none unhealthy or restarting; seeder exit 0 with
`Failed: 0`; all five `/metrics` endpoints answer `401` without a credential,
`200` with one, `401` with a wrong one; all eight Prometheus targets `up`.

**The instrument failed with the finding, twice.** VULN-37's scorecard row
iterated over the result of a grep for `FallbackPolicy` in `Program.cs`, where
the policy is never set — so the list was empty and the row reported CLOSED no
matter what the code said. It was green while the source had no
`.AllowAnonymous()` at all, contradicting the comment directly above the call.
VULN-38's row grepped for `$$VAR`, but the spelling that leaks is `$(VAR)`:
because the Makefile `include`s and `export`s `.env`, make expands it to the
secret before the shell runs, and `make -n` cannot see shell expansion anyway.
Both rows are now behavioural — the first derives the requirement from each
project's own policy and reports OPEN if it inspected nothing; the second
executes every echo recipe line through make with a canary in each credential and
`-e` so the environment beats `.env`. Four independent mutations confirm each.

Transcript: section 15 of `security-review/proofs/RUNTIME.md`.


## 6.6 The UI, driven by a browser

Every previous chapter fetched HTML with `curl`. This one drove the citizen
portal in a real browser — login, mailed link, dashboard, submission form — which
is the only way to see what the portal shows after a click. Two defects appeared
that no HTTP-level check could have produced.

**VULN-39 (Medium, 5.3) — the chosen service was discarded.** Submitting a
“Voirie” road-defect report produced a card reading **“Demande 3C3A9917 —
Demande générale”**. The form posts `WorkItemType=VOIRIE`, the view model binds
it, and `Submit` never read it: the ticket was stored with no type code and
`GetTickets` falls back to `"DEMANDE"`. The type drives routing and the SLA the
citizen is shown, so the demande was filed where no one handling voirie would
look. Fixed by persisting the posted type; re-submitted through the same browser
and the card now reads **“Demande F6A944EA — Propreté”**.

**VULN-40 (Low, 3.1) — the copy promised a control that did not exist.** The
login page and the email said the link *“ne fonctionne qu'une seule fois”*. It
does not: the same token verified three times in a row (`302, 302, 302`). The
15-minute expiry and the purpose binding are real; single use needs a consumption
store. The copy now claims only the expiry, and single use is recorded as an open
gap rather than a half-built control.

**One mistake worth recording.** The first browser probe reported “submission
error” — caused by the instrumentation we had injected to watch network calls,
which called `.slice()` on a `FormData` body. The application was fine. A probe
that changes the behaviour it measures produces evidence about the probe.

Transcript: section 16 of `security-review/proofs/RUNTIME.md`.


## 6.7 Architecture: what was proved, and what was blocked

The VULN-19 defect was four Dockerfiles publishing with `-r linux-x64` against
multi-arch base images, so every .NET container died at startup on arm64. The
fix removed the RID. Two different questions follow from that, and only one of
them could be answered here.

**Answered — is the shipped assembly architecture-neutral?** Read from the
images themselves rather than from the Dockerfiles:

```
ok   demo-ticket-masala:/app/TicketMasala.Web.dll          machine x86 / AnyCPU (IL-only)
ok   demo-gatekeeper-api:/app/GatekeeperApi.dll            machine x86 / AnyCPU (IL-only)
ok   demo-mailing-service:/app/MailingService.dll          machine x86 / AnyCPU (IL-only)
ok   demo-odoo-integration:/app/OdooIntegration.Worker.dll machine x86 / AnyCPU (IL-only)
```

The same reading on the pre-fix binary was `machine=0x8664`, which is exactly the
crash that was observed. `bin/image-assembly-check.py` performs this and fails on
anything that is not `0x014c`; the negative case was checked by patching a copy of
the DLL to `0x8664` and watching it fail.

**Blocked — does it run on x86-64?** `docker buildx build --platform
linux/amd64` reaches `dotnet restore` and dies with signal 11:

```
ERROR: failed to solve: process "/bin/sh -c dotnet restore … TicketMasala.Web.csproj"
did not complete successfully: exit code: 139
```

That is QEMU user-mode emulation, not the repository: the host is arm64 and the
SDK is the one component that does not survive it here. So x86-64 execution is
recorded as *not attempted to completion*, and no claim is made that the stack was
run on it.

## 6.8 The AI surfaces: output, input, and one request field

The AI chapter (`../ai-agentic-findings.md`) had nine findings open at baseline. Six
are now fixed and measured by positive checks rather than by a baseline that had
stopped matching the code; three remain, each with a stated reason.

**Output — AI-01, High.** `marked` v15 does not have the `sanitize` option the
views passed it (removed in v5), so `marked.parse(text, {sanitize:true})` returned
HTML straight to `innerHTML`. Three sinks did this: the ticket summary, the
project roadmap, and — worse — the agent chat, whose hand-rolled "sanitizer"
removed `<script>` and `on*` attributes and left `<iframe srcdoc>` and
entity-encoded `javascript:` hrefs alone. All three now render through
`js/ai-render.js`: `marked` → DOMPurify (allowlist), falling back to escaped text
if either library is missing. DOMPurify 3.5.1 is vendored under
`wwwroot/lib/dompurify/` with its licence; the chat page's unversioned CDN copy of
`marked` is gone.

The sanitizer was tested rather than assumed. Executed against the shipped file:

```
SAFE   in="x <img src=x onerror=alert(1)>"                        out="<p>x <img src=\"x\"></p>"
SAFE   in="<iframe srcdoc=\"<script>alert(1)</script>\">"         out=""
SAFE   in="<a href=\"&#106;avascript:alert(1)\">click</a>"        out="<p><a>click</a></p>"
SAFE   in="<svg><animate onbegin=alert(1) attributeName=x dur=1s>" out="<p></p>"
```

The last two are the payloads the old blocklist passed. Because the bundled parser
still passes HTML, the sanitizer is load-bearing rather than decorative — the
scorecard row fails if `marked` ever stops reproducing the payload, which would
mean the test had stopped testing anything.

**Input — AI-05.** The control was five literals (`"<script"`, `"javascript:"`,
`"ignore previous"`, `"ignore all previous"`, `"disregard"`). It rejected *"please
disregard the earlier invoice"* — a sentence customers write — while a zero-width
space, a doubled space or a hyphenated keyword walked past it. It was removed, not
tightened: no input filter makes injection impossible, and claiming otherwise is
the defect. Captured text is now wrapped in `<untrusted_ticket_data>` with the
delimiters stripped from the payload, and the system prompt states that the block
is data. What actually contains a successful injection is elsewhere: model output
is sanitised (AI-01) and high-impact tools require a human approval bound to
action and amount (AI-02). The threat stays **Partial** in the threat model for
exactly that reason.

**Triage — AI-08 and VULN-43.** Two channels reached the same field. Through the
prose: a keyword match ("urgent", "asap", "emergency") wrote `PriorityScore`
directly, bypassing the entity's 0–100 invariant, with no ceiling — so a citizen
authored their own urgency. Through the request body: `Submit` filed the ticket
with `model.PriorityScore`, which the form never sends, so a crafted POST set any
priority it liked. Both are closed: the boost stops at the Medium band and goes
through `SetPriorityScore`, and the controller files portal submissions at a named
constant. Auto-dispatch turned out to be triggered by the enrichment type rather
than by the score, which is why AI-08 drops to Low.

**What is still open.** Nothing in this chapter. AI-07 is closed by §6.9, which is
a story in itself: the budget could not be added until the rate limiter was wired
somewhere it could see an endpoint. AI-03, the last Critical, is closed by §6.10,
and AI-04 — the last Medium — by §6.12, once AI-03 had given a conversation a
subject to belong to.

**Evidence.** `../proofs/ai_scorecard.sh` reports 9 closed / 0 open / 0 skipped, and
every new row was mutation-tested: reinstating the `<iframe srcdoc>` sink, the
denylist, the uncapped priority write, the unbound view-model field, the published
MCP port and the dropped approver column each flip their row to OPEN
(`../proofs/AI-RESULTS.md`). The rendered ticket page was checked live: two
`renderAiMarkdown` calls, zero `marked.parse`, zero `{sanitize: true}`, and the
sanitizer served from the app at 31,296 bytes.

## 6.9 A control that was configured, documented and inert

Writing the budget for the AI endpoints produced twelve `404`s where the twelfth
should have been a `429`. `RateLimitingMiddleware` resolves a policy from the
selected endpoint's metadata, and the pipeline registered it before routing:

```csharp
app.UseSecurityHeaders();
app.UseRateLimiter();     // no endpoint selected yet, so no policy
app.UseRouting();         // too late
```

Every policy in the file — `login`, `ExternalSubmission`, `api`, `general` — had
therefore never been applied, and the register had been describing brute-force
and spam protection that did not exist. It is filed as **VULN-44** and fixed by
moving the call after `UseAuthorization()`.

Making the budgets real had consequences that had to be dealt with rather than
hidden. `login` was a named limiter with no partition: one bucket for every
caller, so five failed logins anywhere would have locked the login page for
everyone — a denial of service dressed as a control. It is now partitioned per
client address. And the end-to-end suite, which arrives from a single address,
drained those buckets and failed seven tests with `429` on their first request;
the budgets are now read from configuration, with `appsettings.Testing.json`
raising the login and general ones while leaving the AI budget at the value the
enforcement test asserts.

Verified live, after rebuilding the container, as `gustave@desgoffe.gov`:

```
ai-summary statuses: 404 404 404 404 404 404 404 404 404 404 429 429
```

### The endpoints that had no budget at all

Making the middleware work exposed a second gap in the same area (VULN-45):
`POST /api/portal/submit` — a citizen route that needs no account — the attachment
upload, and staff ticket creation carried no limit. They now share a `write`
policy: 30 requests per five minutes, partitioned by user with a fallback to the
client address. Partitioning matters more than the number: `AddFixedWindowLimiter`
holds one bucket for the whole application, so four staff edits would close the
portal to every citizen.

Live, 30 posts to `/Ticket/Create` as `gustave@desgoffe.gov` (each rejected by the
antiforgery filter, so the action never runs, but the limiter still counts):

```
counts:  29 x 400   1 x 429
```

**Residual** the partition key is the connection address. `UseForwardedHeaders` is
in the pipeline and its trust list is empty on purpose, so a forged
`X-Forwarded-For` is ignored — measured: with the write budget spent, rotating the
header through three addresses answers `429` every time. The cost is that behind
the tunnel every caller shares the proxy's partition. The list is configurable
(`ForwardedHeaders:KnownProxies`, default empty) so a deployment can name its
proxy; until it does, the header stays ignored rather than trusted.

## 6.10 Who a tool call is made for

The last Critical in the review was not a scanner finding. It came from reading
one authentication handler:

```csharp
new Claim(ClaimTypes.NameIdentifier, "system"),
new Claim(ClaimTypes.Role, "System")
```

Every valid `Agentic:ApiKey` produced that principal. One shared credential, one
invented user, complete access to every ticket, and an audit trail that recorded
`system` as the actor for anything the agent did. The chat page made the shape
obvious: `AgentProxyController` authenticated a real staff session and then passed
on nothing but the key, because the key was the only identity the other side
understood.

**The fix is a subject that travels with the call.** The proxy mints a 15-minute
HMAC-SHA256 token binding `subject | roles | expiry` — the same construction as the
portal session, with its own key and the kind inside the signed payload, so a
portal login token cannot be replayed as a delegation. The agent binds it to the
request (a `ContextVar`, so the 14 tool signatures are untouched) and a request
hook on the ticket client forwards it on every call, retries included. On the
receiving side the handler verifies it and builds the principal from what it
signed.

**The measurement.** `../proofs/agent_delegation_e2e.sh`, 14 checks, all passing
against the running stack:

```text
key only, list every work item        403      staff token, list every work item   200
key only, read one by id              404      token with no roles                 403
key only, create a work item          403      expired token                       401
wrong key                             401      token signed with another key       401
```

The three checks that matter are the last ones, because they run the real page: a
staff login, the chat POST with its antiforgery token, and the agent's actual tool
call (`get_customer_context`, then `list_customer_tickets` returning all 22 seeded
tickets). Before the change that call was answered as `system`; now it is answered
as the member who asked.

**Two things the change broke, and one it forced into the open.**

- The background event consumer needs recipient details to compose notifications.
  The key alone is therefore a `Service` principal with no access to the general
  work-item DTO; notification lookup uses a separate projection containing only
  the id, customer email/name and title.
- The health probe called `list_tickets(limit=1)` and reported any failure as an
  outage, so a correctly refused list made a healthy dependency report itself down
  (T-69). The first repair treated a 401/403 as "reachable", which kept the error
  log filling every five seconds and hid a genuine outage among its noise; the
  probe now calls the API's unauthenticated liveness route instead.
- The CSRF invariant written two waves earlier excluded `AgentProxyController`
  explicitly — and never needed to, because the test only walks `Controller`
  subclasses and that controller derives from `ControllerBase`. The chat POST, which
  can create and resolve tickets through its tools, had no token. It has one now,
  and the invariant's exclusion is gone.

## 6.11 A lockout wearing a control's clothes

Running the proof three times in a row produced:

```text
login page: 429
```

The `login` rate-limit policy partitioned on the client address and was applied to
the page, so page loads and credential posts shared one bucket. Six reloads of the
sign-in form spent it, and the next visitor from that address could not reach the
form at all. Behind the tunnel, every citizen shares an address.

The policy now keys on `address:METHOD` and gives page loads twenty times the
attempt budget: guessing a password is a POST and keeps the strict cap, reloading a
form is not and cannot spend it. The rule is a pure function
(`LoginRateLimitPolicy`) so it can be asserted without a running app, and the live
check is two consecutive runs of the delegation proof — twelve page loads and two
logins — both passing, where before the second was refused.

## 6.12 Whose conversation is this?

AI-04 was the last open finding in the AI chapter, and it had been blocked on
AI-03 for a reason that turned out to be the whole design: a conversation cannot
belong to somebody until the system knows who is talking.

The chat page names its own thread — `web-` plus eight random characters in
`localStorage`. So did every other staff session, and nothing stopped two people
choosing the same one. `GET /agent/threads` then listed every thread on the
instance, and `GET|DELETE /agent/threads/{id}` addressed one by that name. Under
one shared key, two collisions were enough to read a colleague's conversation and
to keep writing into it, so that the next message they sent carried the injected
turn as history.

**The fix is one idea in three places.** A thread key is now
`subject:client_id`, and the subject comes from the issuer: `GET
/api/v1/agent/identity` answers "who is this delegation token for?" for a staff
token only — the shared key is a `Service` principal and gets `403`, so it can
never be exchanged for an identity. The agentic service resolves that once per
request and refuses a caller without one:

Measured through the staff proxy against the rebuilt containers, with two seeded
staff accounts (`security-review/proofs/agent_delegation_e2e.sh`, section 4):

```text
the owner sees their own thread in the list                yes
another staff member cannot read the thread                404
another staff member cannot delete the thread              404
another staff member's list excludes it                    yes
the owner can still read it afterwards                     200
```

The same scoped key namespaces the LangGraph checkpoint, the agent cache and the
metadata row, so two subjects cannot share state even when they pick the same
name. A client id containing `:` is refused outright, so nobody can forge a scope
prefix, and the store keeps `owner` immutable on conflict: writing to an existing
key cannot claim it.

**Two defects the work found.** `get_messages` raised
`sqlite3.OperationalError: no such table: checkpoints` whenever a thread had
metadata but no checkpoint yet — a real state (the stream aborted) that the detail
view answered with a 500. And the first version of the scorecard row counted
`_current_subject(rid)` occurrences, which stayed at 5 when one endpoint was
mutated to skip it, because `grep -A 30` read the *next* function's call. The row
now slices each endpoint body and stops at the next route decorator; three
mutations — owner filter removed, one endpoint skipping the subject, unscoped
thread key — each flip it to OPEN.

**Residual.** Whoever holds both the shared key and the delegation signing key can
mint a token for any subject. That is the trust anchor by definition; the point is
that a caller cannot supply it.

## 6.13 Three controls that were consulting the caller

The last wave of findings had a single theme: each control asked the request who
it was instead of asking the issuer.

**An approval was signed with the caller's own name (VULN-52, T-06).**
`POST /approvals/{id}/approve` read the approver from `X-Approver-Id`, defaulting
to the literal `api-operator`. Any key holder could therefore attribute a decision
to anyone, which defeats the point of a human-approval gate. Approve and reject now
take the actor from the delegated subject and refuse (`403`) a caller without one;
rejections record `rejected_by` and `rejected_at` as well.

**Successful tool calls left no trace (VULN-53, T-14).** The agent's audit hook had
never run. `SafeToolNode` overrode `_run_one(call, config)`, but the installed
LangGraph calls `_arun_one(call, input_type, tool_runtime)` on the async path, so
the "malformed-call protection" was dead code and no successful call wrote
anything. Both hooks are now overridden against the real signature and emit
`agent.tool_call`; a test asserts the signature matches the installed `ToolNode`,
so a dependency bump fails the suite instead of silently disabling the audit again.
Measured live:

```text
agent.tool_call subject=f894cf0e-... thread_id=<subject>:proof-... tool=get_customer_context outcome=ok
```

**Thirty-nine write actions had no budget (VULN-54, T-41).** The claim "rate
limits cover five endpoints" was accurate, and it was also the whole exposure:
every other `[HttpPost]` — search, import, comments, notifications — was
unlimited. A single partitioned `GlobalLimiter` now covers every request, keyed by
`user:<id>` or `ip:<address>`, so a new action is throttled by default rather than
by remembering to decorate it. The stricter per-endpoint policies stay. Measured
live with 200 concurrent requests to `/health`:

```text
33 x 200, 167 x 429
```

The residual is the one already recorded against T-41: behind the tunnel the
partition is the proxy address until the proxy is named in
`ForwardedHeaders:KnownProxies`, so per-caller budgets are per-tunnel until then.

**A fourth defect came out of the documentation.** The register's table had seven
fewer rows than the scorecard had findings — VULN-46 to VULN-49 and VULN-52 to
VULN-54 each had a detail section and a scorecard row but no table row — and the
prose count of closed findings had drifted from the table underneath it. The
scorecard's own header claims "one row per finding"; nothing checked that.
`bin/check-findings-register.py` now does, in five ways: ids in the scorecard must
appear in the table, table rows must appear in the scorecard, each needs a detail
section, the severity must agree, and the stated count must match the table. It
runs as part of `just sec`, and four mutations (delete a row, change a severity,
rename a section heading, edit the count) each make it exit 1.

## 6.14 An inbox nobody was checking

T-05 read "no SPF/DKIM/DMARC check", which is accurate and was also the least of
it. Reading the inbound path found three defects stacked on one another.

**Nothing verified the sender.** `EmailIngestionService` took every unread message
and handed it to `EmailTicketProcessor`. The `From:` header was logged and
otherwise dropped, so anyone who could deliver to the ticket address put text in
the staff queue. The application never speaks SMTP to the sender, so the only
evidence it can have is the receiver's `Authentication-Results`; a new
`SenderAuthentication` evaluates that header — an aligned `dmarc=pass`, or
`spf=pass` **and** `dkim=pass` — and an `AllowedSenderDomains` allow-list bounds
which domains this inbox serves. The forged case is precisely a message with no
such header, so it fails closed, and the setting that would relax it is explicit
and off by default.

**No email ever became a ticket.** The processor created every ticket with the
literal customer id `"system-email"`, and `TicketLifecycle` answers
`Customer not found` for an id no account has. Every message failed, stayed
unread, and was retried every five minutes. The unit test could not see it because
it mocks `ITicketLifecycle`: it asserted the command that was built, never that the
command could run (the VULN-33 pattern, again). Restoring `"system-email"` in the
new integration test reproduces `Customer not found` exactly.

**A second invented identity underneath.** Once the customer id was real, the insert
still failed: `new TicketContext("system")` writes an audit row whose `UserId` is a
foreign key to `AspNetUsers`, so an actor that does not exist rolls back the whole
ticket. The audit actor is now the sender. The same shape sat in
`DispatchController.AssignTicket`, found by the same search, and now uses the
signed-in administrator.

The proof posts three messages to a real IMAP server and reads the outcome from the
application's own log and database:

```text
ok   exactly one message was accepted (1)
ok   the other two were refused (2)
ok   the forged sender is refused for being unauthenticated
ok   the authenticated stranger is refused for being off the allow-list
ok   the vouched-for message is accepted as verified
tickets: [('Probleme de collecte', 'habitant@desgoffe.be')]
customers: ['habitant@desgoffe.be']
```

**Residual.** A deployment with no receiver that writes `Authentication-Results`
cannot authenticate anything; the setting is explicit because the alternative —
guessing — is what this finding was.

## 6.15 Where the data stops

The last open threat in the model was not a missing control but a missing
distinction: `Settings.llm_provider` defaulted to `openai`, so an unset variable
sent ticket prose, customer names, addresses and phone numbers to a hosted
provider, and nothing recorded whether anyone had agreed to that. Three questions
had been collapsed into one setting — *where the model runs*, *who agreed to it*,
and *what actually leaves*.

They are separated now. The default is the local server; a hosted provider is
refused unless `ALLOW_THIRD_PARTY_LLM=1` acknowledges it, and the refusal is
enforced at both entry points (`validate_llm_config`, which the chat handlers map
to a `503`, and `build_llm`, so a direct caller cannot route around it). What a
hosted provider receives is minimised: email addresses, phone numbers and IBANs
are replaced in message bodies and in tool-call arguments — a customer address
used as a tool argument leaves exactly like a ticket body does — while the
checkpoint keeps the real values, so the platform's own record and the calls back
into our services are untouched. Local providers are never redacted.

Measured in the deployed image, with the service's own code and environment:

```
provider=llamacpp   ack=false -> allowed
provider=openai     ack=false -> refused: ... sends ticket and customer data to a third party
provider=openai     ack=true  -> allowed
provider=openrouter ack=false -> refused
```

The unit suite pins the halves the runtime check cannot see: that the address is
absent from the request a hosted model actually receives, that a local model still
sees it, and that ticket ids, ISO timestamps and amounts survive redaction rather
than being flattened along with the identifiers.

**What this does not prove.** The acknowledgement is an operator's assertion; code
cannot tell a signed data processing agreement from a hopeful one. Redaction
removes direct identifiers, not the prose that makes a ticket recognisable. So
T-22 is Partial: the code half is finished and measured, the contractual half is a
decision that belongs to the data controller.

## 6.16 A policy that allowed the thing it forbids

The Content Security Policy had been counted as a control since the first pass.
Read as a header it looks strict: `default-src 'self'`, named CDN origins, no
wildcards. Read as a *rule*, `script-src 'self' 'unsafe-inline' 'unsafe-eval'`
permits precisely what a CSP exists to stop — inline `<script>`, inline event
attributes, and `eval`/`Function()`. With AI output and ticket prose both reaching
the DOM, that header was the kind of control that ends a review rather than
starting one.

It is now a nonce policy. A random 128-bit value is issued per response,
`script-src` names it and neither token, and every inline block in the fifteen
views that has one stamps it. Two consequences had to be handled, and both were
found by needing them to work:

- **Thirty-one inline handlers cannot be nonced at all.** They are now
  `data-csp-click` / `data-csp-change` / `data-csp-confirm` attributes dispatched
  by one file to handlers the page registers, with the trivial verbs
  (`reload`, `history.back()`, a redirect, opening another port) in the
  dispatcher.
- **htmx compiles `hx-on:` with `Function()`.** The one form that used it — the
  comment box resetting after a successful post — now declares
  `data-reset-on-success` and our own `htmx:afterRequest` listener performs it,
  so `'unsafe-eval'` could go.

Converting the handlers turned up a defect nobody had reported: the comment
toolbar's five buttons called `insertFormat` and `insertMention`, which **no
script defined**. They had thrown `ReferenceError` since they were written. They
are implemented now.

One more defect surfaced only because the live check had to pass reliably: the
nonce was standard base64, whose `+` and `/` Razor HTML-encodes when a view stamps
the attribute. Whenever the nonce contained `+` — about one response in three — the
rendered attribute read `&#x2B;…` and no longer matched the header as text. A
browser entity-decodes the attribute, so the policy was enforced correctly
throughout; what broke was every textual check of it, the review's own included.
The value is base64url now, the alphabet is pinned by a test over 200 responses,
and forty consecutive renders show zero mismatches where one in three did before.

Verified at three levels, and the third exists because the first two cannot see a
button that does nothing: the header itself (four integration tests asserting a
per-response nonce, neither token, the CDNs the views actually load, and a nonce
alphabet that needs no escaping); the
structural invariant (no inline handler in forty-odd views, no unnonced block,
nonce issued by the emitter) as scorecard row `VULN-57`; and a live pass over five
authenticated pages checking that every declared action resolves to a registered
handler and every block parses. A headless Chrome load of the anonymous pages
produced **zero CSP violations**, which is the check that the policy did not
break the CDN assets it still has to allow.

**Residual, stated rather than implied.** `style-src` keeps `'unsafe-inline'`
because Razor and Bootstrap emit `style=""` attributes that no nonce can cover and
that cannot execute script. `img-src` allows `https:`, so a payload that reaches
the DOM can still beacon out through an image URL. Neither is script execution;
both are recorded.

## 6.17 Nobody was being told

The review carried a table of recommended alerts from the first pass, and the
"known weaknesses" table said plainly: *no alert rules — nobody is told when
something happens*. Reading `monitoring/prometheus/prometheus.yml` showed the
sentence was generous. There was **no `rule_files` directive at all**, so no rule
had ever been evaluated by anything. Seven waves of analysis had produced a
recommendation that lived in a document, where the only thing making it look
present was that someone had written it down.

Seven rules now load in the running Prometheus, written against metric names
queried from that instance rather than copied from documentation —
`microsoft_aspnetcore_hosting_http_server_request_duration_count` carries
`http_response_status_code`, `http_route` and `error_type`, which is what makes a
5xx-ratio rule and a per-route denial rule possible at all:

| Rule | Expression | Threshold |
|---|---|---|
| `GaramaticTargetDown` | `up == 0` | 2 min |
| `GaramaticServerErrorRate` | 5xx / handled, per job | > 5% over 5 min |
| `GaramaticMetricsMissing` | `absent(...)` | 10 min |
| `AuthenticationFailureSpike` | 401s per job | > 20 in 5 min |
| `LoginFailureSpike` | password attempts − successes | > 5 in 15 min |
| `AuthorizationDenialSpike` | 403s per job | > 20 in 5 min |
| `RateLimitSaturation` | 429s per job | > 50 in 5 min |

**A rule that has never fired is a paragraph with syntax.** `promtool test rules`
feeds synthetic counters through each expression: ten cases, three of which assert
that *nothing* fires below the threshold. Confirmed by mutation — moving any of
seven thresholds (`up == 0` → `up < 2`, five numeric limits, and
`absent(request metric)` → `absent(up)`) turns the test red.

The first mutation run reported all five mutations caught. They were all the same
error — `path '/p/alerts.yml' does not exist` — because the container runtime on
this laptop does not share `/tmp`, so the mount arrived empty. Rerun from `$HOME`,
seven of seven fail for the right reason. A mutation study that fails for the
wrong reason is worse than none: it produces exactly the confidence it was
supposed to deny.

**Evidence from real traffic.** Forty unauthenticated requests, deliberately under
the 50-token global budget so they would be 401s rather than 429s:

```
GaramaticTargetDown          state=inactive health=ok
GaramaticServerErrorRate     state=inactive health=ok
GaramaticMetricsMissing      state=inactive health=ok
AuthenticationFailureSpike   state=firing   health=ok   value=36.16
LoginFailureSpike            state=inactive health=ok
AuthorizationDenialSpike     state=inactive health=ok
RateLimitSaturation          state=inactive health=ok
```

**What this does not cover.** There is no Alertmanager and no receiver, so an
alert is evaluated, exposed at `/api/v1/alerts` and visible as the `ALERTS` metric,
but it pages nobody — where alerts go is a deployment decision, not code. The .NET
exporter carries no client-address label, so the 401 and 403 rules aggregate per
service: enough to notice credential guessing, not enough to attribute it. Both are
in T-70's status.

## 6.18 An idle timeout wearing a lifetime's name

The record for T-31 said "8 h sliding lifetime" for six waves, which reads like a
bound and is not one. Sliding expiration restarts the clock on every request, so
`ExpireTimeSpan = 8h` describes **abandonment**, never a maximum: a session in
continuous use never expired, and a cookie stolen from a busy staff member stayed
valid for as long as the thief kept using it. The control was present, configured
as written, and unbounded in the only sense that matters.

The cap now travels inside the authentication ticket, because that is the only
place that survives both sliding renewal and the security-stamp refresh — a claim
would have been regenerated every 30 minutes and silently reset the clock:

```csharp
options.Events.OnSigningIn = context =>
    context.Properties.Items[AbsoluteSessionPolicy.StartedAtItemKey] = /* now */;

options.Events.OnValidatePrincipal = async context =>
{
    if (!AbsoluteSessionPolicy.HasExpired(startedAt, now, lifetime)) return;
    context.RejectPrincipal();
    await context.HttpContext.SignOutAsync(IdentityConstants.ApplicationScheme);
};
```

Two decisions are worth stating. A ticket with **no** stamp is refused, not
granted an unbounded life — the fail-closed direction, at the cost of one
re-authentication for sessions minted before the change. And a malformed
`Session:AbsoluteLifetimeMinutes` falls back to the 12 h default rather than
throwing at startup or lifting the cap, so a typo cannot disable the control.

**The test split follows the failure modes.** `AbsoluteSessionTests` pins the
boundaries of the decision; `AbsoluteSessionWiringTests` reads the options the
application actually registered for `IdentityConstants.ApplicationScheme` and
drives the real events. The second exists because the first kind of suite passed
happily elsewhere in this review while nothing was wired to it.

The scorecard row slices the `ConfigureApplicationCookie` block and the
`OnValidatePrincipal` block and pins both refusal branches. **My first version of
that row grepped the guard's name**, so `return false;` inside it stayed CLOSED —
the name-not-property defect, produced by the row written to catch it. The fourth
mutation found it, and the bodies are pinned now.

T-31 stays **Partial**: `SameSite=Lax` remains (a `Strict` cookie is not sent on
the first navigation from a mail client, which breaks the magic link), and behind
the tunnel `SameAsRequest` emits no `Secure` until the proxy is named.

## 6.19 A cookie set `Lax` for another cookie's reason

The record had said for several waves that `SameSite=Strict` was impossible on the
staff cookie because *"a `Strict` cookie is not sent on the first navigation from a
mail client, which breaks the magic link."* That sentence is about
`portal_session` — the cookie the mailed link actually sets — and it was never true
of the Identity application cookie, which is issued by a same-site form POST at
`/Identity/Account/Login`. A correct statement attached to the wrong object, and
the object it was attached to was the one being left weak.

Two facts from the code decide it. The verify endpoint appends `portal_session`,
not the application cookie. And no external identity provider is registered —
`AddGoogle`, `AddMicrosoft` and `AddOpenIdConnect` appear nowhere, so
`GetExternalAuthenticationSchemesAsync()` returns nothing and there is no
cross-site sign-in path at all. The scaffolded external-login pages are dead code
without a provider, which is exactly the kind of thing that makes a constraint look
real while nothing can exercise it.

| Cookie | Setting | Reason |
|---|---|---|
| `.AspNetCore.Identity.Application` (staff) | `Strict` | issued by a same-site POST; no provider signs staff in cross-site |
| `portal_session` (citizen) | `Lax` | the first request genuinely comes from a mail client, and the redirect that follows inherits that initiator's site |

**The cost is stated next to the setting, not discovered later**: a deep link to a
staff page followed from an email arrives with no cookie, so the first request
shows the login page and the second works.

Observed on the rebuilt container:

```
POST /Identity/Account/Login   ->  302
Set-Cookie: .AspNetCore.Identity.Application=…; path=/; samesite=strict; httponly
```

No `secure` attribute appears, because the app sees HTTP behind the tunnel — the
remaining T-31 residual, and the reason it stays **Partial**.

`../proofs/agent_delegation_e2e.sh` passes **21/21** against that container, so nothing
server-side was relying on `Lax`. The honest limit: SameSite is enforced by
browsers, so curl cannot demonstrate a cross-site navigation in either direction.
That half rests on the two facts above and on the assertion in
`SameSiteWiringTests`, which reads the options the application registered rather
than the source text.

## 6.20 An empty allow-list that allowed everything

Chasing T-31's last residual — whether naming a proxy really produces a `Secure`
cookie — produced a different answer than the question. The app cleared both
forwarded-header trust lists and the comment said why:

```csharp
// Trusting every proxy (or the implicit loopback default) would let any caller set
// X-Forwarded-For and pick its own partition …
options.KnownIPNetworks.Clear();
options.KnownProxies.Clear();
```

Measured against the running app, that conclusion is backwards:

```
no proxy named          + X-Forwarded-For: 203.0.113.7  ->  app sees 203.0.113.7
127.0.0.1 named         + X-Forwarded-For: 203.0.113.7  ->  app sees 203.0.113.7
192.0.2.9 named         + X-Forwarded-For: 203.0.113.7  ->  app sees 127.0.0.1
```

With both lists empty the middleware does not check the peer at all — an empty
list is the *absence* of a restriction, not a restriction to nothing. So the
default handed every caller the client address, and every partitioned rate limiter
keys on it: `login` (5 attempts per 15 min), `write` (30 per 5 min), `ai`, and the
global budget. The comment described a control the code had removed.

**Fixed** with a rule rather than a value: no named proxy means
`ForwardedHeaders.None`. A named proxy enables the feature and is the only peer
whose headers are read; an unparsable entry narrows trust (it is skipped) rather
than widening it.

The observable is the address the application logs for itself, and
`../proofs/forwarded_header_trust.sh` asserts all three cells, including the one
that proves the list constrains trust instead of decorating it.

**An earlier measurement had said otherwise, and why.** A previous wave tested
this by spending a staff member's `write` budget and concluded a forged
`X-Forwarded-For` did not escape it — true, and irrelevant: that limiter partitions
by *user* when the caller is signed in, so the address never entered the key. The
claim was measured on a limiter that could not observe the property. Section 23 of
`security-review/proofs/RUNTIME.md` records the correction.

## 6.21 A service nobody had read, and the mail it sends

Ten waves of review produced `VULN-01`–`VULN-62` without once opening
`mailing-service/src`. It was scanned as a container (`trivy`), as a dependency
graph (OSV over NuGet) and as a build input (`trivy config`), and it appeared in
the threat model only as a box on a data-flow diagram. Reading it took an hour and
produced two findings, because two things were true at once: it has **no test
project**, and its only interesting surface is a route the scanners never reached.

### `POST /send` relayed mail for anyone who asked (VULN-63, T-72)

```csharp
app.MapPost("/send", async (EmailSendEvent request, EmailService emailService, ...) =>
{
    await emailService.SendEmailAsync(request.ToEmail, request.Subject, request.BodyHtml);
```

No credential, no address validation, and `8087:8080` published on every
interface. Measured:

```
$ curl -X POST http://localhost:8087/send -d '{"to_email":"victim@elsewhere.example",
    "subject":"Your account is locked","body_html":"<p>Click https://evil.example</p>"}'
200 {"status":"sent","to":"victim@elsewhere.example"}
$ curl http://127.0.0.1:8025/api/v2/messages   # Mailhog
to: ['victim@elsewhere.example'] | subject: ['Your account is locked']
```

The recipient, subject and body are the caller's, and the mail leaves under
`SendGrid:FromEmail` — the sender a municipality uses for real notifications. The
test stack sets a live SendGrid key by default, so in that configuration it is an
open relay from a trusted domain.

The route now requires `Authorization: Bearer $MAILING_SEND_TOKEN` (fixed-time
compare, unset means refuse), and the check sits inside the route *before* the
send. `SendEmailAsync` gained the validation that both entry points needed — a
bare addr-spec, no CR/LF in address or subject, bounded subject and body — because
a display name would let a caller write `"Trusted <real@example.com>"` and have
the client show the trusted name. Measured after the change: anonymous `401`,
wrong token `401`, correct token `200`, display-name recipient `400`, CR/LF subject
`400`, and Prometheus still scraping through the token gate.

### The email body was built from unescaped event data (VULN-64, T-73)

```csharp
description = ticket.Title;                       // ticket-masala, citizen input
<p><strong>Description:</strong> {description}</p>  // straight into the HTML body
```

`Ticket.CreateFromPortal` sets the title from the citizen's own description (first
50 characters) and the contract mapper publishes it on `ticket.created`, so the
injected value reached the template unaltered. The same system's Python composer
in `agentic-service` calls `html.escape` on every field; the C# one escaped none —
which is what makes this a defect and not a style choice. Every string parameter
of every builder is now encoded (25 across 7 methods), checked by
`bin/check-mail-template-escaping.py`. Measured through the broker, with a real
event: a title of `<img src=x onerror=alert(1)>` was delivered as
`&lt;img src=x onerror=alert(1)&gt;`.

### What this says about the method

Both findings sat in a service that (a) the automated scans classified as clean,
(b) the threat model drew as a box, and (c) had no tests to fail. The lesson is
narrower than "read everything": a service with a single route and no suite is
*a blind spot by construction*, because every technique used in this review
depends on either a scanner-visible surface or a test that can go red.
`mailing-service` now has a test project (51 tests), six mutations in
`../proofs/mutation-vuln-63-64.sh`, and two checkers in `just sec`, so the next wave
inherits a way to fail rather than a paragraph of confidence. The mutation run also
found a defect in the tests it was validating: they pushed the payload through only
some parameters, so deleting the encoding of `priority` left every test green. Each
template is now exercised once per string parameter.

## 6.22 The money path: three defects behind one broken test build

`odoo-integration` turns a resolved ticket into an Odoo invoice. Its orchestration —
`InvoiceStateMachine` — is the one class in this repository that moves money, and nothing
in the test project constructed it: the ten test files covered the circuit breaker,
serialisation, LiteDB, metadata and health checks.

The reason turned out to be mechanical. In June, `IPendingInvoiceStore` gained two
members, and the fake that implements three store interfaces was never updated:

```
error CS0535: 'FakeInvoiceRepository' does not implement interface member
              'IPendingInvoiceStore.FindPendingInvoiceByTicketIdAsync(string)'
```

Confirmed against unmodified `HEAD` in a throwaway worktree. `dotnet test` therefore
failed at *build* time, so **no test in that project has run for six months**. The service ships
its own GitHub workflow that runs that command, but CI here is local (`just ci`), and it
did not include this project.

With the suite compiling again — 67 tests, three of which had gone stale and now pass
after their missing setup was added — reading the path produced three further findings.

### Duplicate invoices on concurrent redelivery (VULN-65, T-74)

The consumer starts a task per delivery:

```csharp
var task = ProcessMessageAsync(sender, ea, ct)
    .ContinueWith(_ => _activeTasks.TryRemove(taskId, out var _), ...);
```

Deduplication (`FindProcessedTicketAsync`) and creation (`CreateInvoiceAsync`, which
searches Odoo by `ref` then creates) are both check-then-act, and Odoo has no unique
constraint on `ref`. Measured at that boundary with a fake that separates lookup from
creation the way two network calls do:

```
3 concurrent deliveries, no gate  -> 3 posted invoices
3 concurrent deliveries, gate     -> 1
```

A per-ticket gate — refcounted, so the dictionary does not grow per ticket — now covers
the pair. Different tickets still run in parallel, which a test measures.

### Unvalidated money (VULN-67, T-76)

The amount arrives on a message and `AutoPostInvoices` defaults to true, so anything
accepted becomes a posted, numbered entry. Nothing checked it: negative unit prices, a
VAT rate of `5` where `0.05` was meant, four extra zeroes. The demo's own seeder also
publishes `amount: ticket.billable_amount || 0`, so every seeded resolution produced a
**€0 posted invoice**. Now the boundary refuses malformed values before any RPC, and zero
is an explicit `NothingToInvoice` acknowledgement rather than a posting or a dead letter.
Measured live on the running stack:

```
amount    0  -> "Ticket WS-ZERO-1 resolved with billable amount 0; nothing to invoice"
amount  150  -> "Created Odoo invoice 25 for ticket WS-PAID-1 ... status: posted"
amount  -75  -> "Refusing to invoice: unit price -75.0 is negative" ... "Added to DLQ"
```

### Retry decided by wording (VULN-68, T-77)

`IsRetryableError` lower-cased the exception message and looked for `"timeout"`,
`"connection"`, `"temporarily unavailable"`, `"circuit breaker"`. That message
interpolates Odoo's own error text (`Odoo error: {errorMessage} (Code: {errorCode})`), so
a deterministic rejection whose text mentioned a connection was retried three times,
while a genuine timeout described in other words was dead-lettered as permanent. The
thrower now sets `OdooException.Retryable`; the one site that knows is the circuit breaker.

### Two of our own mistakes, caught by the new tests

The first `NothingToInvoice` version tested `ticket.Amount <= 0`, which swallowed a
negative amount as "nothing to bill" — the exact confusion the change was meant to remove.
And the negative-amount test was written against a permissive fake, so it asserted on the
wrong layer: it now runs the real state machine over the real invoice service, and asserts
that no RPC happens at all.

## 6.23 The two services nobody had opened

`masala-web` and `garamatic-web` are nginx images serving built HTML: no request handler,
so no injection surface for a scanner to find, and both had been through the supply-chain
and image scans. What had never been read is the server config — which is where the
controls live on a service like this.

Three findings, all measured on the running containers rather than argued:

```
GET :8091/                     -> X-Frame-Options, X-Content-Type-Options, X-XSS-Protection
GET :8091/assets/main-*.js     -> (no security header at all)
GET :8090/  (garamatic-web)    -> (no security header at all), Server: nginx/1.27.5
```

The first is nginx's `add_header` inheritance: the cache location declared its own
`Cache-Control` and thereby dropped everything the server block set, for exactly the
responses carrying the site's JavaScript. The portal hit the same trap earlier; nothing had
looked at this service. The third finding is simply an empty config.

`masala-web/config-viewer.html` ships on the published site and loaded `cdn.tailwindcss.com` — an
unpinned compiler that runs in the visitor's browser — plus four cdnjs resources with no
`integrity`, on a site with no CSP. Twelve inline handlers across the pages and partials
would have forced `script-src 'unsafe-inline'` in any policy that tried to constrain them.

All three are fixed and the policy is real: `script-src 'self'
https://cdnjs.cloudflare.com` with no `'unsafe-inline'`, Tailwind compiled at build time,
every cdnjs resource SRI-pinned after proving the files are byte-identical regardless of
User-Agent (a resource that varies by UA would fail closed and break the page).

Verified by running the pages under the delivered policy in headless Chromium, because a
header and a policy are not the same claim: the viewer's module executed and Prism
highlighted the output (`token comment` markup in the rendered DOM), and garamatic-web's
script filled `#uptime` — with no CSP violation logged on either. `bin/check-web-headers.py`
is the gate, and it fails if it parsed fewer `location` blocks than the file declares,
because a checker that reads a subset reports CLOSED for code it never saw. That is not
theoretical: the first version of this checker reported `VULN-69` closed while inspecting
one block out of three.

## 6.24 Every service held the same broker credential

The stack had per-service HTTP credentials and one AMQP account: `ticket-masala`,
`gatekeeper-api`, `mailing-service`, `odoo-integration`, the three agentic containers, the
seeder and both heartbeat containers all connected as `garamatic`. The broker could answer
"is this caller authenticated?" and never "is this caller allowed?".

That is not a cosmetic gap. `mailing.queue` is bound to the `email.send` routing key, so any
holder of the credential could send arbitrary mail under the transactional-mail identity —
the harm §6.21 closed at the HTTP route, one layer down. And `odoo-bridge` is bound to
`event.invoice.create_requested` with auto-posting on, so one forged event becomes a posted
invoice.

Each service now holds its own account, and the publish authority is pinned by topic
permission rather than by the exchange alone. Two details took measurement to find, and both
are invisible in the RabbitMQ documentation's examples: binding a queue is a **write** to that
queue, and binding also needs **read** on the exchange. Without the first, every `QueueBind`
answered `ACCESS_REFUSED - write access to queue 'mailing.deadletter'`; without the second,
`ACCESS_REFUSED - read access to exchange 'event_exchange.dlx'`.

The claim is the denial, so it was measured as one (`security-review/proofs/broker_grants_live.sh`):

```text
ok   ticket-masala publishes email.send -> denied
ok   heartbeat publishes event.ticket.created -> denied
ok   ticket-masala reads mailing.queue -> denied
ok   seeder publishes event.ticket.created -> denied
```

`basic_publish` is fire-and-forget, so the first version of that probe printed **ALLOWED for
all four**, including the seeder whose grants are deny-all — the refusal arrives after the
call returns. The publisher-confirm channel is what makes the assertion mean anything, and
the live flows were then re-run to show the grants did not break delivery: an ingestion POST
through the gatekeeper produced mail in Mailhog and was consumed by four services.

One residual is stated rather than hidden: the gatekeeper is an ingestion relay, mapping an
arbitrary `eventType` onto `event.{type}`, so it can still forge any of the three namespaces
it validates. That is a property of the ingestion contract, not of the credential — and it
can no longer reach mail.

## 6.25 The front door of the event bus

The last two services nobody had opened were the static sites; this wave opened the one
*nobody had thought of as a service*: `gatekeeper-api` lives inside the ticket-masala
repository, and it is the only unauthenticated-ish way into the event bus.

Two defects, one behind the other. `portal/nginx.conf` carried a catch-all `location /api/`
that proxied to the gatekeeper **and injected the machine key**, so the citizen-facing web
server authenticated itself for whoever asked. Measured:

```text
POST http://localhost:8093/api/ingest   (anonymous)  -> 202
POST http://localhost:8086/api/ingest   (anonymous)  -> 401
```

Four seconds later Mailhog held `Payment Received - Invoice #INV-PROBE-1` for the address in
the payload. That is §6.21's open relay reached through a second door, needing no credential.
The SPA never used the route — it calls `/api/portal/*` — so the proxy is gone, the portal
holds no gatekeeper key, and `location ^~ /api/` answers 404 rather than letting the SPA
fallback return a page.

Underneath it, the ingestion endpoint republished **any** `event_type` it was handed,
deliberately, "for forward-compatibility". With the key, a caller could assert
`payment.received` — a fact only the payment provider knows — with any recipient and amount.
`Gatekeeper:AllowedEventTypes` now declares the set; absent configuration means the intake
contract, present-but-empty refuses everything, and the legacy template path is bound too.
The broker's topic permission for that account is the exact alternation of the same list, and
`bin/check-broker-grants.py` fails if the two drift.

### What running the integration suite cost

Chasing regression cover for the contract change meant running `make test` — which had been
printing a *dependency* failure, so nobody read it as a broken gate:

```text
Container garamatic_integration_runner not started: condition "service_healthy" of service "odoo" not met
```

The `odoo` healthcheck called `wget`, and `odoo:17` has no `wget`. Behind that: two services
were given a broker host and no credentials, so ingestion could never publish even once the
probe was fixed. With both repaired the suite ran for the first time in this review —
**112 passed, 13 failed, 6 of 10 suites green**. Every failure is a premise a security fix
changed (the shared API key no longer reads tickets after VULN-50, updates need an antiforgery
token, agentic needs a delegated subject), and every ingestion assertion — including
`payment.received` — passes. That was recorded as an open finding: the harness had to learn to
mint a delegated identity, not have its assertions relaxed.

That work is done, and closing it found three defects that the suite had been hiding.

**The suite was speaking a retired auth model and testing cached images** (VULN-76). It
authenticated with one shared key that *was* the identity — exactly what AI-03 removed — so it
could not distinguish "the service refuses an unprivileged caller" from "the caller is
underprivileged". And `make test` built only the runner before `up`, so the services under test
came from whatever image was cached: one run exercised a 12:14 build of `agentic-service` while
the fix it was meant to verify was written at 21:01. Four configuration defects sat behind those
two symptoms — the agentic service had no API key at all (every protected route answered 503, which
the suite reported as an unreachable API), no broker credentials (so `/emails` answered 200 while
the broker logged `PLAIN login refused`), and two probes followed the login redirect and then
judged the login page's 200 as the API answering. `make test` now builds the stack it tests.

**The agent's REST routes forwarded no caller identity** (VULN-77). AI-03 bound the delegation
token on the chat, thread and approval handlers and nowhere else, so `/tickets`,
`/tickets/{id}`, `/tickets/{id}/resolve` and `/customers/{email}/context` reached the ticket API
as a bare `Service` principal and were refused with 403 — dead for the staff member they serve.
The unit suite could not see it because it stubs the client. The first fix bound them handler by
handler and missed `api_create_invoice`; the binding moved to a request-scoped middleware, which a
new route inherits.

**A refused state transition was reported as a server fault** (VULN-78). Resolving a ticket in
`Pending` returned 500 `INTERNAL_ERROR`. Three layers: `DomainException` had no arm in the error
mapping; the mapping itself was never invoked, because the pipeline calls
`UseExceptionHandler("/Home/Error")` and that page always answered HTML; and
`TicketResult.Fail(Exception)` discarded the exception type, so the controller could only guess
500. One mapping table now decides the status for the registered handler, the page and the
controller, and the page answers JSON to an API caller. Measured on the real pipeline, the same
request now returns **409** `application/problem+json`.

The suite is green for the first time in this review: `make test` exits 0 with **10 of 10 suites
passing and no failing assertions** (it previously managed 6 of 10 with 13 failures).

The cold start then caught a defect in our own broker grants: declaring a queue whose
dead-letter exchange is `event_exchange.dlx` needs **write on that exchange**, and
`odoo-bridge` was not granted it — so a fresh `make up` left the worker dead and failed on a
health condition, while the warm-broker proof from §6.24 showed every grant working. An
authorisation proof run against warm state tests the authorisation, not the bootstrap.

# 7. Dependency management (SCA)

| Source | Tool | Result (2026-12-12) |
|---|---|---|
| `masala-web` | `npm audit` | **0 critical, 0 high** — was 3 critical / 9 high; `npm audit fix` plus a `vite` major upgrade resolved them |
| `portal` | `npm audit` | **0 vulnerabilities** — was 1 critical / 8 high / 11 moderate |
| 59 NuGet packages (64 versions) | OSV batch API | **0 advisories** — `HtmlSanitizer` 9.0.892 → 9.0.967 and `Microsoft.AspNetCore.Identity.EntityFrameworkCore` 10.0.7 → 10.0.16 |
| Python (`agentic-service`) | `pip-audit` against `uv.lock` | **0 advisories** — was 97 advisories across 23 packages (`starlette`, `mcp`, `pyjwt`, `cryptography`, `python-multipart`); lockfile upgraded |
| Dockerfiles (10) | `trivy config` via nixpkgs | **0 unaccepted CRITICAL/HIGH/MEDIUM** — was 7: six images ran as root, one floated on `:latest` |
| Container images (7) | `trivy image` via nixpkgs | **0 fixable CRITICAL/HIGH** — was 218 across seven images, all in base packages; see below |

Three scans tell the story. On 2026-11-23 masala-web had 2 critical and portal
none; on 2026-12-12 both had gained a `cross-spawn` critical we had not touched,
because an advisory was published in between. That is the argument for scanning
continuously rather than once: the same lockfile changed meaning overnight.

**Determinism is part of the same chapter, and it was measured only in
appearance.** `VULN-17` was closed on the evidence that no `:latest` tag remained
— a grep for one string. The property that matters is whether the reference names
the bytes, and 33 references did not: `nginx:alpine`, `odoo:17.0`,
`rabbitmq:3-management-alpine`, `postgres:15-alpine` and every
`FROM mcr.microsoft.com/dotnet/sdk:10.0` in nine Dockerfiles all resolve to
whatever their maintainer published most recently. They are now pinned to their
**index** digests, which keeps one reference valid for every architecture and so
does not reopen VULN-19. `bin/pin-images.py --check` asserts the property offline
and runs inside `just sec`; unpinning one compose image and one Dockerfile base
each make it fail with the file and reference named.

`handlebars` mattered most — masala-web renders its templates with it, so the
advisory sat on the request path, not in a dev tool. `vitest` was a development
dependency, and we say so rather than inflating the count. `HtmlSanitizer` runs on
anonymous ticket input, so its DoS was reachable in use.

**What we implemented.** `npm audit fix` in both packages, then `vite` 5 → 8 in
masala-web, which was the only remaining high and needed a major bump (the
handlebars plugin already declares `vite ^8` as a peer). Both trees now report
zero advisories, and both still build: `npm run build` and `npm test` pass in
masala-web (29 tests), `npm run build` and `npm run lint` pass in portal. On the
.NET side `HtmlSanitizer` went to 9.0.967 and
`Microsoft.AspNetCore.Identity.EntityFrameworkCore` to 10.0.16, taking the OSV
result for 59 packages to zero.

**Container images, scanned properly (2026-12-13).** Every scan above reads
*declared* dependencies. None of them can see the distribution packages inside an
image, and that is where the largest exposure in this stack was hiding. `trivy`
and `syft` come from `nixpkgs`, so the check is reproducible on any machine with
nix rather than depending on tools installed by hand (`just sca-images`).

| Image | Base | CRITICAL/HIGH before | after |
|---|---|---|---|
| `portal` | alpine 3.21.3 | **80** | **0** |
| `masala-web` | alpine 3.21.3 | **80** | **0** |
| `agentic-service` | debian 13.8 slim | **56** | 47, none fixable |
| 4 × .NET services | ubuntu 24.04 chiselled | 1 each | 1 each, accepted |

Not one of the portal's 80 came from our source: `libexpat` 13, `libxml2` 13,
`libssl3` 9, `libcrypto3` 9, `libpng` 6, `curl` 5. The image shipped a base whose
packages had known fixes the image never took — the cold-chain root cause from the
lecture, in our own build. `apk upgrade --no-cache` and `apt-get upgrade` close
them; both images now scan clean.

What remains is reported rather than hidden. The agentic image keeps 47
`util-linux` advisories for which Debian publishes **no fix** (switching to
`bookworm` was measured and is worse: 87 findings, 16 fixable). The four .NET
images carry `CVE-2026-136270` in `libc6`; their chiselled base has no package
manager, and the newest published base still ships the vulnerable version, so it
is recorded in `security-review/sca/accepted.tsv` with that reason.

The gate fails only on findings it can actually act on — fixable, not accepted —
and that distinction was mutation-tested: deleting the accepted entry flips it to
`exit 1`. An SBOM per image is written alongside (`syft`, CycloneDX; 1275
components for the portal).

**The Python tree, audited against its lock (2026-12-13).** `agentic-service` had
no dependency audit at all; `uv.lock` pinned the tree but nothing read it.
`pip-audit -r` against the exported lock found **97 advisories in 23 packages**,
including `starlette`, `mcp`, `pyjwt` and `cryptography` — all with fixes. The
upgrade closed them, with one instructive failure: the newest `mcp` is a major
bump that removed the `completion()` API the server calls, so the tests failed at
collection. We took the newest **1.x** that carries the fixes rather than pinning
a broken major, and the 263-test suite passed at that stage (333 at the final
snapshot, §11). The gate runs from the
lockfile, not a live venv, so CI does not need the environment resolved first.

**Build input, not just build output.** Every scan above inspects an artefact.
None of them can see that an image runs as root or that a tag floats, and a
service can be functionally correct and still misconfigured. `trivy config`
(via nixpkgs, `just sca-iac`) found seven such findings: six Dockerfiles with no
`USER`, and one `:latest`. All seven are fixed — the portal and masala-web now
build on `nginx-unprivileged` with `USER 101`, the .NET images already used
`USER 1654`, and the integration test-runner declares `USER node` with its
writable mounts handed to that uid by the Makefile. The accepted-list is **empty**:
the one entry it carried claimed the runner bind-mounts the Docker socket, which
it never has, so the suppression was removed rather than re-worded. The gate was
mutation-tested both ways — deleting `USER node` and floating a tag each return
`exit 1`.

Scope note: this trivy build does not detect compose files (measured: only
Dockerfile targets appear in its JSON), so compose-level properties — published
management ports, default credentials, network tiers — are asserted by
`security-review/proofs/scorecard.sh` (VULN-07, VULN-14) instead. The script header says so.

**Re-scan and remediation (2026-12-23).** A live `just sec` run after the report
freeze flagged two newly published advisories in the same registry-backed rows:
`parse5` (High, denial of service, GHSA-wp8c-jm64-5g84) inside `masala-web`'s
`jsdom` dev dependency chain, and `YamlDotNet` 16.3.0 (Medium, recursive node
hashing stack exhaustion, GHSA-r5w3-c3gf-w53h, fixed in 18.1.2). Neither was a
regression from this review — only the advisory feed had moved, which is the
continuous-scanning argument above demonstrated on this repository. Both were
fixed the same day: `npm audit fix` moved `parse5` to 8.1.1 (0 vulnerabilities,
29 tests pass, build green), and `YamlDotNet` went to 18.1.2 in
`TicketMasala.Domain` and `TicketMasala.Web` (OSV: 0 advisories, solution builds
with 0 errors, 596 tests pass). VULN-09 and VULN-10 report CLOSED again; the
updated `masala-web` lockfile and `.csproj` changes are part of the submission
diff.

**Recommendations.** Add `npm audit --audit-level=high`, `bin/osv-dotnet.py`,
`bin/python-audit.sh` and `bin/iac-scan.sh` to CI so this cannot regress; commit
the updated lockfiles; enable Dependabot or Renovate; pin images by digest now
that an SBOM exists to diff against.

# 8. Secrets management

**What we found**

| Finding | Problem |
|---|---|
| VULN-01 | OpenAI API key committed in `ticket-masala` history (`LocalCache.cs`, commit `308e528`); removed from HEAD but still in git history |
| VULN-03 | `VITE_PORTAL_SECRET` was inlined into the public JavaScript bundle by Vite; the SPA also sent `X-Portal-Secret` itself |
| VULN-05 | `X-Api-Key: demo-api-key` hard-coded in `portal/nginx.conf`, so it ships inside the image |
| VULN-06 | Compose fell back to a known default key when a variable was missing |
| VULN-07 | Default admin passwords, published in `demo/docs/ADMIN-PASSWORDS.md`; management planes bound to every interface |

Checked and **not** a finding: `portal/.env.production` is committed but holds
only comments, no values. `.env` files are gitignored.

**What we implemented.** Every default is gone from both compose files and from
the integration-test composition: `${VAR:?…}` makes compose refuse to start
without a real value, covering `AGENTIC_API_KEY`, `GATEKEEPER_API_KEY`,
`LLAMA_API_KEY`, `RABBITMQ_USER`, `RABBITMQ_PASSWORD`, `POSTGRES_PASSWORD`,
`ODOO_ADMIN_PASSWORD` and `GRAFANA_ADMIN_PASSWORD`. A new `make secrets` target
generates 48-hex-character values into the gitignored `.env`, so the demo stays
one command to start while nothing known is shipped.

The broker no longer creates a `guest` account at all: RabbitMQ is started with
`RABBITMQ_DEFAULT_USER/PASS` from the environment, and every consumer, the
seeding scripts, `demo/scripts/verify.sh` and the integration tests read the same variables.

The seeded Identity accounts had the same problem one layer down:
`UserSeedStrategy` falls back to a fixed password per role when
`MASALA_SEEDED_ADMIN_PASSWORD` and its two siblings are unset, and those passwords
were published in the demo docs. Compose now requires all three, `make secrets`
generates them, and every document that used to print `Admin123!` now points at
the variable instead.
Odoo's first-boot script rotates the built-in `admin` password to
`ODOO_ADMIN_PASSWORD` before authenticating, and `scripts/odoo-seed.py` now refuses to run
at all if that variable is missing. `demo/docs/ADMIN-PASSWORDS.md` was rewritten
to explain where credentials live instead of listing them.

Admin and observability planes are bound to `127.0.0.1`: RabbitMQ (5672/15672),
Odoo (8069), Grafana (3000), Prometheus (9090), Loki (3100), Tempo (3200/4317/4318),
cAdvisor (8094), Mailhog (1025/8025). The application surfaces stay published so
the demo still works from a browser (portal 8093, ticket-masala 8085, gatekeeper
8086, mailing 8087, agentic 3001, showcase 8092, the two web front ends and the
health dashboard) — those are the ports the demo audience actually needs.

The portal secret is gone from the browser entirely: `DashboardPage.tsx` sends no
credential, and `portal/nginx.conf` injects `X-Portal-Secret` for `/api/portal/`
from `${PORTAL_SECRET}` at request time (same `envsubst` filter, extended to two
variables). `PortalsApiController.ValidatePortalSecret` now **fails closed** when
`Portal:Secret` is unset — it previously returned `true`, so an unconfigured
deployment served every citizen's tickets — and compares with
`CryptographicOperations.FixedTimeEquals` instead of `==`. Portal-created customer
accounts no longer get the literal `Portal@123`; each gets 32 random bytes.

`portal/nginx.conf` is now rendered at container start via `envsubst` so
`VULN-05` no longer bakes `demo-api-key` into the image, and security headers
(`Content-Security-Policy`, `Permissions-Policy`, `Strict-Transport-Security`)
were added (`VULN-15`). The agent and MCP servers fail closed when the key is
missing (section 5.2). Committed `.vs/` artefacts were untracked from
`ticket-masala` (`VULN-13`, staged in the index; earlier commits remain in git
history) and `RequireConfirmedEmail` was enabled (`VULN-16`).

**Recommendations**

1. **Revoke the leaked OpenAI key first.** Removing it from history does not
   un-leak it. Then purge history (`git filter-repo`) and re-clone.
2. Remove the browser secret (VULN-03); authenticate the portal with a
   server-set `HttpOnly` session cookie.
3. Inject runtime secrets (Docker secrets or an env file outside the repo), not
   build-time literals in images.
4. One credential per service instead of one shared agent key (also fixes T-03).
5. `gitleaks` as a pre-commit hook and CI gate; `.gitleaks.toml` keeps the
   allowlist to specific literals so a real key under a test directory still fails.
6. Delete `demo/docs/ADMIN-PASSWORDS.md`; generate admin passwords at first start.
7. Rotation schedule for the remaining service keys.

# 9. Logging and monitoring

**What exists**

| Component | What it records |
|---|---|
| ticket-masala | ASP.NET logging (Information), OpenTelemetry traces via OTLP; login success/failure messages; `AuditService` for ticket changes |
| agentic-service | structlog events: approval requested / approved (with approver) / consumed, tool failures |
| promtail → Loki | All container logs |
| Prometheus | Scrapes 7 services + cAdvisor |
| Tempo | Distributed traces |
| Grafana | 4 dashboards: health, logs, service health, traces |

**Gaps**

| Gap | Effect |
|---|---|
| ~~**No alert rules**~~ | **Fixed (VULN-58 / T-70)** — seven rules now load in the running Prometheus and a promtool unit test proves each fires on its traffic shape and stays quiet below it; a real 401 burst fired `AuthenticationFailureSpike`. What remains is delivery: no Alertmanager receiver, so an alert is visible in the API and in `ALERTS` but pages nobody |
| Lockout disabled (T-30) | Fixed (VULN-47): `lockoutOnFailure: true` now activates the 5-attempt lockout and its log line |
| agentic-service does not log rejected authentication | Credential guessing against the agent leaves no trace |
| Agent tool calls logged without argument values | Fixed (VULN-53): every call writes `agent.tool_call` with subject, tool, thread, argument *names* and outcome. Values are deliberately absent — they carry customer data — so reconstructing an action needs the ticket, not the log |
| `X-Request-ID` accepted unvalidated (DAST-05) | Log forging; correlation ids can be spoofed |
| Email addresses in log lines (login, customer creation) | Personal data in logs without a retention limit — GDPR concern |
| No Loki retention configured | Logs kept indefinitely |
| `/metrics` public (DAST-01) | Internal metrics readable from outside |

**Recommended security events** (one structured event each, with user id,
role, source IP, request id): login success / failure / lockout; password reset
requested / completed; role change; 401/403 responses; approval requested /
granted / denied / consumed; every agent tool call with policy decision;
upload rejected; rate-limit hit; seed or admin endpoint used.

**Recommended alerts**

| Alert | Condition |
|---|---|
| Credential attack | > 20 failed logins or 401s from one IP in 5 min |
| Approval anomaly | Approval granted and consumed within 10 s, or > 3 denials per thread |
| Lockouts | Any admin or PM account locked |
| LLM cost spike | Agent requests per minute > 3× the 7-day baseline |
| Service down | Prometheus target down > 2 min |

Plus: validate `X-Request-ID` (`^[A-Za-z0-9-]{1,64}$`), mask emails in logs,
set Loki retention (e.g. 30 days), and serve `/metrics` on an internal port.

# 10. What we did not apply, and why

The assignment allows a practice or control to be left out if the reason is
stated. We separate two kinds of gap: **gaps in our review** (we could have done
it and did not) and **gaps in the system** (a control the project lacks; those are
the threats and findings above).

| Practice | Not applied | Reason | What would close it |
|:-------------|:---------------------|:--------------------------------------|:----------------------|
| DFD / STRIDE | Quantitative attack-tree or Monte-Carlo modelling; LINDDUN privacy analysis | STRIDE per element already exceeds what a four-level likelihood × impact matrix can use; privacy is covered only where personal data leaves the system (T-01, T-22) | An attack tree per Critical entry point; a LINDDUN pass once the portal handles real citizen data |
| Risk management | Monetary loss (ALE) and per-risk owner sign-off | We have no cost data for the organisation (a course project, not a running service); inventing euro figures would be worse than a relative scale | Add incident cost estimates and a named owner per Critical row when the system has a paying owner |
| SAST | Taint/dataflow rules tuned to this codebase; SAST in a CI gate | `semgrep` ran with community rulesets only; local `pre-commit` hooks are opt-in per clone | Write rules for the sink patterns found here (`innerHTML`, `FromSqlRaw`, `Path.Combine`); add `semgrep --error` to `.github/workflows/` |
| DAST | The MCP transport (HTTP/SSE tool protocol) | OWASP ZAP scanned `agentic-service`, `ticket-masala`, `portal` and the authenticated staff surface (§6.2), and the full stack was exercised end to end (§6.3–§6.25), but ZAP cannot speak MCP | Drive MCP with a scripted client against the live container and assert on tool results |
| DAST | A live prompt-injection run against a model | No LLM credential and no local model served at review time; the sink is proven, the model compliance is not | One recorded session per deployment model; treat model compliance as unverified until then (AI-01) |
| SCA | Compose-level IaC linting and automated dependency updates | Image scanning (`just sca-images`), Python audit (`just sca-python`), Dockerfile IaC (`just sca-iac`) and live `nuclei` (§6.2) were all applied; `trivy config` does not cover compose files (covered instead by `security-review/proofs/scorecard.sh`), and no Renovate/Dependabot bot is configured | Add a compose-aware linter and Renovate with a lockfile-only policy, since advisories move quickly (§7) |
| Secrets | A secret manager (Vault, cloud KMS), rotation automation | Single-host Docker Compose on home servers; introducing a secret manager is an infrastructure change we were not authorised to make | Docker secrets or `sops`-encrypted env files, plus a rotation runbook for the shared service keys (gatekeeper, agent, MCP, portal) |
| Secrets | Universal local `gitleaks` pre-commit enforcement | `scripts/pre-commit-secret-scan.sh` is wired in `.pre-commit-config.yaml` and runs in `just sec` / CI, with `.gitleaks.toml` narrowing rules to real credentials (verified with `ghp_…`, `glpat-…`, `sk_live_…` canaries). Local pre-commit hooks still rely on each developer running `pre-commit install` (an earlier 33-character `ghp_` probe was one character short of the rule length and proved nothing) | Run `pre-commit install` in every clone so catches happen before commit as well as in CI |
| Logging / monitoring | Alert rules, retention limits, SIEM forwarding | Seven rules now load and are unit-tested (§6.17); Loki retention and a delivery receiver are still unset | Set Loki retention; add an Alertmanager receiver; forward security events to a SIEM |
| All practices | Third-party penetration test, formal risk acceptance | Not available to a course project, and acceptance is the system owner's decision, not ours | Commission a test before any public deployment; record acceptance decisions with dates |

One practice does not apply as the assignment phrases it: **least-privilege
database accounts** (T-43). Production runs SQLite, which has no database users or
grants, so the control is meaningless here. The equivalent exposure — a process
that can write the database file and any path it can reach — is covered by the
container-user and file-permission recommendation in §3.1.

# 11. Conclusion

Looking back at a finished application showed how much security depends on
checking rather than assuming. Our first threat table described protections the
code did not have; verifying each claim against the source changed most of our
risk ratings. The integrations added in the second course carry most of the
risk, especially where an AI model can trigger actions: we fixed the worst of
those (agent self-approval, unauthenticated agent and MCP endpoints, fail-open
configuration) and confirmed the fixes with automated tests and DAST.

What remains is not a list of fixes. Of 84 findings, 83 are closed. One is open:
the leaked key needs an owner decision (revoke, then rewrite history), not code. Of
92 threats, 86 are fixed, 4 partial, 1 open and 1 not applicable — and the partials
are the ones code cannot finish alone: an operator's DPA assertion (T-22), prompt
injection, which cannot be shown impossible (T-07), a malware scanner deployed
rather than written (T-40), and a session-lifetime trade-off (T-31).

Everything we changed compiles and 996 tests pass (596 in ticket-masala — 523
web + 73 domain — 67 in odoo-integration, 333 in agentic-service), the stack runs, and the
detection rules are exercised by a unit test that fails when a threshold moves.
The outstanding work is delivery and deployment: where an alert page goes, which
proxy may set a forwarding header, and a browser-driven regression suite — none of
which is a defect in the code we reviewed.

The instrument that made this possible is `just sec`: one deterministic check per
finding, plus the consistency checkers that keep the register, the risk matrix and
this report describing the same system. It began at 17 open and reports 1, and on
the way it caught more defects in its own checks than in the code — a scorecard
row that could not fail, a gate that accepted a malformed digest, a mutation run
that proved nothing because the container could not see the file. A control we
cannot demonstrate with a command is one we have not verified; a check that has
never failed is not yet a check.

**Post-review hardening (2026-12-23).** A follow-up review after the snapshot
closed four residual gaps: the odoo-bridge invoice HTTP API now requires the
shared `X-Api-Key` credential and its host port is loopback-only; the MCP
server's `/metrics` endpoint now enforces `METRICS_TOKEN` like the other
services; the direct `/emails` API route now requires the same out-of-band
approval as the agent tool; and Gatekeeper's API-key comparison is constant-time.
The environment generator adds `ODOO_BRIDGE_API_KEY`; tests cover the bridge key
and the MCP metrics gate; agentic-service tests rose to 338.

# Team contributions

We are a two-person group: Juan Benjumea Moreno and Charlotte Schröer. The
assignment recommends three members; we are two, because this audit is an
assignment on its own rather than a continuation of the group that built the
system. The distinction matters for the tables below: contribution to the
*codebase* and contribution to the *audit* are not the same thing.

## Work items

| Work item | Where it appears | Member |
|:--------------------------------|:------------------------------|:--------------------|
| First draft: architecture, threat table, mitigation claims | draft, sections 1–4 | Juan and Charlotte jointly (document properties list both as authors; Charlotte made the final edit) |
| Data flow diagrams, element and flow catalogue | §2, `threat-model/` | Juan |
| STRIDE analysis and the 92-threat register | §3, `security-review/risk-matrix.md` | Juan |
| Likelihood × impact scoring and treatment decisions | §4 | Juan |
| Claim-by-claim verification of the draft against the code | Appendix B | Juan |
| Secure-coding fixes, tests and proofs in `agentic-service` | §5, `agentic-service/tests/` | Juan |
| SAST, SCA and secret scanning runs | §6.1, §7, §8 | Juan |
| DAST: ZAP plans, targeted checks, run and results | §6.2, `dast/` | Juan |
| Runtime verification, authorisation, AI, mail, Odoo, broker and edge testing | §6.3–§6.25, `proofs/` | Juan |
| Logging and monitoring analysis | §9 | Juan |
| Report assembly, layout and consistency checks | this document, `bin/` | Juan |

The Member column records what the artefacts evidence: the draft's first four
sections exist as a joint document (its properties name both of us), and the
review work below is traceable to the commits and files listed in this
repository.

## Evidence of contribution to the codebase (earlier courses)

Counted from the git history of the submodules on 2026-12-12; a commit count is
not a measure of effort, but it does show who touched which part of the system.

| Member | Commits | Main areas |
|:----------------------|:------------------|:--------------------------------------------|
| Juan Benjumea Moreno | 297 (meta-repo), 457 + 17 (ticket-masala), 71 (agentic-service), 297 (portal), 90 (masala-web) | service integration, agentic service, portal, infrastructure |
| Charlotte Schröer | 53 (ticket-masala), 2 (masala-web) | `Views`, `Controllers`, `ViewModels` — the request path this review examines |

Maarten Gortz, the third author of the codebase, also has 40 commits in
ticket-masala (`Models`, `Migrations`, `wwwroot`). He is not a member of this
audit group, so he is named here as the code's author, not as a contributor to
this report.

# References

- OWASP Risk Rating Methodology — https://owasp.org/www-community/OWASP_Risk_Rating_Methodology
- NIST SP 800-30 Rev. 1, *Guide for Conducting Risk Assessments*
- Microsoft, *STRIDE threat model* / Threat Modeling Tool documentation
- OWASP Top 10 for LLM Applications (2025); OWASP Top 10 for Agentic Applications
- OWASP ZAP Automation Framework documentation — https://www.zaproxy.org/docs/automate/automation-framework/
- ASP.NET Core security documentation (Identity, anti-forgery, rate limiting)
- GitHub Advisory GHSA-464h-4j8h-q5mf (HtmlSanitizer)

# Appendix A — Reproducing the evidence

```bash
make secrets          # 18 required variables -> gitignored .env
just sec              # findings scorecard
dotnet build ticket-masala && dotnet test ticket-masala   # 596 tests (523 web + 73 domain), needs the .NET 10 SDK
make test             # the integration gate; builds the stack it tests
just sec-e2e           # 14 HTTP checks against a running ticket-masala
just sec-rewrite-plan  # rehearses the VULN-01 history rewrite in a temp clone
just ai-sec           # AI / agent scorecard
just sec-proofs       # regression proofs
just dast             # OWASP ZAP + targeted checks (~11 min)
just dast-quick       # targeted checks only (~10 s)
just dast-active-staff   # authenticated staff scan via the cookie proxy (~10 min, WRITES)
just sca-images       # 7 images: fixable CVEs (0) + CycloneDX SBOM each
just sca-python       # pip-audit from uv.lock (0 advisories)
just sca-iac          # Dockerfile misconfiguration (0 unaccepted)
just setup-check       # proves a clean and a partial .env both succeed
just sec-alerts        # 7 Prometheus rules: parse, fire, and stay quiet
docker compose -f demo/docker-compose.yml --env-file .env up -d --build \
  rabbitmq mailhog ticket-masala gatekeeper-api portal   # runtime run, §6.3
just report           # rebuilds the risk matrix, checks consistency, builds this PDF
cd agentic-service && OTEL_SDK_DISABLED=true uv run --extra dev pytest   # 333 tests
```

Actual output on 2026-12-14, at the state this report describes:

```text
$ just sec
open=1 closed=79 skipped=0
open ids: VULN-01
ok: 80 findings, scorecard = register = detail sections
ok: 88 threats, **82 fixed**, **4 partial**, **1 open**, **1 not applicable**
ok: STRIDE coverage S 18, T 26, R 10, I 22, D 20, E 21
ok: register = risk matrix = report
ok: every image reference is pinned to a digest
ok: 25 template parameters are HTML-encoded before interpolation
ok: /send requires a configured bearer token before it sends, in both stacks
ok: a per-ticket gate serialises the deduplication check and the invoice creation
ok: the invoice boundary refuses malformed money before Odoo sees it, and zero is distinct from negative
ok: retryability is read from the exception's flag, not matched against the message
ok: a functional fixture seeds the row its guard asserts on by name, and the guard fails when the shared in-memory store hides it
ok: Passed!  - Failed:     0, Passed:    67, Skipped:     0, Total:    67, Duration: 364 ms - OdooIntegration.Worker.Tests.dll (net10.0)
ok: 7 alert rules parse and each is covered by a promtool unit test
ok: nothing to scan in range scope — HEAD is already on origin/main; run 'bin/secret-scan.sh history' for the committed tree
ok: 4 historical hit(s), all the two dead demo literals VULN-01 removes (history rewrite still outstanding)
ok: canary planted in a throwaway repo is reported (1 finding(s))
```

The commit count in the range scan is the length of the branch at the moment of the
capture and grows with every commit; the property it measures is that whatever the
range contains is clean. The four historical hits are the two dead demo literals
`VULN-01` is already open about, and the self-test proves the scan can still fail.

The agent delegation end-to-end proof (`security-review/proofs/agent_delegation_e2e.sh`) last ran
`pass=21 fail=0` on 2026-12-13 against the rebuilt container; it needs the running
stack, so it is not part of the offline gate above.

| Artefact | Path |
|---|---|
| Findings register (VULN-01…80) | `security-review/findings-register.md` |
| AI / agent findings (AI-01…09) | `security-review/ai-agentic-findings.md` |
| Threat model, DFDs, 92-threat register | `security-review/threat-model/` |
| DAST plans, scripts, results | `security-review/dast/` |
| Claim check of our first draft | `security-review/report/draft-claim-check.md` |

# Appendix B — Verification of the first-draft mitigation claims

Our first draft stated its mitigations in the present tense ("We turn on
lockout", "Every query checks ownership", "The CSP blocks inline scripts"). We
checked each of the 14 claims against `ticket-masala` before publishing. Nine of
the fourteen changed, either because the control was only partly there or
because the code does something different. Full file-and-line evidence:
`security-review/report/draft-claim-check.md`.

The verdicts below and in §B.1 are **as of that check** (2026-12-12) and are kept
that way on purpose: they record what the claim check found, not what the code
looks like now. Several of these threats were fixed later in the review — the
current status of each is in §3 and in the register, and §10 lists what was
applied after the check.

| Threat | Claim in the draft | What the code does | Verdict |
|:-------|:---------------------------|:--------------------------------------------|:----------|
| T-30 | Account lockout after failed logins | Lockout is configured (5 attempts) but `lockoutOnFailure: false` at both call sites, so it never fires; rate limiting is the only bound | **Partial** |
| T-31 | Session cookie Strict, 30-minute lifetime | `SameSite=Strict` (portal cookie `Lax`), 8 h sliding bounded by a 12 h absolute cap, `Secure` = `Always` in Production / `SameAsRequest` otherwise; HttpOnly and HSTS are present | **Partial** |
| T-32 | Password-reset abuse prevented | Identity single-use expiring tokens; reset page rate-limited | **Fixed** |
| T-33 | All queries parameterised | EF Core and LINQ; the one raw FTS5 query passes its term as a parameter | **Fixed** |
| T-34 | CSRF tokens on every form | 33 of 41 POST actions carry a token; no global filter; `SameSite=Lax` mitigates the rest | **Partial** |
| T-35 | Over-posting prevented | Actions bind view models, never entities (checked by pattern, not by reading every action) | **Fixed** |
| T-36 | Changes are auditable | `AuditService` records user, action, property, old and new value, timestamp | **Fixed** |
| T-37 | Every ticket access checks ownership | `CanView` on ticket detail and AI summary; missing on attachment download and the AI roadmap | **Partial** |
| T-38 | CSP blocks XSS; output is safe | 40 `innerHTML` assignments; AI output goes through `marked` with no sanitiser; CSP allows `'unsafe-inline'` and `'unsafe-eval'` | Open |
| T-39 | No stack traces in production | Developer exception page only in Development | **Fixed** |
| T-40 | Uploads are validated and scanned | The `SafeFileUpload` validator is applied nowhere; the anonymous portal writes into a served folder; nothing is scanned | Open |
| T-41 | Rate limiting protects the API | Limits on the three Identity pages and two API routes only | **Partial** |
| T-42 | Authorisation is required everywhere | `SeedController` had no `[Authorize]` and the destructive actions were anonymous GETs; the fallback policy was also skipped in Development | **Partial** |
| T-43 | Least-privilege database account | Production runs SQLite, which has no database users; the control does not apply as written | **N/A** |

### B.1 File-and-line evidence

Each row was re-read in the code on 2026-12-12, not copied from an earlier run.
Paths are relative to `ticket-masala/src/TicketMasala.Web/`.

| Threat | Evidence | What it shows |
|:-------|:---------------------------|:--------------------------------------------|
| T-30 | `Areas/Identity/Pages/Account/Login.cshtml.cs:135,169` | both sign-in calls pass `lockoutOnFailure: false`; the 5-attempt policy at `Extensions/WebApplicationBuilderExtensions.cs:65-67` can never trigger |
| T-31 | `Extensions/WebApplicationBuilderExtensions.cs`, `Security/AbsoluteSessionPolicy.cs` | `HttpOnly = true`, `SameSite = Strict`, `ExpireTimeSpan = 8 h` sliding **plus** an absolute cap (`Session:AbsoluteLifetimeMinutes`, default 720) stamped at sign-in and enforced in `OnValidatePrincipal`; `SecurePolicy` = `Always` in Production, `SameAsRequest` otherwise |
| T-32 | `Extensions/WebApplicationBuilderExtensions.cs:69`; `ForgotPassword.cshtml.cs:22` | `AddDefaultTokenProviders()` (single-use, expiring); reset page carries the `login` rate-limit policy |
| T-33 | `Repositories/EfCoreKnowledgeSnippetRepository.cs:48-50` | the single raw query is `FromSqlRaw(sql, searchTerm)`, which EF Core sends as a parameter |
| T-34 | `Program.cs`, `Extensions/*.cs`; 33 of 41 `[HttpPost]` actions | no global `AutoValidateAntiforgeryTokenAttribute`; without a token: `TicketController.GenerateAiSummary`, `ProjectsController.GenerateAiRoadmap`, `PortalsApiController.Submit` |
| T-35 | `Controllers/**/*.cs` | no `[HttpPost]` action binds `Ticket`, `Project` or `ApplicationUser`; all take view models (checked by pattern search) |
| T-36 | `Domain/Common/AuditLogEntry`; `AuditService` | records user, action, property, old and new value, timestamp; called from 10 places |
| T-37 | `Controllers/TicketAttachmentsController.cs:12,74-83`; `Controllers/ProjectsController.cs:352-375` | class-level `[Authorize]` only: `Download(Guid id)` loads any document by id; `GenerateAiRoadmap(projectId)` loads any project for the Customer role; neither calls `CanView` |
| T-38 | `Views/Projects/Details.cshtml:140-142`; `Middleware/SecurityHeadersMiddleware.cs:26` | a comment claims "Sanitize content before rendering", then `marked.parse(data.roadmap)` goes straight into `innerHTML`; CSP allows `'unsafe-inline'` and `'unsafe-eval'` |
| T-39 | `Extensions/WebApplicationExtensions.cs:38-55` | developer exception page only `if (env.IsDevelopment())`, otherwise `/Home/Error` |
| T-40 | `Controllers/PortalsApiController.cs:134-143`; `Utilities/SecurityValidationAttributes.cs` | anonymous upload saved as `{Guid}_{client filename}` under `wwwroot/uploads/portal`; the `SafeFileUpload` validator is defined and applied nowhere |
| T-41 | `Extensions/WebApplicationBuilderExtensions.cs:254-285` | three policies (`api`, `login`, `ExternalSubmission`) applied to five endpoints |
| T-42 | `Controllers/SeedController.cs:11,54-59`; `Extensions/WebApplicationBuilderExtensions.cs:84-90` | class has no `[Authorize]`; `DeleteAllUsers` is a `GET` guarded only by `if (!_env.IsDevelopment()) return NotFound()`; the fallback policy is also skipped in Development |
| T-43 | `appsettings.Production.json:2-4` | `"DatabaseProvider": "Sqlite"`, `Data Source=/app/data/masala.db` — no database users exist |

Two further corrections came out of the same pass: the architecture section said
SQL Server while `appsettings.Production.json` configures SQLite, and "MCV"
should read "MVC".
