# Runtime Verification — First End-to-End Run

Captured 2026-12-13 on macOS aarch64 (Apple Silicon), Docker 29.5.2 via a local
`colima` VM (4 CPU, 7.7 GiB). Everything below was executed; none of it is
inferred from reading code. Where a check failed, the failure is recorded too —
that is the point of the file.

Before this run, every claim in `findings-register.md` was static. Three defects
had survived all of it.

## 1. The stack did not start at all (VULN-19)

```
$ docker compose -f demo/docker-compose.yml --env-file .env up -d --build ticket-masala
 Container garamatic_demo_ticket_masala Started
 Container garamatic_demo_ticket_masala Waiting
 dependency failed to start: container garamatic_demo_ticket_masala is unhealthy

$ docker logs garamatic_demo_ticket_masala
Unhandled exception. System.IO.FileLoadException: Could not load file or assembly
'/app/TicketMasala.Web.dll'. The assembly architecture is not compatible with the
current process architecture.
```

The shipped DLL was x86-64 inside an arm64 image:

```
TicketMasala.Web.dll: machine=0x8664 (x86-64)
running image arch=arm64 os=linux
```

Cause: `dotnet publish … -r linux-x64` hardcoded in four Dockerfiles. The code was
correct; the build was not, which is why semgrep, gitleaks and the review all
missed it.

After switching to a portable publish:

```
$ docker ps
garamatic_demo_ticket_masala        Up 2 minutes (healthy)
garamatic_demo_gatekeeper           Up 2 minutes (healthy)
garamatic_demo_portal               Up 2 minutes (healthy)
garamatic_demo_rabbitmq             Up 17 minutes (healthy)
garamatic_demo_mailhog              Up 17 minutes
```

An `ARG TARGETARCH` substitution was tried first and **failed**: this builder does
not define `TARGETARCH`, so the amd64 default rebuilt the same x64 binary
(`machine=0x8664` again). The portable publish is what worked.

## 2. The VULN-07 fix broke the broker (regression, instrument at fault)

```
fail: RabbitMqConnector.RabbitMqPublisher[0]
      Failed to initialize RabbitMQ publisher (host: rabbitmq:5672)
      ---> RabbitMQ.Client.Exceptions.AuthenticationFailureException:
           ACCESS_REFUSED - Login was refused using authentication mechanism PLAIN.
fail: TicketMasala.Web.Services.OutboxPublisher[0]
      Failed to publish outbox message 687a05d9… (attempt 1/3). Will retry later.
```

Removing `guest:guest` was right; leaving `ticket-masala` and `gatekeeper-api`
without `RabbitMQ__UserName`/`Password` was not. `RabbitMqPublisher.cs:86-87`
silently falls back to `guest`, so both kept starting while the messaging layer
was dead — and the scorecard, which only grepped for literal passwords, said
CLOSED.

Fixed by supplying the credentials from the environment. After:

```
auth failures (ticket-masala): 0
auth failures (gatekeeper):    0
```

The scorecard now enforces the structural property instead of the string: every
service declaring `RabbitMQ__HostName` must also declare `RabbitMQ__UserName` and
`RabbitMQ__Password` (`proofs/amqp-credential-check.py`).

## 3. The login mail could never be delivered (VULN-20)

```
$ curl -X POST http://127.0.0.1:8093/api/portal/session/request -d '{"email":"…"}'
{"success":true,"message":"If that address has requests, a link is on its way."}   HTTP 202
$ curl 'http://127.0.0.1:8025/api/v2/messages'    # Mailhog
total messages: 0
```

```
Failed to send email to e2e.citizen@example.be
System.NotSupportedException: The SMTP server does not support the STARTTLS extension.
   at MailKit.Net.Smtp.SmtpClient.PostConnectAsync(…)
   at TicketMasala.Web.Engine.Core.EmailService.SendEmailAsync(…)
```

`EmailService.cs:76` hardcoded `SecureSocketOptions.StartTls`; Mailhog speaks
plain SMTP. The exception is swallowed by design, so the API answered `202` and
looked healthy while nothing was sent. The VULN-04 fix was therefore
non-functional in the demo environment despite its unit tests passing.

After defaulting to `SecureSocketOptions.Auto` (overridable via
`Email:SmtpSecurity`):

```
mails: 3
subject: ['Votre lien de connexion =?utf-8?b?4oCU?= Guichet Citoyen']
LINK OK
```

## 4. The VULN-04 fix, proven end to end

Through the portal (nginx → ticket-masala), all seven checks:

| Check | Result |
|---|---|
| Submit a request (multipart) | `HTTP 200`, ticket GUID returned |
| Request a login link | `HTTP 202`, uniform message |
| Mail arrives in Mailhog | **yes** (quoted-printable body; link extracted after decoding) |
| Follow the link | `302 → /requests`, sets `portal_session` |
| Cookie attributes | `HttpOnly`, `Path=/`, 2 h expiry |
| Tickets **with** session | `HTTP 200`, exactly that citizen's ticket |
| Session identity | `{"email":"e2e2.citizen@example.be"}` |
| Tickets **without** session | `HTTP 401` |
| Old hole: `?email=<someone else>` | `HTTP 401` — the parameter is ignored |
| Another citizen's session | `HTTP 200 []` — not the other citizen's ticket |

The last two rows are the ones that matter: the horizontal access-control gap is
closed at runtime, not just in the controller text.

Two harness mistakes worth recording, because both produced misleading output
before being fixed:

- `curl -b jar.txt` against `127.0.0.1` did not send a cookie scoped to
  `localhost`, which looked like a 401 on a working endpoint.
- The mailed body is quoted-printable: `?t=` arrives as `?t=3D`, so the first
  "verify" attempt was correctly rejected as an invalid token.

## 5. Segmentation holds at runtime (VULN-14)

Declared membership, from the resolved compose config:

```
agentic-service   ['garamatic_app']
gatekeeper-api    ['garamatic_app', 'garamatic_edge']
odoo              ['garamatic_data']
odoo-db           ['garamatic_data']
portal            ['garamatic_app', 'garamatic_edge']
rabbitmq          ['garamatic_app']
ticket-masala     ['garamatic_app']
```

Behavioural test, with a control (a listener that the control cannot reach proves
nothing):

```
data-tier nginx at 172.18.0.2:80
CONTROL: peer on data network   -> REACHED (control ok)
TEST:    peer on edge network   -> BLOCKED — edge cannot reach data tier
```

The first attempt at this used a `nc` listener whose control also failed, so it
demonstrated nothing; it was rewritten with a real HTTP server.

## 6. The portal image (VULN-03 / VULN-05 / VULN-15)

```
$ docker history --no-trunc --format '{{.CreatedBy}}' portal | grep -F demo-api-key
(no output)                                    # no credential literal in any layer
$ docker run --rm --entrypoint sh portal -c 'grep -c Portal-Secret /usr/share/nginx/html/assets/*.js'
0                                              # not in the shipped bundle
$ docker exec portal-proof grep -n 'Api-Key|Portal-Secret' /etc/nginx/conf.d/default.conf
50:  proxy_set_header X-Api-Key "proof-key-abc123";
33:  proxy_set_header X-Portal-Secret "proof-portal-secret";
27:  proxy_set_header Host $host;               # nginx variables survive envsubst
$ curl -sI http://127.0.0.1:18093/
Content-Security-Policy: default-src 'self'; …
Permissions-Policy: camera=(), microphone=(), geolocation=()
Strict-Transport-Security: max-age=31536000; includeSubDomains
```

Missing secret handling was cryptic before this run — nginx died with
`unknown "gatekeeper_api_key" variable` and crash-looped. A check in
`/docker-entrypoint.d/05-validate-env.sh` now turns it into:

```
portal: missing required environment variable(s): GATEKEEPER_API_KEY PORTAL_SECRET
portal: (the demo stack generates them with 'make secrets')
(state: exited, code 1)
```

## 7. Required-variable guards (VULN-06 / VULN-07)

```
$ docker compose -f demo/docker-compose.yml config -q     # no .env
error: required variable MASALA_SEEDED_CUSTOMER_PASSWORD is missing a value: … (run 'make secrets')
error: required variable LLAMA_API_KEY is missing a value: … (run 'make secrets')
error: required variable AGENTIC_API_KEY is missing a value: …

$ make secrets
🔑 Generated RABBITMQ/POSTGRES/ODOO/GRAFANA passwords and API keys in .env
$ git check-ignore -v .env
.gitignore:6:.env
$ docker compose -f demo/docker-compose.yml --env-file .env config -q
(exit 0)
```

Thirteen required variables in total. The documented setup path is one command
and produces a valid, gitignored environment.

## 8. Second wave — the four services that had never started

Starting `mailing-service`, `masala-web`, `odoo`, `odoo-db` and `odoo-integration`
found one more build defect, and confirmed three things that had only been
unit-tested.

**Another build-input mismatch (folded into VULN-19).** `masala-web` failed to
build. Fixing VULN-09 had raised it to `vite 8`, whose rolldown bundler imports
`styleText` from `node:util`; the builder image was still `node:18-alpine`:

```
file:///app/node_modules/rolldown/dist/shared/validator-o1ADNlww.mjs:1
import { styleText as styleText1 } from "node:util";
SyntaxError: The requested module 'node:util' does not provide an export named 'styleText'
Node.js v18.20.8
```

