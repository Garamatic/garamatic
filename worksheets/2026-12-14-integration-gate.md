# Worksheet: the integration gate, and three defects it was hiding

## Session
date: 2026-12-14
branch: main (meta), security-hardening (ticket-masala, agentic-service)
services: ticket-masala, agentic-service, integration-tests, demo

## Done

Closed **VULN-76** and found three more findings while closing it.

### VULN-76 — the suite could not observe the hardened contract

`make test` had been a gate that misreported in two independent ways:

- **It spoke a retired auth model.** The harness sent one `X-Api-Key` and treated
  it as an identity — which is exactly what AI-03/VULN-50 removed. The suite now
  mints the delegation token the issuer mints (`v1.<payload>.<hmac>`, verified
  against `AgentDelegationService.CreateToken` byte for byte) and sends it with
  the key on ticket-masala and agentic calls.
- **It tested stale code.** The recipe ran `build test-runner` and then `up`, so
  the services under test came from whatever image was cached. A fix in a service
  could not be seen by the tests meant to verify it: the run above executed a
  12:14 image of `agentic-service` while the fix was written at 21:01. `make test`
  now builds the stack.

Three more premises were wrong in the harness itself: the agentic service had no
`API_KEY` (so every protected route answered 503 and the suite called it an
unreachable API), it had no broker credentials (so `/emails` answered 200 while
the broker logged `PLAIN login refused`), and two probes followed the login
redirect and then judged the login page's 200 as the API answering.

Assertions were changed only where the *contract* changed, and each now asserts
something stronger: an authenticated unknown route must be 404 (not challenged
and not disclosed), an authenticated agent listing must be 200 (not "under 500"),
the deprecated `PATCH /api/tickets/{id}` became `GET`+`PUT` on the canonical
route the service's own `Deprecation:` header names.

### VULN-77 (Medium 6.5) — the agent's REST routes shed the caller

AI-03 bound the delegation token on the chat, thread and approval handlers only.
`/tickets`, `/tickets/{id}`, `/tickets/{id}/resolve` and
`/customers/{email}/context` forwarded nothing, so ticket-masala answered them as
a bare `Service` and refused with 403 — the endpoints were dead for the staff
member they serve, and the unit suite could not see it because it stubs the
client.

The first fix bound them handler by handler and **missed `api_create_invoice`**,
which reaches the ticket API through `get_ticket`. The binding moved to a
request-scoped middleware, which a new route inherits. Live: `/tickets` and
`/customers/{email}/context` → 200 with a token, 502 key-only.

### VULN-78 (Medium 5.3) — a refused transition reported as a server fault

Three layers, only the first visible:

- `DomainException` (what the aggregate throws) had no arm in the error mapping;
  `DomainRuleException`, a different class, did.
- The mapping was **dead**: `AddExceptionHandler<GlobalExceptionHandler>()`
  registers an `IExceptionHandler`, but the pipeline calls
  `UseExceptionHandler("/Home/Error")`, a page that knew three types and always
  returned HTML.
- `TicketResult.Fail(Exception)` **threw the type away**, so the controller could
  only answer 500 for any failed lifecycle command.

Now: one `ApiErrorMapping` table behind the registered handler, the page and the
controller; `TicketResult` carries `Error`; client errors log at Warning.
Measured on the real pipeline: `POST …/resolve` on a `Pending` ticket → **409**
`application/problem+json`, previously **500**.

### VULN-79 (Low 3.1) — two error branches, one corrected

The gateway mapper translated `UpstreamError` correctly and answered **502 for
every raw `httpx.HTTPStatusError`**. `queue_invoice` uses the second path, so an
invoice for a missing ticket was a gateway fault — which a retry policy retries
forever. Both branches now share `_gateway_status_for`.

### Later additions (same session)

- **VULN-80** — the two functional fixtures share one in-memory database for the whole
  process, and they seeded it only `if (!db.Projects.Any())`, so an earlier test writing
  there silently suppressed the seed; every test still passed because an empty list is a
  valid answer. The seed is now name-scoped, a guard test (`Seeded_Project_Is_Visible_Through_The_Api`)
  observes the row through the API, and `bin/check-test-fixtures.py --id VULN-80` holds both
  in place. Mutation-tested both directions; each mutation fails only the guard out of 523.
- **VULN-33 record restored** — the explanation ("the `IAuthenticationService` stub makes
  authorisation inert") had been retracted on one unreproducible run; a four-way probe
  (stub × header) showed `200/200/401/401`, so the stub is the mechanism and the retraction
  was wrong. The fixture's decorative `Authorization: Test` header is gone.
- **`bin/secret-scan.sh` range mode** no longer prints "no secret in 0 commits" when the
  range is empty; it says there is nothing to scan and points at `history`.

## Decisions

- The harness **mints** the delegation token rather than asking for one, because
  ticket-masala has no minting endpoint (the token is minted by the staff session
  that starts a chat). Signing with the issuer's key is what the issuer does; it
  is not a bypass. Recorded in the harness docstring.
- Assertions were strengthened, not relaxed, wherever the product's contract had
  changed. Where a probe genuinely measures a challenge (an unmatched route), it
  now uses `redirect: 'manual'` — otherwise `fetch` follows the 302 to the login
  page and reports its 200.
- `VULN-77`'s check asserts the **middleware**, not a list of handlers: an
  enumeration is what missed `api_create_invoice`.

### The branch is being published by something outside this session (2026-12-14)

`refs/remotes/origin/main` reads `31b3676` with reflog `update by push` two minutes after
this session's commit, and `git ls-remote origin refs/heads/main` agrees the remote has it.
No command in this repository pushes (`scripts/push.sh` exists but nothing calls it; the
hooks are git-lfs only), and no push was issued here. The other such entry, `e75dadb`, is 14
minutes after its commit. Cause unidentified; recorded because it is wrong to keep saying
"nothing pushed", and because it changes VULN-01: the history rewrite now has to account for
a published `main`, not just a local branch.

## Checks run

- `dotnet test` **522 passed** (ticket-masala), `agentic pytest` **333 passed**.
- `make test`: 10 suites, see the run log for the pass count.
- `just sec` — scorecard **open=1 closed=79** (VULN-01 only).
- Nine mutations across the two new rows; each flips its check and restores
  byte-identically.

## Next

- **VULN-01** remains the only open finding: revoke the OpenAI key, then
  `just sec-rewrite-plan`.
- **Resolved, after the answer went round the wrong way once.** `WorkContainersApiFunctionalTests`
  observes a `200` on `/api/v1/work-containers` where the real pipeline refuses. The recorded
  explanation — the `IAuthenticationService` stub answers every scheme with an `Employee` principal
  — is **correct**, and it was briefly retracted on bad evidence. Four-way probe of that fixture in
  one run:

  | stub | `Authorization: Test` | status |
  |---|---|---|
  | yes | yes | 200 |
  | yes | no | 200 |
  | no | yes | 401 |
  | no | no | 401 |

  So the stub is necessary and sufficient, and the header is decorative (no scheme named `Test` is
  registered). The earlier single-variable run that reported `200` without the stub was not
  reproducible and is withdrawn, not explained. The header line was removed from the fixture
  (behaviour-neutral; 6/6 green) because it implied an authentication nothing performs.
- Still unsmelled: the same fixture calls `services.BuildServiceProvider()` inside
  `ConfigureTestServices` to create the schema. It works, so it was left alone, but it means the
  `EnsureCreated` may run against a different container than the one serving requests.
- VULN-77 hid for a different reason: the unit suite stubs the ticket client, so no HTTP hop
  existed to be refused.