`npm run build` passed locally on Node 24 and failed in the image. Builder moved
to `node:22-alpine`, runtime image pinned to `nginx:1.27-alpine`.

**What now runs, and what was checked:**

| Service | Verified |
|---|---|
| `mailing-service` | builds, `/health` 200. Note its `/send` path goes to SendGrid, not SMTP, so Mailhog never sees it — by design, not a defect |
| `masala-web` | builds after the Node bump, `/` returns 200 |
| `odoo` + `odoo-db` | healthy; admin port published on loopback only (`127.0.0.1:8069`), per VULN-07 |
| `odoo-integration` | authenticates to Odoo (`Using cached Odoo UID: 2`), all three health checks pass, Odoo metadata loads |
| `agentic-service` | healthy; **the VULN-02/VULN-06 fix holds in a container**, not just in-process |

The agentic-service result is the one that mattered most, because until now that
fix had only been proven by pytest inside a single process:

```
without a key:  GET /tickets 401 · GET /agent/threads 401 · GET /customers/x/context 401
                POST /agent/chat 401 · DELETE /agent/threads/x 401
with the key:   GET /tickets 200 · GET /agent/threads 200
by design:      GET /health 200 · GET /metrics 200      (see DAST-01)
```

## 9. Third wave — DAST re-run against the live container

ZAP could not be re-run (no Java runtime on this host), but the targeted checks
could, and they had never been pointed at a container. Against `127.0.0.1:3001`:
**8 pass, 5 fail, 2 info** — the same five as the original run, now reproduced on
the deployed artefact rather than a throwaway process.

Four of the five were fixed and re-verified: **10 pass, 0 fail, 4 info**
(`security-review/dast/results/http-checks-live.txt`).

| Check | Fix |
|---|---|
| D-08 no security headers | a middleware adds `nosniff`, `X-Frame-Options: DENY`, CSP `default-src 'none'`, `Referrer-Policy`, `Cache-Control: no-store` |
| D-09 `Server: uvicorn` | `uvicorn.run(..., server_header=False)` |
| D-14 `X-Request-ID` reflected verbatim | `_safe_request_id()` accepts `^[A-Za-z0-9._:-]{1,64}$`, else generates one |
| D-06 docs/schema public | `/docs`, `/redoc`, `/openapi.json` now require the key |
| D-05 `/metrics` public | private (RFC1918 + loopback) peers only |

Three things worth recording, because each was a real mistake:

- **The middleware order was wrong.** Registered before the auth middleware, the
  hardening never ran for a `401`, so exactly the rejected responses lacked the
  headers. The test `test_security_headers_also_on_error_responses` caught it.
- **`ipaddress.is_private` is not RFC1918.** It is true for `203.0.113.0/24`
  (TEST-NET), so the first metrics gate let a documentation address through. The
  test asserting that address was public caught it; the gate now matches the three
  RFC1918 blocks explicitly.
- **Disabling docs broke the scan.** `docs_url=None` satisfied D-06 but the
  harness imports the schema, so it crashed with `KeyError: 'paths'`. A scan that
  cannot see the API is not a scan, so the routes stayed and moved behind the key.

**Still open, deliberately:** DAST-01 (any *private* peer can still read
`/metrics`; a network policy would close it) and DAST-06 (an unreachable upstream
returns 500 rather than 502/503). ticket-masala response headers were not
measured. No ZAP rerun, so active-scan coverage is unchanged from 2026-12-12.

## 10. Fourth wave — gateway statuses, server banners, and a real model call

Three things that only running could settle.

**DAST-06, and a worse bug my first fix introduced.** The finding was "an
unreachable upstream is reported as 500". The fix mapped every non-404 upstream
error to 502. Measured against the live container:

    GET /tickets/T-DOES-NOT-EXIST    upstream 400  ->  agentic 502   (wrong)

ticket-masala rejects a malformed id with 400, so answering 502 turned "your
ticket id is invalid" into "the gateway is broken" — the client is told to retry
something that will never work. `UpstreamError` now carries `upstream_status` and
`network`, and the API layer classifies rather than collapses:

| Upstream | Response |
|---|---|
| 400 / 404 / 409 / 422 | mirrored as-is (a client-side mistake stays a client error) |
| 401 / 403 | 502 — *our* credential is stale; the caller cannot fix it |
| 429 | 503 |
| 5xx | 502 |
| connection refused / timeout | 503 |
| unexpected internal exception | 500, unchanged |

Verified live on the container: malformed id → **400**, unknown GUID → **404**,
known id → **200**, ticket-masala stopped → **503**. The 5xx and 401 paths are
pinned by unit tests instead, since inducing them live means breaking the
upstream on purpose.
`security-review/dast/results/response-headers-live.txt` has the transcript.

**The server banners were wider than filed.** DAST-04 was filed against uvicorn
only. Measuring headers on the other two tiers found `Server: Kestrel` on
ticket-masala and `Server: nginx/1.27.5` on the portal. Now: no Server header on
either .NET face (`AddServerHeader = false`), `Server: nginx` on the portal
(`server_tokens off`), none on the agent. ticket-masala's six security headers
were measured for the first time — all present — and its CSP still allows
`'unsafe-inline'`/`'unsafe-eval'`, which is T-38 in the register, recorded rather
than smoothed over.

**The model was running after all.** Earlier waves stated that `llama` was never
started. It is a compose dependency of `agentic-service`, so bringing that service
up pulled and started it; D-12's probe now returns generated text
("Hello! I'm Garamatic AI, your customer service assistant") rather than an error.
So the LLM path *is* exercised at runtime — through the agent's greeting and
tool-selection behaviour — though not with a full ticket-resolution conversation.

Re-run result: **11 pass, 0 fail, 4 info** (`http-checks-live.txt`). The extra
check is D-16, which asserts the gateway status rule above and fails if a
malformed id ever returns 500 or 502 again.

## 11. What this run did **not** cover

Stated plainly, because the report must not imply more coverage than exists:

- **No ticket-resolution conversation was driven through the model.** It is
  running (§10) and its greeting path is exercised, but no multi-turn agent
  workflow was played end to end. Prompt injection, tool selection and answer
  quality therefore remain unit-tested only. The earlier claim that `llama` was
  never started is superseded.
- **No UI was driven.** Both front ends were fetched over HTTP (`masala-web` 200,
  `portal` 200); the React flows are verified by unit tests and by reading, not by
  a browser here.
- **Odoo was started but not exercised beyond authentication and its health
  checks.** No invoice or customer record was pushed through the ERP.
- **ZAP itself was not re-run** against the live stack — there is no Java
  runtime on this host, so active-scan coverage is unchanged from 2026-12-12.
  The *targeted* checks were re-run and are current (§9, §10).
- **arm64 only.** The portable-publish fix and the Node bump are architecture
  neutral by construction, but x86-64 was not re-tested.
- **`make up` itself was not run** — the stack was assembled from explicit
  service lists, so the documented one-command path is verified in pieces rather
  than in one shot.

## 12. Reproduce


```bash
colima start --cpu 4 --memory 8 --disk 60    # any Docker daemon works
make secrets                                  # 13 required variables -> .env
docker compose -f demo/docker-compose.yml --env-file .env up -d --build \
  rabbitmq mailhog ticket-masala gatekeeper-api portal

curl -X POST localhost:8093/api/portal/submit \
  -F CustomerName=E2E -F CustomerEmail=e2e@example.be \
  -F Description="Test" -F CustomerPhone=000
curl -X POST localhost:8093/api/portal/session/request \
  -H 'Content-Type: application/json' -d '{"email":"e2e@example.be"}'
# decode the quoted-printable body from http://localhost:8025/api/v2/messages,
# follow the verify link, then:
curl -H "Cookie: portal_session=…" localhost:8093/api/portal/tickets
```

## 10. Active (attack) scan — 2026-12-13

Every DAST result before this was a baseline (spider + passive rules). The active
rule set was run through the ZAP container's Automation Framework against the two
HTTP targets, once each, with the demo stack up.

| Target | URLs reached | High | Medium | Low | Info |
|---|---|---|---|---|---|
| `portal:8080` | 6 | 0 | 2 | 0 | 3 |
| `ticket-masala:8080` | 10 | 0 | 5 | 1 | 7 |

The Mediums are the already-triaged CSP and SRI alerts. **No injection was found** —
SQL injection (including the parameterised FTS5 query), reflected and DOM XSS,
command injection, SSTI, path traversal, XXE, open redirect. Report files:
`security-review/dast/results/zap-active-portal/` and
`.../zap-active-ticketmasala/`; narrative and the two tested false positives in
`security-review/dast/active-scan.md`.

**The authenticated surface was not attacked.** Two attempts, both preserved as
failures: injecting a real session cookie via a `replacer` job does nothing because
the spider never sends a `Cookie` header to replace, and a form-authentication
context with a `{%token%}` antiforgery placeholder still reached only the login
wall. `zap-active-auth.json` contains 10 URLs, none authenticated. Staff routes
therefore have code review and unit-test coverage only.

Three driver-level failures preceded the working configuration
(`zap-full-scan.py` never writing its report, absolute report paths doubling to
`/zap/wrk/zap/wrk/…`, and the relative-path workaround proving the mount was fine).
They are documented because the next person will hit them.

Environment: concurrent scans (≈2 GB JVM each) OOM-killed `llama` (`Exited (137)`);
it was restarted and is healthy.

## 12. Scrape token and the setup path — 2026-12-13

Two findings were "closed" in the code and the scorecard while still false on the
wire. Both are recorded here because the failure mode — a green check measuring
the wrong thing — is the more useful lesson.

### VULN-29 — `/metrics` was still open

The images running on the host predated the token gate (`api.py` modified
16:06, image built 13:21), so the port published on the host answered `200` with
no credential while the scorecard said CLOSED. Rebuilding the five guarded
services and recreating them:

```
port   no-token  token  wrong-token
3001   401       200    401
8085   401       200    401
8086   401       200    401
8087   401       200    401
8089   401       200    401
```

Prometheus scrapes through the same gate using the mounted credentials file, so
the guard did not break monitoring:

```
agentic-service        up
gatekeeper-api         up
mailing-service        up
odoo-integration       up
ticket-masala          up
rabbitmq               up      (unguarded)
prometheus             up
cadvisor               down    (container not started in this wave)
```

The scorecard row was rewritten as a result: it previously grepped compose for
the variable name, which is true whether or not any service enforces it. It now
requires the variable to be wired into all five services *and* each of the four
source trees to reference it, and this section carries the runtime evidence.

### VULN-30 — `make secrets` could not run at all

Discovered while trying to produce `METRICS_TOKEN` for that rebuild:

```
$ make secrets
/bin/sh: -c: line 1: syntax error: unexpected end of file
make: *** [secrets] Error 2
```

Three `#` comments inside a `{ …; } >> .env` group; make joins the continued
lines and the comment eats the closing braces. After fixing that, a second
defect appeared: with `.env` and `.secrets/metrics_token` both present, the
target printed "already holds generated credentials" and repaired nothing —
leaving `METRICS_TOKEN` absent, which is exactly why `docker compose` had been
refusing the new variable.

The logic now lives in `scripts/ensure-secrets.sh` and reconciles per variable.
`bin/setup-check.py` exercises both the clean and the partial path:

```
ok: `make secrets` produced all 15 required variables
ok: seeded passwords satisfy the Identity policy
ok: .secrets/metrics_token agrees with .env
ok: a partially initialised .env is completed without overwriting values
```

Mutation-tested, because a check that has never failed is not evidence:

| Mutation | Result |
|---|---|
| all-or-nothing guard restored | FAIL — lists the 13 missing variables |
| recipe points at a missing script | FAIL — `make secrets` did not complete |
| one service loses `METRICS_TOKEN` in compose | VULN-29 OPEN (`wired=4`) |

An earlier attempt at this check (`make -n secrets | sh -n`) was discarded: it
reported success against the broken recipe, so it would have been a gate that
never fires.

---

## 13. Authorization probe and the Development environment (2026-12-13, wave 5)

The scans in `../dast/` could not authenticate to the staff pages, so they exercised
the login wall rather than what sits behind it. Asking each route directly, with no
credential, answered the question they could not — and found the worst defect of the
review.

* **VULN-31** — `GET /api/v1/work-containers` returned `200` with seven project
  records anonymously; `POST`/`PUT`/`DELETE` were equally open, and the read leaks the
  identifiers the create requires. Cause: no `[Authorize]` on the controller **and** a
  fallback authorization policy installed only outside Development, which is the
  environment the demo runs in.
* **VULN-32** — the same failing request returned a developer exception page: type
  names, method names and call order to an unauthenticated caller, on a stack the
  tunnel publishes.
* **VULN-33** — the functional suite covering that controller mocks
  `IAuthenticationService` in a way that makes authorization inert, so it could not
  have caught VULN-31. Proven by `/Employee` — protected by a role attribute for
  months — answering `200` to a Customer principal through that harness.

Full transcript, with before/after status codes and the mutation tests:
`RUNTIME-2026-12-13-anonymous-crud.md`.

Fixed and verified live: anonymous `401` on all four verbs, staff `200`, login `302`,
`/Employee` `302`, `/Culture/SetCulture` `302`, `/api/portal/tickets` `401`. In
Staging the failing request returns `{"error":"VALIDATION_ERROR","details":null}` with
no internals.

The stack is currently left running in `Staging` (`ASPNETCORE_ENVIRONMENT` is now
overridable). `make up` without the override still yields Development, which is what
`scripts/tunnel-preflight.sh` refuses to publish.

---

## 14. Authenticated staff scan, and what it did to the data (2026-12-13, wave 6)

ZAP's own authentication had failed twice against ticket-masala. The session was instead
injected on the network: `dast/auth-proxy.py` sits on `garamatic_app`, adds the
`Identity.Application` cookie to every upstream request, publishes no port, and is
removed when the scan ends (`just dast-active-staff`).

Authentication of the proxy verified before scanning — a proxy that injects nothing
produces the same clean report as a secure app:

```
direct, no cookie                401
proxy /api/v1/work-containers    200  3966 bytes
proxy /Ticket                    200  99370 bytes
```

The scan reached **1,375 URLs** (unauthenticated passes reached 5–10). Result: no SQL
injection, no XSS, no command injection, no SSTI, no XXE, no open redirect on the staff
surface. Two High alerts were raised and both were **rejected after measurement**:

| Alert | Test | Verdict |
|---|---|---|
| `40014` persistent XSS at `/TicketBatch/ExportTickets` | Response is `text/csv`, `Content-Disposition: attachment`, `X-Content-Type-Options: nosniff`; payload absent from the body | False positive |
| `6` path traversal, 16× on `/KnowledgeBase/Edit/{id}` | Traversal payloads return `404` — `{id}` binds to a `Guid`; no file content | False positive |

**The scan mutated the database, and that matters twice.** Running it created 812 work
items and deleted all 7 projects, because an active scan sends `POST`/`PUT`/`DELETE` and
this app has no read-only mode. Restored by recreating the container — the SQLite file
lives in the container layer, so startup seeding rebuilds it — and verified back at 22
work items and 7 projects.

That is a warning for the recipe (it now says so, and prints the re-seed command). It is
also the impact statement for VULN-31: the scan needed a session to destroy the dataset,
and before that fix none of the four verbs required one.

### Reproduction, and one observation it produced

`just dast-active-staff` was then run on its own to prove the recipe matches the claim:
1,357 URLs, identical alert set (2 High false positives, 5 Medium, 1 Low, 6 Info),
cleanup trap verified, data re-seeded. Running it also found a real defect in the script
— the files were `600`, so the first invocation died with `PermissionError`; they are
`755` now.

While re-seeding was being verified, one authorisation asymmetry showed up that is worth
recording rather than rediscovering. The shared agent key authenticates to the work-items
API and can read everything:

```
/api/v1/work-items   no credential            401
/api/v1/work-items   Authorization: Bearer …  200  (22 work items)
/api/v1/work-containers  same key             401
```

The key's handler grants a single `System` role with no tenant scoping, so one credential
reads every work item the instance holds; the project API refuses it because it requires
an Admin/Employee identity. That asymmetry is not a new finding — it is the mechanism
already recorded as T-03 (one shared key, no caller identity) — but it is now measured
rather than inferred, and a machine key that can enumerate every ticket is the reason
T-03 stays open at *Partial*.


## 15. `make up` in one shot — wave 7 (2026-12-13)

Every earlier wave assembled the stack from explicit service lists. This one ran
the documented command, and it failed in three places the assembled stack never
exposed.

### 15.1 Two of three agentic containers restart-looped (VULN-34)

```
docker ps -a | grep agentic
garamatic_demo_agentic            Up (healthy)
garamatic_demo_agentic_mcp        Restarting (1) ...
garamatic_demo_agentic_consumer   Restarting (1) ...
```

Cause: the images run as `USER app`, while `/app/data` was a root-owned tmpfs
mount on all three. Only the API container carried `uid`/`gid` options. Fixed by
giving every agentic mount `uid=10001,gid=10001,mode=0700`. After: 3 of 3
healthy.

### 15.2 The seed aborted on an unauthenticated broker probe (VULN-35, VULN-36)

The seeder authenticated its RabbitMQ management-API readiness probe with the
account VULN-07 deleted, retried `401` sixty times, and aborted; and its
`mkdir -p /app/data` hit EACCES because the directory belongs to the
`odoo-integration` container. Result: `Failed: 1`, exit 1, empty demo — while the
scorecard said CLOSED, because it grepped for literal passwords.

After both fixes:

```
Total failed: 0
Failed: 0
seeder exited 0
```

and 22 work items / 7 projects present through the authenticated API.

### 15.3 Monitoring went quiet as a side effect of a security fix (VULN-37)

The unconditional fallback policy (VULN-31) challenged `/metrics` before the
token guard could run, so a valid scrape got `302`. Measured on **ticket-masala,
port 8085** — the port matters, see 15.5:

```
/metrics  no token      302  → /Identity/Account/Login?ReturnUrl=%2Fmetrics
/metrics  valid token   302  → same
```

After `app.MapMetrics().AllowAnonymous()` and a rebuild:

```
agentic:3001       none=401  token=200
gatekeeper:8085    none=401  token=200
ticket-masala:8086 none=401  token=200
mailing:8087       none=401  token=200
odoo-bridge:8089   none=401  token=200

prometheus targets: agentic-service up, cadvisor up, gatekeeper-api up,
mailing-service up, odoo-integration up, prometheus up, rabbitmq up,
ticket-masala up
```

### 15.4 The banner could print a credential (VULN-38)

The Makefile `include`s and `export`s `.env`, so a recipe expanding a credential
prints the secret. Measured on a throwaway copy with a canary in every credential
variable:

```
@echo "admin / $(ODOO_ADMIN_PASSWORD)"   -> admin / CANARY-7f3a
@echo "admin / $$ODOO_ADMIN_PASSWORD"    -> admin / CANARY-7f3a
@echo "admin / password in .env as …"    -> admin / password in .env as …
```

Banners now name the variable. The row executes all 135 echo recipe lines through
make with the canary and `-e`, and `-k` so one bad line cannot abort the run
before the leaking target is reached.

### 15.5 Instrument defects found by trying to prove the fixes

- **VULN-37's row was vacuous**: `grep -rl FallbackPolicy */src | grep
  'Program.cs$'` can never match, because the policy is set in the builder
  extensions. Empty list → CLOSED for any code, including code with no
  `.AllowAnonymous()`.
- **VULN-38's row measured the wrong syntax with the wrong instrument**:
  `$$VAR` is not the only spelling, and `make -n` performs no shell expansion.

Both rewritten and mutation-tested; verbatim run in
`proofs/mutation-vuln-34-38.log` (M1–M5 all flip their row to OPEN, tree restored
and re-measured afterwards).

**And one correction to my own conclusion.** I first wrote VULN-37 up as *latent*
("the 302 did not recur"), because the re-test pointed at port 8086 — which is
`gatekeeper-api`, a service that sets no fallback policy and therefore answers
`401`/`200` whether or not the opt-out exists. Measured on the right port
(8085), the `302` reproduces every time without `.AllowAnonymous()`. The finding
is real and the fix is real; the false conclusion came from reading a port number
as if it were an identity. `docker ps --format '{{.Names}}\t{{.Ports}}'` is one
command and settles it.

### 15.6 What this wave did not cover

No browser drove either UI; x86-64 untested; `llama` answered but no multi-turn
agent conversation was replayed; the tunnel was not started.

## 16. The UI in a real browser — wave 8 (2026-12-13)

Six earlier waves fetched HTML with `curl`; this one drove the portal in a real
browser (`terminal-browser`, Ladybird in a terminal pane). The citizen journey:
home → `/login` → typed address → link mailed → link opened → `/requests` →
submission form → `/success/…` → back to `/requests`.

### 16.1 The journey works

```
request link      POST /api/portal/submit-family … 202
mail in Mailhog   "Votre lien de connexion — Guichet Citoyen"
verify            GET /api/portal/session/verify?t=… 302 → /requests
submit            POST /api/portal/submit 200 → /success/3C3A9917
dashboard         1 demande, statut "Reçue"
```

### 16.2 VULN-39 — the selected service was thrown away

```
submitted:  Type = Voirie / Nid-de-poule / Rue de la Gare 12
dashboard:  "Demande 3C3A9917 — Demande générale"
```

`PortalSubmissionViewModel.WorkItemType` was bound and never read; the ticket had
no type code and `GetTickets` renders `?? "DEMANDE"`. Fixed in `Submit`
(trim → upper → cap 50). Re-tested through the same browser:

```
submitted:  Type = Propreté / Place du Centre 3
dashboard:  "Demande F6A944EA — Propreté"
```

`dotnet build` 0 errors, `dotnet test` 452 passed, image rebuilt, service
recreated.

### 16.3 VULN-40 — the copy promised single use

```
GET /api/portal/session/verify?t=…   first=302  second=302  third=302
login page text                      "…ne fonctionne qu'une seule fois"  ✗
```

Both strings now state only the 15-minute expiry; the browser confirms
`document.body.innerText.includes('une seule fois') === false`. Single use would
need a consumption store, so it stays a recorded gap instead of a claim.

### 16.4 A probe that changed what it measured

My first submission attempt reported “Submission error”. The cause was my own
instrumentation: a `fetch` wrapper that called `.slice()` on the request body,
which is a `FormData` at submission time. The application was fine; the hook
threw and the app's catch reported it. Rewritten to record only URL and status,
after which the submission worked first time. Recorded because it is the same
failure this review keeps finding elsewhere — an instrument whose behaviour is
part of the result.

### 16.5 What this wave still does not cover

No automated visual regression, no mobile viewport, no screen reader; the staff
UI was reached over HTTP only (its forms were exercised by the authenticated DAST
scan, not by a browser); rebuilding `ticket-masala` re-created its SQLite volume,
so the demo was re-seeded afterwards (`docker compose run --rm seeder`, exit 0).

## 17. The staff UI in a real browser, and the agent chat — wave 10 (2026-12-13)

Second browser pass, this time behind the staff login (`gustave@desgoffe.gov`).
All twelve navigation targets answer `200`, and the portal work from §16 was
verified in the same session.

### 17.1 A port label, trusted, produced a false conclusion

Chasing the chat page I measured `/metrics` on `127.0.0.1:8086` and called it
`ticket-masala`. It is `gatekeeper-api`:

```
garamatic_demo_ticket_masala   0.0.0.0:8085->8080/tcp
garamatic_demo_gatekeeper      0.0.0.0:8086->8080/tcp
```

That mistake is what made VULN-37 look "not reproducible" in §15.5. Re-measured
on the right port, without `.AllowAnonymous()`:

```
GET /metrics  none=302  token=302  →  /Identity/Account/Login?ReturnUrl=%2Fmetrics
```

and with it `401 / 200 / 401`. The finding was real the whole time; the port
number was a label I had written down rather than checked.

### 17.2 VULN-41 — the chat page called the agent from the browser

```
before:  fetch('http://localhost:3001/agent/chat/stream')   no credential → 401
         window.__AGENTIC_URL__ = 'http://localhost:3001'    on every page
after:   fetch('/api/agent/chat/stream')                    staff session → 200
         /Home/AgentChat HTML: no key, no port 3001, connect-src 'self'
```

`AgentProxyController` adds the key server-side and streams the upstream events
through. Proof, in the browser, as an admin:

```
/api/agent/threads  staff → 200 | no session → 302 /Identity/Account/Login
/agent/threads (agent, no key) → 401
chat "Combien de tickets ouverts avons-nous ?"
   → "get_customer_context done" then a French answer over 32 seeded tickets
```

### 17.3 VULN-42 — every message then returned 400

```
⚠️ Model override is not allowed
```

The page always sends `model`, and `allowed_llm_models` was empty, so the
hardening that stops a caller choosing an arbitrary model refused the only model
the deployment runs. `ALLOWED_LLM_MODELS` now equals `LLM_MODEL` in compose; the
same message then streamed a real answer, tool call included.

### 17.4 Still not covered

No screen-reader or mobile-viewport pass; no automated visual diff; the chat was
exercised with one model (`qwen3.5:2b`) and two questions. Rebuilding
`ticket-masala` re-created its SQLite volume again, so the demo was re-seeded
after each rebuild (`docker compose run --rm seeder`, exit 0).

## 18. Architecture — wave 11 (2026-12-13)

VULN-19 was "every .NET container dies at startup on arm64 because the Dockerfile
published for x64". The fix removed the RID, which raises two separate questions:
does the *artifact* stay neutral, and does it *run* on the other architecture?

### 18.1 The artifact: verified from the images

```
$ python3 bin/image-assembly-check.py demo-ticket-masala /app/TicketMasala.Web.dll
ok   demo-ticket-masala:/app/TicketMasala.Web.dll — machine x86 / AnyCPU (IL-only)

ok   demo-gatekeeper-api:/app/GatekeeperApi.dll            — machine … (IL-only)
ok   demo-mailing-service:/app/MailingService.dll          — machine … (IL-only)
ok   demo-odoo-integration:/app/OdooIntegration.Worker.dll — machine … (IL-only)
```

The pre-fix reading was `machine=0x8664` (§1); today all four entry assemblies are
`0x014c`. A patched copy of the DLL set to `0x8664` makes the script exit 1, so
the check discriminates rather than always saying ok.

### 18.2 The execution: blocked by emulation, and how

```
$ docker buildx build --platform linux/amd64 -f ticket-masala/Dockerfile ticket-masala
…
ERROR: failed to build: failed to solve: process "/bin/sh -c dotnet restore
"src/TicketMasala.Web/TicketMasala.Web.csproj"" did not complete successfully:
exit code: 139
```

Signal 11 inside the .NET SDK under QEMU user-mode emulation. Worth stating
plainly: this is the emulator failing, not the repository — the same Dockerfile
builds and runs natively on arm64. `docker run --platform linux/amd64 alpine
uname -m` answers `x86_64`, so emulation itself works; the SDK is what does not
survive it. x86-64 execution therefore stays **unverified**, and the report says
so in §6.8 rather than implying coverage.

## 19. The AI surfaces — wave 12 (2026-12-13)

Six AI findings closed, three left open with a reason, and five `SKIP` rows
replaced by positive checks. The wave's point is that each closed row can fail;
the mutations are listed in `AI-RESULTS.md` §7.

### 19.1 The sanitizer, executed

The vendored `purify.min.js` was run under jsdom against the payloads that matter,
including the two the previous hand-rolled blocklist passed:

```
SAFE   in="x <img src=x onerror=alert(1)>"                         out="<p>x <img src=\"x\"></p>"
SAFE   in="<iframe srcdoc=\"<script>alert(1)</script>\">"          out=""
SAFE   in="<a href=\"&#106;avascript:alert(1)\">click</a>"         out="<p><a>click</a></p>"
SAFE   in="<svg><animate onbegin=alert(1) attributeName=x dur=1s>"  out="<p></p>"
```

The bundled `marked` still reproduces `<img onerror=alert(1)>` unchanged, which is
why the scorecard treats the sanitizer as load-bearing: if `marked` ever stops
passing the payload, the row fails rather than passing quietly.

### 19.2 The rendered page, fetched from the running container

Rebuilt `demo-ticket-masala` and fetched `/Ticket/Detail/{id}` as
`gustave@desgoffe.gov` (login `302`):

```
status-render=2        # renderAiMarkdown call sites on the page
marked-parse=0         # no direct marked.parse in the view
sanitize-flag=0        # the removed {sanitize:true} option is gone
purify-tag=1           # /lib/dompurify/purify.min.js is referenced

GET /lib/dompurify/purify.min.js -> 200, 31296 bytes
GET /js/ai-render.js             -> 200, 1515 bytes
GET /lib/marked/marked.min.js    -> 200, 39903 bytes
```

The agent chat page was checked the same way: two `ai-render.js` references and
**zero** `cdn.jsdelivr.net/npm/marked`, so the unversioned CDN script is gone.

Unit tests cannot answer "does the asset ship and does the view reference it" —
these requests can. The chat conversation itself was not re-driven in this wave;
the SSE behaviour was last exercised in §17.

### 19.3 Not verified

The AI summary and roadmap were not generated live: that needs a model call and
the points above are about the render path. Browser execution of the sanitizer was
not exercised — the sanitizer was executed in Node under jsdom, and the page was
inspected statically as HTML. `dotnet test` covers the .NET side (457 tests);
nothing in this wave exercised a browser's own HTML parser.

## 20. Rate limiting — wave 13 (2026-12-13)

Adding a budget to the AI endpoints showed that no budget had ever applied.

### 20.1 The measurement that started it

`Tests/Security/AiRateLimitTests.cs` posts twelve times through the real
pipeline. Before the fix:

```
Collection: [NotFound, NotFound]      # statuses.Skip(10) — nothing was limited
```

`NotFound` because the ticket id does not exist; the point is that the eleventh
and twelfth calls were answered instead of refused. `RateLimitingMiddleware` reads
its policy from the selected endpoint, and the pipeline registered it before
`UseRouting()`, so no endpoint was selected and every policy was skipped.

### 20.2 After the reorder, live in the container

Rebuilt `demo-ticket-masala`, logged in as `gustave@desgoffe.gov` (`302`), then
posted twelve times:

```
ai-summary statuses: 404 404 404 404 404 404 404 404 404 404 429 429
```

Ten calls reach the action; the eleventh and twelfth are refused. The login route
was exercised once (`login=302`) and passed through its partitioned policy without
error — that policy is now per client address, so a single attacker cannot lock
out everyone else's login page.

### 20.3 What changed because the limits became real

Seven end-to-end tests failed with `429` on their first request, because the whole
suite arrives from one address and shares a bucket sized for human traffic. The
budgets moved into configuration (`RateLimit:*`), and `appsettings.Testing.json`
raises the login, api, general and external-submission budgets. The AI budget is
deliberately left at its shipped value: `AiRateLimitTests` asserts that number, so
raising it for the suite would have made the test assert a number nobody runs
with. 458 tests pass.

### 20.4 Not verified

The login budget's *refusal* path was not hammered live, because that would have
spent the demo's own bucket for 15 minutes; it is covered by the same middleware
and the same test shape as the AI route. The partition key is the connection
address; see §20.7 for what that means behind a proxy.

### 20.5 One thing lost

`appsettings.Testing.json` is a new file in the web project. It is a small piece
of test-shaped configuration living beside production configuration, which is the
price of making a real limit testable. The alternative — disabling limits under
test — would have meant the suite proved nothing about the control it now ships.

### 20.6 The write endpoints, after the middleware started working

With the limiter live, the untagged routes got a `write` budget — 30 per five
minutes, partitioned by user with an address fallback (VULN-45). Thirty posts to
`/Ticket/Create` as `gustave@desgoffe.gov`:

```
ticket-create statuses: 400 400 400   (first three, antiforgery rejection)
counts:   29 x 400   1 x 429
```

The action never runs (no antiforgery token), so this measures the limiter alone:
the thirty-first request is refused, and a partition callback that raised would
have produced `500`s instead of a clean `429`. The portal submit route shares the
policy but was not exercised live, because each call that passed would have filed
a real demande in the demo dataset.

### 20.7 The partition key, and a forwarded header a caller cannot use

An early draft of this record said the fix was "add `UseForwardedHeaders` with a
`KnownProxies` list". That was wrong: the middleware is already in the pipeline
and the trust list is already empty, cleared explicitly. Everything below is
measured, not inferred.

With the write budget spent, rotating `X-Forwarded-For` through three addresses:

```
after 30 without the header: 429
with X-Forwarded-For: 203.0.113.7  -> 429
with X-Forwarded-For: 198.51.100.9 -> 429
with X-Forwarded-For: 192.0.2.44   -> 429
```

The bucket did not reset, because no proxy is trusted. That is the property that
matters: a limiter whose partition key the caller controls is not a limiter.

What changed here is only discoverability. `ForwardedHeaders:KnownProxies` now
exists in `appsettings.json` (empty), read at options-resolution time so a
deployment can add its proxy without a code change. Two tests pin the halves:
with nothing configured `KnownProxies` and `KnownIPNetworks` are empty, and an
address named in configuration appears in the list. Removing the plumbing fails
the second, which is the mutation check for a test that would otherwise only be
reading a constant back to itself.

**Not verified** the trusted-proxy path end to end: no request in this demo
arrives through a proxy the app is configured to trust, so the header-honoured
behaviour is covered by the options test only.

## 21. Who a tool call is made for — wave 14 (2026-12-13)

Closing AI-03 with a real delegation token, verified against the running stack.
The point of this wave is that the *identity* changed, not just a header: the
same chat produced a tool call that used to be answered as `system`.

### The measurement

`../proofs/agent_delegation_e2e.sh`, verbatim in
`../proofs/results-agent-delegation-e2e.txt`:

```text
PASS key only, list every work item                       403
PASS key only, read one work item by id                   404
PASS key only, create a work item                         403
PASS wrong key                                            401

PASS staff token, list every work item                    200
PASS token with no roles, list every work item            403
PASS expired token                                        401
PASS token signed with another key                        401

PASS staff login                                          302
PASS chat POST without an antiforgery token               400
PASS chat POST without a session                          302
PASS delegated chat reached the agent and completed       yes
PASS a ticket tool ran under the delegated identity       yes
PASS no authorisation error in the stream                 yes

pass=14 fail=0
```

The tool call itself, captured from the stream as `gustave@desgoffe.gov`:

```text
event: tool_call
data: {"tool": "get_customer_context", "args": {"customer_email": "demo@example.com"}}
event: tool_result
data: {"result": "... |"total_tickets": 22, "open_tickets": 0 ..."}
event: tool_call
data: {"tool": "list_customer_tickets", "args": {"customer_email": "demo@example.com", "status": "open"}}
event: tool_result
data: {"result": "... "count": 22 ...}
```

`list_customer_tickets` hits `GET /api/v1/work-items`, which a service principal
is refused (403, measured twice above). It returned 22 tickets, so the call was
authorised as the staff member.

### Two consequences measured, not assumed

- **Background notifications still work.** A portal submission after the change
  produced `notification.queued recipient=demo@example.com` and a matching
  `notification.result status=queued` in the consumer, and the service principal
  read that single ticket by id (`200`) while still being refused the list
  (`403`).
- **The health probe had been conflating reachability with authorisation.** Its
  `list_tickets(limit=1)` probe logged
  `service.list_tickets.failed ... 403 Forbidden` and reported the dependency as
  failing. `/health` now returns
  `{"status":"healthy","services":{"ticket_api":"connected",...}}` because the
  probe asks whether the API answered, not whether it will list data (T-69).

### The lockout this uncovered

Running the proof repeatedly produced `login page: 429` — page loads and credential
posts shared one per-address bucket. Split by method (`LoginRateLimitPolicy`), two
consecutive full runs now pass; before, the second was refused.

### Not covered

The MCP surface has no staff session, so `get_customer_context` there now fails
closed (403). That is the finding being closed rather than a regression to
paper over, and it is recorded in the register. `AI-04` (thread ownership) is
unblocked by the subject now existing, and still open.

### Correction, same session (the probe and the e2e)

Re-running the proof before committing found the health repair above was half a
fix. Counting a 401/403 as "connected" made the status line read correctly while
the probe kept calling a business endpoint every five seconds and logging
`service.list_tickets.failed ... 403` each time — measured at twelve error lines
per minute. A dependency that answers correctly produced constant errors, and a
real outage would have been one line among them. The probe now calls the API's
own unauthenticated liveness route (`GET /health`), outside `_call_port` so it is
neither logged as a failure nor retried into the circuit breaker. Measured after:
`{"status":"healthy","services":{"ticket_api":"connected",...}}`, and **0**
`list_tickets.failed` lines in sixty seconds where there had been twelve.
`TestHealthProbe` now asserts the probe's URL, so reverting to the business call
fails the test (verified: 3 failures, then restored).

The e2e then failed differently, and honestly. The demo model is a 2B quantised
Qwen with `LLAMA_ARG_CTX_SIZE=4096`; the staff chat sends about 4.8k tokens of
tool schemas and customer context, and the stream died mid tool-call with
`exceeds the available context size (4096 tokens)`. It had passed twice earlier
for the same reason it now failed: the seed data had grown by one ticket. The
demo context is now 8192 (`LLAMA_CTX_SIZE`), which is a configuration limit, not
a property of the delegation chain.

With that fixed the chat loops instead — the 2B model sometimes keeps calling
tools until LangGraph's 6-step `recursion_limit` — and a manual run of the same
request completed on the first attempt. That is model non-determinism, so the
check now makes up to three attempts and prints which one succeeded
(`delegated chat completed (attempt 1/3)`); a rising number is the signal that
the demo model, not the chain, is failing. The security assertions — a tool ran
under the delegated identity, no authorisation error in the stream — are
unchanged and run on whichever attempt produced the stream. Two consecutive runs
after the change: **pass=15 fail=0** and **pass=15 fail=0**, both completing on
attempt 1/3.

### The budget the proof spends, found by spending it

Verifying repeatedly then produced `429` on the login POST — five successes and
then nothing, from 23:46 to 23:47. That is `RateLimit:Login:PermitLimit` (5 per
15 minutes per address) doing its job: the proof signs in once per run, so five
runs exhaust the budget for the whole address. The script had reported this as
`could not read the login antiforgery token`, which reads like a delegation
failure and is not one. It now exits **3** with the reason, for both the page GET
and the POST, so a spent budget is never mistaken for a broken chain. The five
permits that had been consumed freed together 15 minutes after the first, and two
runs then passed back to back.

The secret scan then failed on the new script, and the honest answer was not the
one I reached for first: I assumed the `Authorization: Bearer $AGENTIC_API_KEY`
line was the finding and allowlisted the variable. It was not — the finding was
`Bearer definitely-not-the-key`, the deliberate wrong key the proof has to send
to show it is refused. `definitely-not-the-key` is now allowlisted, anchored, and
a canary proves the gate still fires: a file containing
`Authorization: Bearer sk-live-...` inside the tree is reported (1 finding), and
removing it returns "no leaks found".

## §21 — Thread ownership, measured live (AI-04, 2026-12-14)

`agentic-service` and `ticket-masala` were rebuilt and the delegation proof was
re-run. Section 4 is new: two seeded staff accounts, the same client-chosen
thread id, and a cross-subject read/delete.

```text
$ bash security-review/proofs/agent_delegation_e2e.sh
── 4. Whose conversation is it (AI-04) ─────────────────────────────────
PASS the owner sees their own thread in the list          yes
PASS second staff login                                   302
PASS another staff member cannot read the thread          404
PASS another staff member cannot delete the thread        404
PASS another staff member's list excludes it              yes
PASS the owner can still read it afterwards               200
──────────────────────────────────────────────────────────────────────────
pass=21 fail=0
```

Two things worth recording:

- **The chat still works with a subject mandatory.** The proof's section 3
  (delegated chat, a tool call, no authorisation error) passes on attempt 1/3 —
  so requiring an identity did not lock staff out of their own assistant.
- **The first version of the DELETE check measured the wrong control.** It
  returned `400` because the proxy action carries `[ValidateAntiForgeryToken]`
  and curl sent no token — antiforgery, not ownership. The check now fetches the
  second session's own token first. A 400 would have been reported as "the other
  user could not delete it", which is the right conclusion for the wrong reason.

## §22 — Who decided, what was done, and what it cost to ask (2026-12-14, wave 15)

`agentic-service` and `ticket-masala` were rebuilt from the commit under test and
probed directly, because all three findings in this wave are about *who a request
claims to be* — a class of defect that unit tests can only check against the
assumption it was written with.

**An approval needs a person, not a key.** Both decision endpoints, called with the
shared key and no delegation token:

```text
$ curl -X POST localhost:3001/approvals/proof-nt/approve -H "Authorization: Bearer $AGENTIC_API_KEY"
{"detail":{"error":"A staff identity is required for this request","request_id":"d6e39d5f…"}}
403
$ curl -X POST localhost:3001/approvals/proof-nt/reject  -H "Authorization: Bearer $AGENTIC_API_KEY"
403
```

The `X-Approver-Id` header is refused the same way — there is nothing left to read
it. A first probe returned `401` for both, which looked like the same answer and
was not: the key had been sent as `X-API-Key` instead of `Authorization: Bearer`,
so the middleware refused the request before any handler ran. Recorded because
"401" and "403" are one character apart in a report and mean different controls.

**Thirty-nine endpoints gained a budget, and a page load does not spend it.** With
the global limiter deployed, 200 concurrent requests to `/health`:

```text
run 1:  62 x 200, 138 x 429
run 2:   8 x 200, 192 x 429      (bucket still draining from run 1)
```

Ordinary traffic is not collateral: six simulated page loads — 30 requests for
`css/bundle.css`, the tenant logo, `style.css`, `site.js` and the login page —
returned `30 x 200`. The bucket is 50 tokens with 10 replenished every 10 s and a
queue of 5, so browsing fits and a flood does not.

**A tool call now names its caller.** Signed in as the seeded admin, one message
through the staff proxy, which mints the delegation token:

```text
agent.tool_call arg_keys=['customer_email'] duration_ms=5.3 error= outcome=ok
  subject=f894cf0e-7ef4-4dc4-9dd4-792abb00e439
  thread_id=f894cf0e-7ef4-4dc4-9dd4-792abb00e439:proof-nt-3 tool=get_customer_context
agent.tool_call arg_keys=['customer_email'] duration_ms=3.3 error= outcome=ok
  subject=f894cf0e-…:proof-nt-3 tool=list_customer_tickets
```

The subject is the staff member's, the thread key is scoped by it (AI-04), and the
argument *names* are recorded while the values — a customer's address — are not.

**The scorecard row can fail.** Restoring the header read in `api_approve` flipped
the row:

```text
VULN-52  Medium   OPEN    an approval can still be attributed to a name the caller supplied: header-still-read
VULN-52  Medium   CLOSED  the approver and the rejecter are the delegated subject; X-Approver-Id is gone…
```

**The register now has a gate of its own.** Seven findings (VULN-46–49, VULN-52–54)
had a scorecard row and a detail section but no row in the register table, and the
prose count had drifted from the table. `bin/check-findings-register.py`, run by
`just sec`, checks the scorecard, the table and the detail sections against each
other and reports `ok: 54 findings`; deleting a row, changing a severity, renaming
a section heading or editing the count each make it exit 1.

## §23 — A forged sender, an inbox that never worked (VULN-55, 2026-12-14)

`security-review/proofs/email_ingestion_e2e.sh` runs the real application against a
throwaway GreenMail container and posts three messages over SMTP:

| # | `From:` | `Authentication-Results` | expected |
|---|---|---|---|
| 1 | `citoyen@desgoffe.be` | none | refused: unauthenticated |
| 2 | `habitant@desgoffe.be` | `dmarc=pass header.from=desgoffe.be` | accepted, ticket owned by the sender |
| 3 | `partenaire@partner.example` | `dmarc=pass header.from=partner.example` | refused: off the allow-list |

```text
== T-05 end-to-end: a forged sender cannot create a ticket ==
  ok   app is healthy
  ok   email-ingestion health check is registered and healthy (Healthy)
posted 3
  ok   exactly one message was accepted (1)
  ok   the other two were refused (2)
  ok   the forged sender is refused for being unauthenticated
  ok   the authenticated stranger is refused for being off the allow-list
  ok   the vouched-for message is accepted as verified
-- what the database holds --
tickets: [('Probleme de collecte', 'habitant@desgoffe.be')]
customers: ['habitant@desgoffe.be']
  ok   the ticket exists, is owned by the authenticated sender, and the forged address has no account
pass (all checks)
```

**What the run found that reading had not.** The mailbox path had never worked.
First defect: the ticket was created with the literal customer id `system-email`,
which no account has, so the lifecycle answered `Customer not found` for every
message — and the message stayed unread, so it was retried every five minutes
forever. Second defect, visible only once the first was fixed: the audit row's
`UserId` is a foreign key, and `new TicketContext("system")` is not a row, so the
insert failed as a whole (`SQLITE_CONSTRAINT_FOREIGNKEY`). The same invented actor
sat in `DispatchController.AssignTicket`, found by the same search.

**A third, in plain sight.** The hosted service started unconditionally and
connected to the shipped placeholder `imap.example.com`, writing a stack trace every
five minutes: `grep -c error` on a 30-minute window read **862** lines. Ingestion is
now off unless `EmailSettings:Enabled` is true, and `/health` carries a registered
`email-ingestion` check instead of a class nobody had wired up.

**Mutation checks.** Restoring `"system-email"` makes both attribution tests fail
with `Customer not found` — the original defect, reproduced. Making
`SenderAuthentication` accept everything fails 7 tests. Four scorecard mutations
(invented customer id, authentication no longer required by default, `Classify`
ignoring the verdict, the processor ignoring it too) each flip VULN-55 to OPEN.

## §24 — A nonce that a browser accepted and a checker could not read (VULN-57, 2026-12-14)

The CSP migration was already committed when its own live checker began failing
**intermittently** on `/TicketSearch` — one run passed, the next reported an inline
block "without the response nonce". Intermittent is the interesting case: a page
that is sometimes wrong is usually a check that is sometimes wrong.

**First hypothesis, wrong.** The layout carries an HTML comment containing a
literal `<script>` while explaining the SRI attributes; a regex paired it with the
next real `</script>`. Stripping comments fixed a stable false positive, not the
intermittent one.

**Second hypothesis, also wrong at first.** The checker logged in on every run,
posting the form regardless of the saved session, so repeated runs spent its own
five-attempt login budget and produced `429`. Real defect, fixed by probing a
protected page before posting — but it explained the lockout, not the mismatch.

**What the measurement showed.** Three consecutive fetches of the same page:

```
run 1 header nonce=zmuqAKeXEyhSBqv6goT10w==   attribute=zmuqAKeXEyhSBqv6goT10w==
run 2 header nonce=iclUnKWsRD9GOahZ8KLEKw==   attribute=iclUnKWsRD9GOahZ8KLEKw==
run 3 header nonce=+4FPr7EiNp/jWit7UMPDHg==   attribute=&#x2B;4FPr7EiNp/jWit7UMPDHg==
```

Standard base64 emits `+` and `/`; Razor HTML-encodes attribute values, so a nonce
containing `+` rendered as `&#x2B;`. **A browser entity-decodes the attribute
before comparing, so the policy was enforced correctly the whole time** — the
failure existed only in the text. Probability of at least one `+` in 22 base64
characters: `1 − (63/64)^22 ≈ 29%`, which is exactly the observed intermittency.

**Fix, and the measurement afterwards.** The nonce is now
`WebEncoders.Base64UrlEncode(RandomNumberGenerator.GetBytes(16))` — still 128 bits,
inside the CSP `base64-value` grammar, and never escaped. A unit test drives the
middleware 200 times and asserts the alphabet and that the header carries the same
value; reverting to `Convert.ToBase64String` fails it (`Failed: 1, Passed: 0`).
Live, over 40 renders of `/TicketSearch`:

```
raw-byte mismatches: 0/40   entity-escaped attributes: 0/40
```

and `csp_pages_check.py` exits 0 on three consecutive runs (previously ~1 in 3):

```
ok   staff login accepted
ok   /Dispatch/Backlog: 1 nonced block(s), 11 action(s) all resolvable
ok   /TicketSearch: 1 nonced block(s), 2 action(s) all resolvable
ok   /Projects: 1 nonced block(s), 0 action(s) all resolvable
ok   /Home/AgentChat: 1 nonced block(s), 0 action(s) all resolvable
ok   /Home/Demo: 0 nonced block(s), 1 action(s) all resolvable
all pages consistent
```

**The guard that stops the checker from lying.** A dead session redirects to the
login page, which answers **200** — so the checker was measuring a page it had
never rendered, and reporting its verdict as that page's. It now refuses:

```
anonymous /Dispatch/Backlog -> final url: .../Identity/Account/Login?ReturnUrl=%2FDispatch%2FBacklog
guard would refuse this page: True | status: 200
```

**Scorecard mutations**, each flipping VULN-57 to OPEN and each restored:

```
standard base64 again   → OPEN  nonce-needs-html-escaping
test renamed            → OPEN  nonce-alphabet-unpinned
'unsafe-eval' restored  → OPEN  unsafe-eval-allowed
one onclick= restored   → OPEN  inline-event-attribute
```

**What this cost and what it bought.** The policy never stopped working — the
defect was in the review's ability to *see* it, which is the failure mode this
review has now recorded four times (a scorecard row that counted a pattern in the
wrong body; a probe that called 403 "reachable"; a CSRF check that measured
antiforgery; this one). The class is the same: a check whose failure mode is a
plausible-looking pass, or here a plausible-looking mismatch.

## 23. Forwarded-header trust: an empty list is not "trust nobody" (VULN-62)

Chasing T-31's residual — does naming a proxy produce a `Secure` cookie — the
control turned out not to be the one in force. The application ran the real build
(`TicketMasala.Web.dll`) with a throwaway SQLite file, sent
`X-Forwarded-For: 203.0.113.7`, and read the address the app logs for itself
(`Rejected portal login token from …`, i.e. `Connection.RemoteIpAddress` after
forwarded-header processing):

| Trust list | `X-Forwarded-For: 203.0.113.7` → address the app saw |
|---|---|
| nothing named (shipped default) | `203.0.113.7` — header **honoured** |
| `127.0.0.1` named | `203.0.113.7` — honoured (correct) |
| `192.0.2.9` named | `127.0.0.1` — ignored (correct) |

So clearing `KnownProxies` and `KnownIPNetworks` makes the middleware skip the
peer check entirely. The comment claiming that made `X-Forwarded-For` inert
described the opposite of what the code did.

After the fix (no named proxy ⇒ `ForwardedHeaders.None`), the same three cells:

```
empty-list         -> Rejected portal login token from 127.0.0.1     (header ignored)
loopback-trusted   -> Rejected portal login token from 203.0.113.7   (honoured)
other-trusted      -> Rejected portal login token from 127.0.0.1     (ignored)
```

Reproduce: `./security-review/proofs/forwarded_header_trust.sh`.

**Correction to §20.7.** That entry recorded "a forged `X-Forwarded-For` does not
buy a new partition" from a measurement against the `write` limiter while signed
in as staff. When the caller is authenticated that limiter partitions by **user
id**, so the client address never enters the partition key — the test could not
observe the property it was cited for. The conclusion was true of that limiter and
silent about the address-partitioned ones (`login`, `external-submission`, and the
unauthenticated `write` fallback), which were evadable.

**Second correction, about this wave's own instrumentation.** Three earlier
attempts at this measurement were invalid and said so only when read closely: the
first probed the antiforgery cookie (whose `SecurePolicy` is not `SameAsRequest`,
so it never carries `Secure`), the second started two app instances concurrently
and reported the wrong one, and the third used a relative DLL path after changing
directory so the app never started (`http=000`). Each failure looked like a
verdict until the raw cookie line was printed.

## 24. The mail path: an open relay and an unescaped body (VULN-63, VULN-64)

Measured on the rebuilt `garamatic_demo_mailing`, 2026-12-14. Full transcript:
`mail-relay-closed.txt`.

**Before.** `POST /send` with no credential, on a port published to every
interface:

```
anonymous -> 200 {"status":"sent","to":"victim@elsewhere.example"}
Mailhog   -> to: ['victim@elsewhere.example'] | subject: ['Your account is locked']
```

The message was dispatched, not merely accepted, and it left under the sender this
service is configured with.

**After.** Five cells, all on the same container:

```
anonymous         -> 401
wrong token       -> 401
correct token     -> 200
display-name rcpt -> 400 "not a plain email address"
crlf subject      -> 400 "contains a control character"
metrics/health    -> 401 / 200, Prometheus still reports the target up
```

**The template fix, through the broker.** A `ticket.created` event carrying
`<img src=x onerror=alert(1)>` was consumed (`Event received: ticket.created`) and
delivered as `&lt;img src=x onerror=alert(1)&gt;`; a ticket the running demo created
with the same description produced the same escaped line.

**Two corrections this wave forced on me.** The first template test asserted
`DoesNotContain("onerror=")` — the escaped text legitimately still contains that
substring, so the assertion described the payload instead of the property; the
checker now requires a tag opener to be absent. And the token helper accepted a
bare `Authorization: <token>` because it stripped the scheme only when present;
requiring `Bearer` made the check stricter, which the unset-variable test had
already been asserting by accident.

**Not shown.** No SendGrid key, so delivery was proven into Mailhog; the tunnel was
not started, so external reachability of `8087` is unproven; `email.send` over the
broker still carries caller-chosen recipient/subject/body behind shared broker
credentials — T-72 stays Partial for that.

## 25. The money path: three amounts, six mutations (VULN-65 … VULN-68)

Measured on the rebuilt `garamatic_demo_odoo_bridge`, 2026-12-14. Transcript:
`odoo-money-path-live.txt`; mutation run: `mutation-odoo-money-path.log`.

Three `event.ticket.resolved` events published to the running broker:

```
WS-ZERO-1    0      -> "resolved with billable amount 0; nothing to invoice"   (ack, no invoice)
WS-PAID-1  150.00   -> "Created Odoo invoice 25 ... status: posted"
WS-NEG-1   -75.00   -> "Refusing to invoice: unit price -75.0 is negative" ... DLQ
```

Before this change all three would have posted an invoice; the €0 case was what the
demo's own seeder produced for every resolved ticket, so the ledger had been collecting
zeros.

The duplicate-invoice race cannot be triggered on demand against the live broker — it
needs a redelivery while the first copy is in flight — so it was measured where it is
decidable: three concurrent deliveries through `InvoiceStateMachine` against a fake Odoo
that separates the `ref` lookup from the creation. Three invoices without the gate, one
with it. That is M1 in the mutation log.

**Two things my own work got wrong, both caught by the tests I had just written.** The
first `NothingToInvoice` guard used `<= 0`, which filed a negative amount as "nothing to
bill" — the confusion the change existed to remove. And the first negative-amount test
asserted against a permissive fake, so it measured the fake; it now runs the real state
machine over the real invoice service and asserts that no RPC happens.

**Not shown.** No second replica, so the gate's cross-process limit is argued, not
measured. The DLQ entry and invoice 25 are left in the demo data as evidence rather than
re-seeded away.

## 26. The two static sites: headers that never reached the assets (VULN-69 … VULN-71)

`masala-web` and `garamatic-web` have no request handler, so every previous pass — SAST,
DAST, SCA, image scan, IaC scan — had nothing to say about them. The controls on a service
like this live in the server config, and that had not been read.

Measured on the running containers (`docker ps`: `garamatic_demo_masala_web` :8091,
`garamatic_demo_garamatic_web` :8090):

```text
GET :8091/                      -> X-Frame-Options, X-Content-Type-Options, X-XSS-Protection
GET :8091/assets/main-*.js      -> (no security header at all)
GET :8090/                      -> (no security header at all)
GET :8090/script.js             -> (no security header at all)
Server header, both             -> nginx/1.27.5
```

`masala-web`'s cache location set its own `Cache-Control`; nginx replaces rather than
merges `add_header`, so exactly the responses carrying the site's JavaScript and CSS lost
every server-level header. The portal had the same defect (VULN-23) — this service was
never checked. `garamatic-web`'s config declared no header at all.

`masala-web/config-viewer.html` ships (it is a Vite input) and loaded
`cdn.tailwindcss.com` — an unpinned in-browser compiler — plus four cdnjs resources with no
`integrity`, on a site with no CSP.

After the fix, the same probes:

```text
GET :8091/ and /assets/main-*.js -> XFO, nosniff, CSP, Referrer-Policy, COOP, CORP,
                                    Permissions-Policy, HSTS;  Server: nginx
GET :8091/health                 -> Content-Type text/plain + the same header set
GET :8090/ and /script.js        -> the same header set;  Server: nginx
```

CSP enforcement was checked in headless Chromium rather than inferred from the header, since
a policy that blocks the page's own modules still returns 200:

```text
/config-viewer.html -> placeholder replaced, Prism highlighted (<span class="token comment">),
                       rendered by the bundled module and the SRI-pinned CDN script
/                   -> reveal module ran (class added), 0 CSP violations in the log
garamatic-web /     -> #uptime filled ("UPTIME: 805d 19:55:15"), 0 CSP violations
```

Two defects in the checker itself, both found before it was trusted: it parsed one
`location` block out of three (resuming on a closing brace dropped the nesting depth), and
its server scope was truncated by a comment containing the word "location". It now fails if
the number of blocks it parsed differs from the number declared, so a partial parse cannot
report CLOSED — and that coverage check immediately surfaced `location /health`, which
shadowed the header set with an `add_header Content-Type` of its own.

## 27. The broker as a boundary: one account per service (VULN-72)

Every service authenticated to RabbitMQ as `garamatic`. Measured against the management API
before the change: eleven containers, one account, no per-service authority. `mailing.queue`
is bound to `email.send` and `odoo-bridge` to `event.invoice.create_requested` with
auto-posting on, so one credential could mail anyone or make the ERP post an invoice.

`demo/rabbitmq/init-permissions.sh` now creates one account per service and applies
`configure`/`write`/`read` plus topic permissions; the live proof is
`proofs/broker_grants_live.sh`:

```text
ok   agentic_consumer consumed by 'agentic'
ok   mailing.queue consumed by 'mailing'
ok   odoo-bridge consumed by 'odoo-bridge'
ok   ticketmasala.ticket.created consumed by 'ticket-masala'
ok   heartbeat publishes event.ticket.created -> denied
ok   ticket-masala publishes email.send -> denied
ok   ticket-masala reads mailing.queue -> denied
ok   seeder publishes event.ticket.created -> denied
```

Flow check after the change (gatekeeper ingestion, `202`): mail arrived in Mailhog for the
submitted address and the queues reported deliveries on `mailing.queue`,
`ticketmasala.ticket.created`, `odoo-bridge` and `agentic_consumer`.

Permission semantics that had to be measured, not assumed:

```text
QueueBind on mailing.deadletter -> ACCESS_REFUSED - write access to queue 'mailing.deadletter'
  => binding a queue is a write to that queue
QueueBind to event_exchange.dlx  -> ACCESS_REFUSED - read access to exchange 'event_exchange.dlx'
  => binding also needs read on the exchange
```

The first version of the denial probe printed `ALLOWED` for all four attempts, including the
seeder whose grants are deny-all: `basic_publish` is fire-and-forget and the 403 arrives on
the channel afterwards. `confirm_delivery()` is what makes the assertion real.

Residual: the gatekeeper maps an arbitrary `eventType` onto `event.{type}`, so it can still
forge the three namespaces it validates (`ticket`, `invoice`, `payment`). It can no longer
publish mail. Closing that needs a fixed ingestion contract per template.

## 29. The ingestion boundary, and what running the integration suite cost (VULN-73 … VULN-77)

Recorded 2026-12-14. `gatekeeper-api` is built from the ticket-masala repository
(`demo/docker-compose.yml` builds `src/GatekeeperApi/Dockerfile` from that context), which is
why an earlier note in this review — "the gatekeeper has no broker code" — was wrong.

### The elevator

```text
POST http://localhost:8093/api/ingest   (anonymous)  -> 202
POST http://localhost:8086/api/ingest   (anonymous)  -> 401
```

`portal/nginx.conf` proxied `/api/` to the gatekeeper and injected `X-Api-Key`, so the public
web server authenticated on the caller's behalf. Mailhog held two messages for the address in
the payload four seconds later. After the fix: anonymous ingest `404`, SPA `200`,
`/api/portal/tickets` `401` (unchanged), no mail to the probe.

### The contract

```text
demo profile    payment.refunded  -> 400  (names the accepted set)
demo profile    ticket.created    -> 202
no override     payment.received  -> 400  accepted: ["ticket.created","ticket.resolved"]
no override     ticket.created    -> 202
```

The last two lines are the same image run without `Gatekeeper__AllowedEventTypes`, which is
the property that matters for a deployment: absence means the intake contract, not "anything".
Present-but-empty refuses everything.

### The harness that could not start

`make test` had been reporting a dependency failure, so nobody read it as a broken gate. The
`odoo` healthcheck called `wget`; the image has `curl` and `python3` and no `wget`. Behind it,
`ticket-masala` and `gatekeeper-api` were given `RabbitMQ__HostName` with no credentials, so
the connector fell back to `guest`, which the broker refuses from another container.

First successful run of the suite in this review:

```text
Test Summary
Passed:  6 suites    Failed:  4 suites
individual: 112 passed, 13 failed
ingestion assertions: all pass (payment.received, invoice.*, user.created, ticket.assigned)
```

Every one of the 13 is a premise a security fix changed, not a defect in the product; they are
listed in the register under VULN-76, which stays **open**.

### The grant that only failed cold

`make up` from a recreated broker left `odoo-integration` exiting:

```text
ACCESS_REFUSED - write access to exchange 'event_exchange.dlx' in vhost '/' refused for user 'odoo-bridge'
```

Declaring a queue whose `x-dead-letter-exchange` is that exchange needs write on it. The
VULN-72 proof ran against a **warm** broker where the queues already existed, so it could not
see this. After adding the dead-letter and retry exchanges to the grant, `make up` from a
recreated broker returns `UP_EXIT=0`, 27 containers, none unhealthy, and `odoo-bridge` is
healthy with its queue present.

An authorisation proof run against warm state tests the authorisation, not the bootstrap.

### Checkers and their own defects

`bin/check-ingestion-boundary.py` (2 properties, 7 mutations), `bin/check-integration-harness.py`
(2 properties, 2 mutations), `security-review/proofs/ingestion_boundary.sh` (5 live
assertions). Two mutations caught defects in the checkers rather than the code:

- M6 coalesced the configuration read with `?? ""` and the row stayed CLOSED, because it
  asserted the literal `configuredEventTypes is null` appeared — the name-not-property defect,
  third time in this review.
- the harness checker matched the word `wget` inside the comment explaining its removal — the
  same mistake, twice in one wave. Comments are stripped now.

`bin/risk-matrix.py` also hardcoded the expected totals (`{"Fixed": 74, ...}`), so every wave
that added a finding failed the check until a literal was edited. It reads them from the
register's totals line now, which `bin/check-threat-model.py` independently holds to the
register's table.
