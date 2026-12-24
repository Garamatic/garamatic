# Findings Register — Garamatic

Pass 1: static analysis + config review. Method and coverage gaps: see `README.md`.

**AI / agentic findings live in a separate chapter:** `ai-agentic-findings.md`
(AI-01…AI-09, measured by `proofs/ai_scorecard.sh`, baseline 9 of 9 open). They
are kept out of this table so VULN ids stay stable, and they deliberately
outrank several rows below — AI-02 (agent can approve its own spend) and AI-03
(no caller identity in any tool) are the stack's worst paths to money and data,
and neither is expressible as a single-line VULN.
Scores are CVSS v3.1 estimates from static evidence; each carries its vector.

Every row below has a deterministic check in `proofs/scorecard.sh`, and the
three deepest findings (VULN-02, VULN-03, VULN-06) additionally have executable
proofs. Baseline: **17 of 17 open**, captured verbatim in `proofs/RESULTS.md`.
Re-measure with `just sec`; gate on it with `just sec-strict`.

Current state (2026-12-24): 84 findings, **1 open, 83 closed**. VULN-01 is the
last one: it needs the key revoked in the provider console and the git history
rewritten, both of which are the repository owner's call. `scorecard.sh`
reports the same `open=1 closed=83`: its counters count ids rather than rows, and
the one grouped row (`VULN-02\,06`) is expanded before counting.
`bin/check-findings-register.py` holds the two documents to each other, so a
missing row, a missing detail section or a drifted total fails `just sec`.

**VULN-19 and VULN-20 were found by running the stack, not by reading it.** On
2026-12-13 `docker compose up` was executed end to end for the first time; both
defects had survived every static pass. Evidence: `proofs/RUNTIME.md`.

| ID | Sev | Score | Finding | Module | Scorecard |
|---|---|---|---|---|
| VULN-01 | Critical | 9.1 | OpenAI API key committed in `ticket-masala` git history | 5 | **open** |
| VULN-02 | Critical | 9.1 | LLM agent endpoints exempt from authentication | 3, 4 | CLOSED |
| VULN-03 | Critical | 9.0 | Secret compiled into the public browser bundle | 4 | CLOSED |
| VULN-04 | High | 8.2 | "Login" is an unverified email; ticket access keyed on it | 4 | CLOSED |
| VULN-05 | High | 8.1 | Static shared API key baked into the nginx image | 4, 5 | CLOSED |
| VULN-06 | High | 7.5 | Auth and secrets fail **open** when unset | 3, 4 | CLOSED |
| VULN-07 | High | 8.6 | Default admin credentials on internet-reachable management planes | 1 | CLOSED |
| VULN-08 | High | 7.1 | CORS allows any origin, method, header | 4 | CLOSED |
| VULN-09 | High | 8.1 | 2 critical + 17 high known-vulnerable JS dependencies | 5 | CLOSED |
| VULN-10 | Medium | 6.5 | `HtmlSanitizer` 9.0.892 CSS-removal DoS (unauthenticated) | 5 | CLOSED |
| VULN-11 | Medium | 6.8 | Anonymous destructive endpoints guarded only by environment name | 2, 4 | CLOSED |
| VULN-12 | Medium | 5.9 | Path traversal via `domainId` in model persistence | 2 | CLOSED |
| VULN-13 | Medium | 6.3 | Committed `.vs/` IDE artifacts incl. Copilot code index + session keys | 5 | CLOSED |
| VULN-14 | Medium | 5.4 | Flat network, single ingress tunnel, no segmentation | 1 | CLOSED |
| VULN-15 | Low | 3.7 | Missing CSP / HSTS / Permissions-Policy on portal | 1, 4 | CLOSED |
| VULN-16 | Low | 3.1 | Email confirmation not required | 4 | CLOSED |
| VULN-17 | Low | 3.5 | Mutable image references: 33 compose images and Dockerfile bases resolved by tag, so the bytes could change between builds with no recorded change | 5 | CLOSED |
| VULN-18 | Low | 2.6 | Non-constant-time API key comparison | 2, 4 | CLOSED |
| VULN-19 | Medium | 5.3 | Build inputs do not match build requirements: pinned RID (arm64) and an in-image Node older than the bundler | 1, 5 | CLOSED |
| VULN-20 | High | 7.4 | Login mail never delivered: SMTP forced STARTTLS against a plain relay | 4 | CLOSED |
| VULN-21 | Medium | 6.5 | Generated demo credentials rejected by the app's own password policy (zero accounts, silent success) | 4 | CLOSED |
| VULN-22 | Low | 3.1 | Culture cookie without HttpOnly/SameSite, value taken from the query string | 4 | CLOSED |
| VULN-23 | Medium | 5.4 | Static assets served with no nosniff/CSP (nginx `add_header` does not merge) | 1, 4 | CLOSED |
| VULN-24 | Medium | 4.8 | Seven CDN scripts loaded without Subresource Integrity | 5 | CLOSED |
| VULN-25 | High | 7.4 | Container base images shipped 218 CRITICAL/HIGH advisories with published fixes never taken | 1, 5 | CLOSED (fixable 0; upstream lag + unfixable recorded) |
| VULN-26 | High | 7.5 | Python lockfile carried 97 advisories across 23 packages and was never audited | 5 | CLOSED (0 advisories) |
| VULN-27 | Medium | 5.3 | Six Dockerfiles ran as root and one floated on `:latest` | 1, 5 | CLOSED (accepted-list empty) |
| VULN-28 | Critical | 9.3 | Odoo master password left at the image default: any password posted to `/web/database/backup` took over the check and returned a full dump | 1, 2 | CLOSED |
| VULN-29 | Medium | 5.3 | Prometheus `/metrics` unauthenticated on all five back-end services, published on `0.0.0.0` | 2 | CLOSED |
| VULN-30 | Medium | 5.0 | The documented setup path could not generate credentials, so a fresh clone could not start | 1, 5 | CLOSED |
| VULN-31 | Critical | 9.1 | `/api/v1/work-containers` served full CRUD with no credentials: no `[Authorize]`, and the fallback policy was skipped in Development, which is the environment the demo runs | 1, 2, 4 | CLOSED |
| VULN-32 | Medium | 5.3 | Unfiltered exceptions returned stack traces (types, methods, file paths) to unauthenticated callers, on a stack the tunnel publishes | 1, 4 | CLOSED (exposure gated; demo default documented) |
| VULN-33 | Low | 3.1 | The functional test suite mocks `IAuthenticationService` in a way that makes authorization inert, so it could never have detected VULN-31 | 2, 4 | CLOSED (new tests avoid the mock) |
| VULN-34 | Medium | 5.9 | The agentic sidecars crash-looped on their approval store: `USER app` (VULN-27) with root-owned tmpfs mounts, so the MCP server and consumer could not open the SQLite file | 1, 4 | CLOSED |
| VULN-35 | Medium | 5.9 | Removing `guest` (VULN-07) left the agentic trio and the seeder authenticating as the deleted account: `ACCESS_REFUSED` and an aborted seed | 1, 4 | CLOSED |
| VULN-36 | Low | 3.3 | The seeder created `/app/data` as a non-root user, failed with EACCES under `set -e`, and reported a healthy seed as failed | 1, 4 | CLOSED |
| VULN-37 | Medium | 5.3 | Making the fallback policy unconditional (VULN-31) put an auth challenge in front of `/metrics`: a valid scrape token got a 302 to the login page and Prometheus lost the target. And the row that measured it was vacuous | 2, 4 | CLOSED (both) |
| VULN-38 | Low | 3.3 | A make target printed a credential value to the terminal, and so into any captured log | 4 | CLOSED |
| VULN-39 | Medium | 5.3 | The portal form's `WorkItemType` was bound and then discarded: every citoyen demande reached the back office as `DEMANDE` / “Demande générale”, whatever service was chosen | 1, 4 | CLOSED |
| VULN-40 | Low | 3.1 | The login page and the emailed link claimed the token "ne fonctionne qu'une seule fois"; the same token verified three times in a row | 4 | CLOSED (copy corrected; single-use still unimplemented and recorded as a gap) |
| VULN-41 | Medium | 5.3 | Requiring the agent key broke the staff chat page: it called the agent from the browser with no credential, and the only alternative was putting the key in the page | 3, 4 | CLOSED (server-side proxy) |
| VULN-42 | Medium | 6.5 | Every agent chat message returned 400 “Model override is not allowed”: the page always sends the selected model and the allowlist was empty | 3 | CLOSED |
| VULN-43 | Medium | 5.3 | A citizen submission could set its own priority: `Submit` bound `model.PriorityScore` and filed the ticket with it, so a crafted POST produced a demande at any priority it chose | 1, 4 | CLOSED |
| VULN-44 | Medium | 6.5 | Every rate-limit policy was decorative: `UseRateLimiter()` was registered before `UseRouting()`, so no endpoint was selected and no `[EnableRateLimiting]` attribute was ever read | 2, 4 | CLOSED |
| VULN-45 | Medium | 5.3 | The flood-prone writes had no budget even once the middleware worked: citizen submission (reachable without an account), attachment upload and ticket creation | 2, 4 | CLOSED |
| VULN-46 | High | 7.1 | Any signed-in customer could read, preview or replace attachments on another citizen's ticket, and the AI roadmap returned any project's tickets: `[Authorize]` was the only check | 4 | CLOSED |
| VULN-47 | Medium | 5.3 | Account lockout was configured (5 attempts) and switched off at both call sites (`lockoutOnFailure: false`), so password guessing had no per-account bound | 4 | CLOSED |
| VULN-48 | High | 7.1 | Uploads were unvalidated: the `SafeFileUpload` validator was applied nowhere, the anonymous portal wrote client-named files into `wwwroot/uploads/portal`, and `Preview` rendered any content type inline | 4 | CLOSED (malware scanning residual) |
| VULN-49 | Medium | 5.4 | Eight MVC `[HttpPost]` actions carried no `[ValidateAntiForgeryToken]`, so a cross-site form could act with the visitor's session | 4 | CLOSED |
| VULN-50 | Critical | 9.1 | Every agent tool call arrived as one shared key and a fixed `system` principal: any key holder read and wrote every citizen's ticket, and no subject was recorded | 3, 4 | CLOSED |
| VULN-51 | Medium | 5.3 | The sign-in page and login attempts shared one rate-limit bucket, so six reloads of the page locked sign-in out for that address | 2, 4 | CLOSED |
| VULN-52 | Medium | 4.3 | An approval recorded the name the caller sent: `X-Approver-Id` was accepted verbatim and defaulted to `api-operator`, so any key holder could attribute a decision to anyone | 3, 4 | CLOSED |
| VULN-53 | Medium | 4.3 | Successful agent tool calls left no record: nothing named the subject, the tool or the outcome, so an action could not be reconstructed after the fact (the audit override was also dead code) | 3, 4 | CLOSED |
| VULN-54 | Medium | 5.3 | 39 `[HttpPost]` actions had no budget at all: only five endpoints were limited, so every other write was floodable by simply choosing another endpoint | 2, 4 | CLOSED (proxy-address partition residual) |
| VULN-55 | High | 7.1 | An email became a ticket with no check on its sender: no SPF/DKIM/DMARC result was read, and the ticket was filed under an invented customer id, so ingestion never worked and any sender could put text in the staff queue | 4 | CLOSED |
| VULN-56 | Medium | 5.3 | The model provider defaulted to `openai`, so an unset variable sent ticket and customer text to a third party; any hosted provider could be selected with no acknowledgement and nothing was minimised on the way out | 3 | CLOSED (acknowledgement is an operator assertion) |
| VULN-57 | Medium | 5.3 | The Content Security Policy allowed `'unsafe-inline'` and `'unsafe-eval'` in `script-src`, so a stored-XSS payload in ticket prose or AI output executed anyway: the control a reviewer sees and stops looking | 4 | CLOSED (style-src keeps `'unsafe-inline'`; tracker removed, nonce verified live) |
| VULN-58 | Medium | 5.3 | Prometheus had no `rule_files`, so none of the review's recommended alerts had ever been evaluated: the detection chapter was a paragraph, and a branch that fell over would have been noticed by a person looking | 3 | CLOSED (no Alertmanager receiver; stated) |
| VULN-59 | High | 7.1 | An upload was validated by its **name** and stored with the multipart `Content-Type` the caller chose — the same field `Preview` consults when deciding inline rendering — so a text payload named `photo.png` was accepted and the type a later sink trusts was attacker-controlled | 4 | CLOSED (no antivirus signature scan) |
| VULN-60 | Medium | 5.3 | Sliding expiration renewed the staff cookie on every request, so an active session never ended and a stolen cookie stayed valid for as long as the holder kept using it: the 8 h `ExpireTimeSpan` was an idle timeout wearing a lifetime's name | 4 | CLOSED (`SameSite=Lax` and `Secure`-behind-tunnel remain, T-31) |
| VULN-61 | Low | 3.1 | The staff cookie was `SameSite=Lax`, justified in the record by the mailed magic link — a link that issues the **portal** cookie. Nothing signs staff in from another site (no external provider is registered; the login is a same-site form POST), so the cookie was being sent on cross-site top-level navigations it never needs to serve | 4 | CLOSED (the deep-link cost is stated) |
| VULN-62 | Medium | 6.5 | Both forwarded-header trust lists were cleared, and the code comment said that made `X-Forwarded-For` inert. Measured, an empty list makes the middleware trust **every** peer, so a caller chose the client address that all partitioned rate limiters key on — the brute-force and flood budgets could be evaded by adding a header | 4 | CLOSED || VULN-63 | High | 8.2 | `POST /send` on mailing-service mailed **any recipient, subject and body** with no credential, from the service's configured sender, published on `0.0.0.0:8087` — an open relay on the demo's mail path | 1, 4 | CLOSED |
| VULN-63 | High | 8.2 | `POST /send` on mailing-service mailed **any recipient, subject and body** with no credential, from the service's configured sender, published on `0.0.0.0:8087` — an open relay on the demo's mail path | 1, 4 | CLOSED |
| VULN-64 | Medium | 5.4 | Transactional email HTML was built by interpolating broker event data raw: a citizen's ticket title arrived as markup in a mail sent under the service's own verified sender. The Python composer in agentic-service escaped; the C# one did not | 3, 4 | CLOSED |
| VULN-65 | High | 7.1 | Concurrent redelivery of one resolved ticket created **two or three posted invoices**: the consumer starts a task per delivery, deduplication and creation are check-then-act, and Odoo applies no unique constraint to `ref` | 1, 4 | CLOSED |
| VULN-66 | Medium | 4.8 | The invoice pipeline's test project **had not compiled since June** — two interface members were added and the fake implementing them was never updated — so none of its tests ran and the money path had none of its own | 2, 4 | CLOSED |
| VULN-67 | Medium | 6.5 | The invoice boundary accepted any monetary value from a broker message and **posted it**: negative unit prices, €0 totals, VAT typed as a percentage, four extra zeroes, with auto-posting on by default | 3, 4 | CLOSED |
| VULN-68 | Medium | 4.3 | Retryability was decided by **matching words in an exception message that interpolates Odoo's own error text**, so a deterministic rejection containing "connection" was retried and a genuine timeout worded differently was dead-lettered | 3, 4 | CLOSED |
| VULN-69 | Medium | 5.3 | `masala-web` served **every `/assets/*.js` and `/assets/*.css` with no security header** — nginx replaces rather than merges `add_header`, and the cache location declared its own `Cache-Control`, so nosniff, X-Frame-Options and CSP were dropped for the whole static half of the site | 4, 5 | CLOSED |
| VULN-70 | Medium | 5.3 | `config-viewer.html` loaded `cdn.tailwindcss.com` — an **unpinned in-browser compiler** — plus four cdnjs resources with no `integrity`, on a site with no CSP: third-party script execution on a published page, with nothing constraining it | 2, 5 | CLOSED |
| VULN-71 | Low | 3.1 | `garamatic-web` set **no security headers at all** and published its nginx version in the `Server` header | 2, 4 | CLOSED |
| VULN-72 | High | 6.5 | Every service authenticated to RabbitMQ with **one shared credential**, so the broker was a transport rather than a boundary: any holder could publish `email.send` under the transaction-mail identity or forge `event.invoice.created` and have the ERP post an invoice | 3, 5 | CLOSED |
| VULN-73 | High | 8.2 | The portal proxied `/api/` to the gatekeeper **and injected the machine key**, making a citizen-facing web server a credential elevator: an anonymous `POST :8093/api/ingest` published any event the caller named, and mailing-service delivered `payment.received` to the address in the payload | 1, 4 | CLOSED |
| VULN-74 | Medium | 5.3 | The ingestion endpoint **republished any `event_type` it was handed** ("unknown types pass through"), so a key holder could assert `payment.received` or `invoice.created` — financial facts nothing there verifies — and mail went out under the transactional identity | 3, 4 | CLOSED |

| VULN-75 | Medium | 5.3 | The integration harness **could not start**: its `odoo` healthcheck ran `wget`, which the `odoo:17` image does not contain, and its `ticket-masala` and `gatekeeper` services were given a broker host **with no credentials**, so ingestion could never publish. `make test` reported a dependency failure, never a test result | 2, 5 | CLOSED |
| VULN-76 | Medium | 4.3 | The suite **spoke a retired auth model and tested cached images**: it authenticated with one shared key that *was* the identity (removed by AI-03), so it could not tell "the service refuses an unprivileged caller" from "the caller is underprivileged"; and `make test` built only the runner, so it exercised whatever image was cached — a 12:14 image while the fix was written at 21:01. Four configuration defects sat behind the two symptoms | 2, 5 | CLOSED |
| VULN-78 | Medium | 5.3 | The structured API error handler was **registered but never invoked**: the pipeline calls `UseExceptionHandler("/Home/Error")`, which re-executes a page that knew three exception types and always answered **HTML**. So a refused state transition ("cannot transition from Pending to Completed") reached the caller as a **500** with an error-level log, which tells a retry policy to retry forever and pages somebody for a client's mistake | 4 | CLOSED |
| VULN-79 | Low | 3.1 | The gateway mapper had **two branches and only one was corrected**: `UpstreamError` translated the upstream status, while a raw `httpx.HTTPStatusError` was answered **502 whatever the upstream said** — so an invoice request for a ticket that does not exist was reported as a gateway fault | 3, 4 | CLOSED |
| VULN-80 | Low | 3.5 | The two functional fixtures **shared one in-memory database for the whole process**, and their setup seeded it only "if the database is empty" — so when any earlier test had written to that store the seed silently did nothing, and every test still passed, because an empty list is a valid answer. The seeding itself ran through a second `BuildServiceProvider()` built mid-configuration | 2, 5 | CLOSED |
| VULN-81 | High | 8.1 | **Any customer account could act on any ticket**: the ticket API and the workflow controllers carried a bare `[Authorize]`, so a customer could read every ticket, resolve another customer's with a billable amount, approve reviews, reassign and comment; internal staff notes were also shown to customers | 4 | CLOSED |
| VULN-82 | Medium | 5.4 | **The server trusted ticket fields the customer's page hides**: owner, status, assignee and project were taken from the request, so a customer could complete a ticket, hand it to someone else or file it in another customer's project; an ordinary edit blanked the owner. Also: all project and staff names on the create page, formulas in the CSV export, and a job queue open to any login | 4 | CLOSED |
| VULN-83 | High | 7.1 | **The agent's human-approval gate could be sidestepped through its arguments**: an invoice id of `55/post?` made a €1 payment call the *post invoice* route, which always needs approval; an email grant covered the recipient but not the text; `nan` amounts skipped the threshold | 3, 4 | CLOSED |
| VULN-84 | Medium | 6.5 | **The ingestion endpoint accepted `ticket.resolved` by default**: the Odoo bridge posts an invoice for that event, so any holder of the gatekeeper key could mark a ticket resolved with a chosen amount and bypass human approval | 1, 3 | CLOSED |
| VULN-77 | Medium | 6.5 | The agent's **REST ticket routes were dead for every staff caller**: `/tickets`, `/tickets/{id}`, `/tickets/{id}/resolve` and `/customers/{email}/context` reached ticket-masala as a bare `Service` principal, which is refused with 403 and reported as `502`. AI-03 bound the delegation token on the chat, thread and approval handlers only, and the unit suite stubs the client, so nothing caught it | 3, 4 | CLOSED |

---

## VULN-01 — OpenAI API key committed in git history

**Also in history, and also owner-gated.** While committing VULN-56 the
whole-history secret scan (`gitleaks detect` over the meta-repo) surfaced two more
literals that exist **only in old commits**, not in the current tree:

| Literal | Where it survives | State today |
|---|---|---|
| `demo-api-key` | `demo/scripts/verify.sh`, `demo/showcase/index.html` (historical blobs) | removed from the tree by VULN-05; no service accepts it |
| `garamatic-agentic-secret-key` | `DEMO_REVIEW_REPORT.md` (historical blob) | removed by VULN-06; the agent fails closed without a configured key |

Neither is exploitable — both were rotated out of the configuration, so nothing
answers to them — but they are readable by anyone who clones this repository, and
they are the values VULN-05 and VULN-06 were about. `gitleaks dir` over the
current tree reports **no leaks**; only history does. They belong to the same
owner-gated rewrite as the key above, in a different repository, and are recorded
here rather than silently allowlisted: an allowlist would also hide the case where
one of them becomes live again.

**Status — open, and blocked on the owner.** Two things are in place that were
not before, and neither of them closes it:

- A **pre-commit secret scan** (`scripts/pre-commit-secret-scan.sh`, wired into
  `.pre-commit-config.yaml`, failing the commit on a hit) so this cannot recur.
  Re-verified 2026-12-13 with probes that gitleaks actually matches — a 36-char
  `ghp_…` (`github-pat`), a `glpat-…` (`gitlab-pat`) and a `sk_live_…`
  (`stripe-access-token`) each make the hook exit 1; the clean tree exits 0.
- A **narrow allowlist** (`.gitleaks.toml`) for literals that cannot be secrets:
  the generated `.env`, the untracked `.vs/` tree, two fixed test signing keys,
  the `guest:guest` verification command we now expect to *fail*, and the
  `RABBITMQ_PASSWORD` variable *reference*. Before it, the tree produced 18 hits
  and none were real; a gate that cries wolf is one people learn to skip. After
  it, 0 hits on a clean tree and 3/3 on planted ones.

  Two probe mistakes are worth keeping, because each made the gate look healthy
  when it was not. `AKIAIOSFODNN7EXAMPLE` is allowlisted by gitleaks, and my
  first `ghp_` string was 33 characters where the rule needs 36 — both "passed"
  without exercising a single rule. A synthetic value is only a test if you have
  first watched it fail on its own.
- A **history gate with two scopes** (`bin/secret-scan.sh`, wired into `just sec`
  on 2026-12-14). Before it the scan ran inside these proofs or by hand, so nothing
  failed a build: `just sec` was green while a full-history scan reported four
  hits. `range` scans the commits this branch has that `origin/main` does not and
  fails on any hit; `history` scans everything and fails on any hit that is **not**
  one of the two literals above, so a *new* secret in old commits surfaces instead
  of blending into the known ones. `--selftest` plants a synthetic key in a
  throwaway repository and fails unless the scan reports it — a gate nobody has
  watched fail is not a gate. Measured: `range` 0 of 20 commits, `history` 4 hits
  (all known), selftest reports the canary, and removing one literal from the known
  list turns `history` red on the file that carries it.
- A **non-destructive rehearsal** (`proofs/vuln_01_rewrite_plan.sh`): clones
  `ticket-masala`, runs `git filter-repo` on the clone, and proves the result —
  1 key before, 0 after, 695 commits re-hashed, 996 files still in `HEAD`. The
  real repository is untouched and no ref is pushed.

What remains is not technical: **revoke the key**, then run the printed commands
and force-push, then have every collaborator re-clone.

**CVSS** `CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:N` → **9.1**

**Evidence** `ticket-masala`, file `IT-Project2526/LocalCache.cs:6`, introduced in
commit `308e528` ("Kickoff AI integration", 2025-12-07), re-added in `24a213e`.
gitleaks rule `openai-api-key`. The file is **absent from HEAD** — the key was
removed from the working tree but never from history, so it remains readable by
anyone with clone access (`git log -p -- IT-Project2526/LocalCache.cs`).

**Impact** A billed third-party credential. Anyone who has ever cloned the repo can
extract it; if the key is still live, it is an attacker-funded LLM budget and a
possible data path into whatever the key's account can reach.

**Fix**
1. Revoke the key now — rotation is the only real remediation; history rewriting
   does not un-leak it. (Do this before the report is graded.)
2. Purge history with `git filter-repo --path IT-Project2526/LocalCache.cs --invert-paths`
   or BFG, then force-push and tell every member to re-clone.
3. Add `gitleaks git` to the pre-commit/CI gate so the next one fails the build.

**Verify** `gitleaks git --redact ticket-masala` returns 0 `openai-api-key` hits.

---

## VULN-02 — LLM agent endpoints exempt from authentication

**Status — closed.** The `/agent/` exemption is gone from `api.py`; every non-public route requires the Bearer key, and the check is constant-time. Regression tests: `security-review/proofs/test_vuln_02_06_auth.py` (parametrised over `GET /agent/threads`, `POST /agent/chat`, `POST /agent/chat/stream`, `DELETE /agent/threads/{id}`).

**CVSS** `CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:L/A:H` → **9.1**

**Evidence** `agentic-service/src/agentic_service/api.py:244` short-circuits auth for
`request.url.path.startswith("/agent/")`, which covers `POST /agent/chat` (:559),
`POST /agent/chat/stream` (:632), `GET /agent/threads` (:701),
`GET|DELETE /agent/threads/{thread_id}` (:716, :732). The CRUD routes
(`/tickets`, `/invoices`, `/emails`) *are* protected — the exemption is
deliberate, not an oversight.

**Impact** Unauthenticated LLM invocation: cost abuse against `OPENROUTER_API_KEY`,
prompt-injection into an agent that holds ticket/invoice/email tools, and read of
every conversation thread, which contains citizen ticket content (GDPR-relevant).

**Fix** Remove the `/agent/` prefix exemption; require the same Bearer key. If the
portal must call it from a browser, issue a per-session token server-side — never a
static key (see VULN-03/VULN-05).

**Verify** `curl -s -o /dev/null -w '%{http_code}' -X POST localhost:3001/agent/chat -d '{}'` → `401`.

---

## VULN-03 — Secret compiled into the public browser bundle

**Status — closed.** `DashboardPage.tsx` no longer reads a `VITE_`-prefixed secret
or sends a credential header; `portal/nginx.conf` injects `X-Portal-Secret` for
`/api/portal/` from `${PORTAL_SECRET}` at request time. On the server side
`ValidatePortalSecret` no longer returns `true` when `Portal:Secret` is unset, and
compares with `CryptographicOperations.FixedTimeEquals`. Verified by building the
portal with a canary `VITE_PORTAL_SECRET` and finding it absent from `dist/`
(`proofs/vuln_03_bundle_secret.sh`), and by `grep -c Portal-Secret dist/assets/*.js`
returning 0.

**CVSS** `CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:N` → **9.0**

**Evidence** `portal/src/pages/DashboardPage.tsx:93`
(`const PORTAL_SECRET = import.meta.env.VITE_PORTAL_SECRET ?? ''`) and `:198`
(sent as `X-Portal-Secret`). Vite inlines every `VITE_`-prefixed variable into the
client bundle at build time, so the value is readable by any visitor:

```bash
cd portal && npm run build && grep -r "X-Portal-Secret" dist/assets/
```

**Impact** The header is the only thing separating "anyone on the internet" from the
ticket-listing API. The secret is also a single shared value, so it cannot be
revoked per user and grants the same access to everyone who views source.

**Fix** Delete the variable and the header. Authenticate the portal with an
`HttpOnly; Secure; SameSite=Strict` session cookie set by the backend after a real
credential check, and authorize by the session's subject (see VULN-04).

**Verify** `grep -r PORTAL_SECRET portal/dist` → no match; dashboard call still works
with only a cookie.

---

## VULN-04 — "Login" is an unverified email; ticket access keyed on it

**Status — closed.** Identity now comes from a value the server signed. A
15-minute HMAC-SHA256 login token is mailed to the address the citizen typed
(`POST /api/portal/session/request`, rate-limited, constant answer so it cannot
enumerate citizens); `GET /api/portal/session/verify` exchanges it for an
`HttpOnly`/`SameSite=Lax`/`Secure` cookie; `GET /api/portal/tickets` takes **no
identity parameter** and reads that cookie. The SPA no longer stores an email at
all. `PortalSessionServiceTests` (15 tests) covers expiry, purpose confusion, a
tampered payload and a foreign signing key; the solution builds with 0 errors and
449 tests pass. The scorecard check asserts four properties across the controller,
the service and the SPA, so no single front-end edit can turn it green.
**Residual:** tokens are single-purpose and short-lived but not single-use — that
needs a token table and a migration (`report/report.md` §5.5).

**CVSS** `CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:N/A:N` → **8.2** (rises to 9.x combined with VULN-03)

**Evidence** `portal/src/pages/LoginPage.tsx:28` stores whatever email is typed into
`sessionStorage`; `Header.tsx:15` and `DashboardPage.tsx:167` read it back and query
tickets for that address. No password, no token, no server-side session, no proof of
mailbox control. `demo/docs/ADMIN-PASSWORDS.md` states this explicitly: *"The portal
is not a real login … There is no real authentication."*

**Impact** Anyone who knows or guesses a resident's email can enumerate that
resident's tickets — citizenship service requests, which contain names, addresses,
and descriptions of personal circumstances.

**Fix** Send a single-use, short-TTL magic link to the submitted address (or use
itsme/eID, the Belgian standard for municipal portals). Bind the session to the
verified address server-side; never trust a client-provided email.

**Verify** Two browsers, one session: submitting another user's email must not return
their tickets without a completed email round-trip.

---

## VULN-05 — Static shared API key baked into the nginx image

**Status — closed.** `portal/nginx.conf` is a runtime template (`${GATEKEEPER_API_KEY}`) copied to `/etc/nginx/templates/` with `NGINX_ENVSUBST_FILTER` scoped to that one variable; compose requires `${GATEKEEPER_API_KEY:?…}`; the hardcoded fallbacks in the seeding scripts, `verify.sh` and the showcase page were removed.

**CVSS** `CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:L/A:N` → **8.1**

**Evidence** `portal/nginx.conf` injects `proxy_set_header X-Api-Key "demo-api-key"`
on every `/api/` request, so the literal ships inside the image and in the repo.
Same literal as a fallback in `demo/seeding/scripts/seed-gatekeeper.js:12` and
`seed-ticket-masala.js:12`, and in `demo/docs/ADMIN-PASSWORDS.md`.

**Impact** The key is the only gate on the gatekeeper API for every caller (it also
bypasses the "key never leaves the server" intent of the proxy). Anyone with
`docker pull`/repo access gets full API access, and rotation requires a rebuild.

**Fix** Load the key from a runtime-injected secret (`envsubst` template, Docker
secret, or a config file mounted at deploy) and give each client its own credential.
Never bake credentials into an image layer — layers are extractable.

**Verify** `docker history --no-trunc portal-image | grep -i api-key` → nothing.

---

## VULN-06 — Auth and secrets fail open when unset

**Status — closed.** Both middlewares refuse to start when `API_KEY` is empty instead of allowing every request, and the compose fallbacks (`:-sk-llama`, `:-garamatic-agentic-secret-key`) are now `:?` requirements. Covered by `test_vuln_06_api_fails_closed_without_key` and `test_vuln_06_and_18_mcp_middleware_fails_closed_constant_time`.

**CVSS** `CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:L/A:N` → **7.5**

**Evidence**
- `agentic-service/src/agentic_service/server.py:128-130` and `api.py:248-250`:
  `if not expected: return await call_next(request)` — an empty `API_KEY` disables
  authentication entirely instead of failing closed.
- `demo/docker-compose.yml:50,52,189,199,232-233`: `OPENAI_API_KEY=${LLAMA_API_KEY:-sk-llama}`,
  `API_KEY=${AGENTIC_API_KEY:-garamatic-agentic-secret-key}` — a missing env var
  yields a *known public* default rather than a startup failure.
- `agentic-service/src/agentic_service/config.py:17-19`: API keys default to `""`.

**Impact** The most common real-world cause of breach here is exactly this: a deploy
forgets one variable and the system silently becomes open, with no error to notice.
It also means the "secure" configuration is untested — CI never exercises the
auth-enabled path.

**Fix** Fail closed: `if not expected: raise RuntimeError("API_KEY is required")` at
startup, and remove the `:-` defaults in compose (use `${VAR:?VAR is required}`).
Add a CI smoke test asserting `401` without a key.

**Verify** `docker compose up` with `AGENTIC_API_KEY` unset must abort, not start open.

---

## VULN-07 — Default admin credentials on reachable management planes

**Status — closed.** Every literal and `:-` fallback removed from `demo/docker-compose.yml`, `docker-compose.tunnel.yml` and `integration-tests/docker/docker-compose.test.yml`; `make secrets` generates random values into the gitignored `.env`; RabbitMQ runs with `RABBITMQ_DEFAULT_USER/PASS` so no `guest` account exists; Odoo rotates its built-in `admin` password on first boot; management and observability ports (5672, 15672, 8069, 3000, 8025, 1025, 9090, 3100, 3200, 4317, 4318, 8094) are bound to `127.0.0.1`; `ADMIN-PASSWORDS.md` no longer lists credentials.

**CVSS** `CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H` → **8.6** (9.8 if published beyond localhost)

**Evidence** Ports are published on all host interfaces by `demo/docker-compose.yml`:

| Service | Port(s) | Credential | Source |
|---|---|---|---|
| RabbitMQ mgmt | 5672, 15672 | `guest` / `guest` | `ADMIN-PASSWORDS.md`, `docker-compose.yml:20-23` |
| Odoo 17 | 8069 | `admin` / `admin`; DB `PASSWORD=myodoo` | `docker-compose.yml:310-311`, `integration-tests/docker/docker-compose.test.yml:112-135` |
| Grafana | 3000 | `admin` / `admin` | `ADMIN-PASSWORDS.md` |
| Mailhog | 8025 (web), 1025 (SMTP) | none — open mail capture | `docker-compose.yml:336-341` |
| llama.cpp server | 11434 | none | `docker-compose.yml:151-155` |
| Agentic MCP | 227 | none in demo | `docker-compose.yml:222-233` |

`demo/docs/ADMIN-PASSWORDS.md` publishes the full set in the repo. `grafana` and
`odoo` mount persistent volumes, so a weak password is not reset by `down -v`.

**Impact** This is the lecture's cold-chain and water-utility root-cause set verbatim:
default passwords + unpatched services + internet exposure without segmentation. Here
it is a demo stack, but `demo/docker-compose.prod.yml` reuses the same images and the
same credentials for the "production" profile, so the demo posture *is* the deploy
posture. Odoo `admin:admin` on 8069 is an ERP takeover: invoices, customers, and
business records.

**Fix** Per-service generated passwords in `.env` (never committed), bind
management ports to `127.0.0.1:` only, force RabbitMQ to disallow `guest` remotely
(`loopback_users`), pin Odoo/Grafana admin creation to an env secret, delete
`ADMIN-PASSWORDS.md` from the repo (keep a local, gitignored copy).

**Verify** `nmap -p 15672,8069,3000 <host>` from another machine → filtered;
`curl -u guest:guest localhost:15672/api/overview` → 401 from off-host.

---

## VULN-08 — CORS allows any origin, method, header

**Status — closed.** The `AllowAll` policy is now an origin allowlist read from `Cors:AllowedOrigins` (localhost defaults for development), with explicit methods and headers.

**CVSS** `CVSS:3.1/AV:N/AC:L/PR:N/UI:R/S:U/C:H/I:L/A:N` → **7.1**

**Evidence** `ticket-masala/src/TicketMasala.Web/Extensions/WebApplicationBuilderExtensions.cs:178-181`
registers policy `AllowAll` = `AllowAnyOrigin().AllowAnyMethod().AllowAnyHeader()`.

**Impact** Any website can script the API from a victim's browser. Cookie-based
.Identity sessions are not sent cross-origin with `AllowAnyOrigin` (ASP.NET Core
suppresses credentials), which caps the severity — but token/API-key callers and any
future credentialed mode are fully exposed, and responses can be read by any origin.

**Fix** Replace with an allowlist of the real front-end origins
(`https://portal.garamatic.tech`, plus localhost in dev), methods to the verbs actually
used, and headers to `Content-Type, Authorization, X-Portal-Secret` only.

**Verify** `curl -H 'Origin: https://evil.example' -I https://host/api/tickets` → no
`Access-Control-Allow-Origin: https://evil.example`.

---

## VULN-09 — Known-vulnerable JavaScript dependencies

**Status — closed, with one residual.** `npm audit fix` in both trees plus a `vite` 5 → 8 upgrade in `masala-web` (the last high, and the handlebars plugin already declares `vite ^8` as a peer). Both report zero advisories; `masala-web` still builds and its 4 tests pass, `portal` builds and lints. On the .NET side the whole EF Core family moved to 10.0.16 (all 21 references — moving only the Identity package caused `NU1605` package downgrades in four projects, which the compiler caught and reading had not), and `HtmlSanitizer` → 9.0.967. `dotnet list package --vulnerable --include-transitive` now reports one transitive advisory: **AngleSharp 0.17.1** (moderate, mXSS, GHSA-pgww-w46g-26qg), pulled in by `HtmlSanitizer`. The fix requires AngleSharp 1.5.0, a major jump the sanitizer's current release does not accept, so it is recorded as an accepted residual rather than silently ignored.

**CVSS** per-advisory; worst `CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H` → **8.1**

**Evidence** `npm audit` against committed lockfiles, scanned twice. The counts
grew between the scans for packages we had not changed, because advisories were
published in between — the argument for scanning continuously.

| Package set | Scanned | Critical | High | Moderate | Notable |
|---|---|---|---|---|---|
| `masala-web` | 2026-11-23 | **2** | 9 | 4 | `handlebars 3.0.0–4.7.9` (critical — template-injection class), `vitest 2.1.0-beta.1–4.1.10` (critical), `ws`, `vite`, `js-yaml`, `fast-uri`, `postcss`, `nanoid`, `brace-expansion`, `browserslist`, `source-map-js` |
| `portal` | 2026-11-23 | 0 | **8** | 11 | `react-router 6.0.0–7.18.1`, `vite 8.0.0–8.1.5`, `zod <4.6.6`, `postcss`, `nanoid`, `brace-expansion`, `browserslist`, `source-map-js` |
| `masala-web` | 2026-12-12 | **3** | 9 | 9 | adds `cross-spawn` (critical), which was not vulnerable in the November audit |
| `portal` | 2026-12-12 | **1** | 8 | 11 | `cross-spawn` (critical) |
| `integration-tests` | — | — | — | — | no lockfile committed → unreproducible installs |

The report's §7 quotes the 2026-12-12 scan; the earlier numbers are kept here so
the change is visible rather than silently overwritten.

Every entry reports a fix available, i.e. `npm audit fix` resolves them. `handlebars`
matters most: `masala-web` renders `.hbs` templates, so a template-injection CVE is on
the request path, not a dev-only tool.

**Impact** Depends on the advisory, but the `handlebars` and `react-router` classes
reach production request paths. Note the two critical `vitest`/`vite` entries are
build/dev-time — report them accurately rather than inflating the count.

**Fix** `npm audit fix` in both packages, commit the updated lockfiles, and add
`npm audit --audit-level=high` to CI so this table cannot silently regress. Commit a
lockfile for `integration-tests`.

**Verify** `npm audit --audit-level=high` exits 0 for `portal` and `masala-web`.

---

## VULN-10 — `HtmlSanitizer` 9.0.892 CSS-removal DoS

**Status — closed.** `HtmlSanitizer` 9.0.892 → 9.0.967 and `Microsoft.AspNetCore.Identity.EntityFrameworkCore` 10.0.7 → 10.0.16 (`GHSA-47j5-f64q-w7xc`). `bin/osv-dotnet.py` reports zero advisories for the 59 NuGet packages.

**CVSS** `CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:N/I:N/A:H` → **6.5**

**Evidence** OSV `GHSA-464h-4j8h-q5mf` (query `HtmlSanitizer` / `9.0.892` from
`ticket-masala` `*.csproj`): "An unauthenticated request can occupy one synchronous
application worker for seconds … sustaining denial of service without user
interaction." Patched in 9.0.967 / 9.1.968-beta.

**Impact** The sanitizer runs on user-submitted ticket content, which is anonymous by
design, so the DoS path is exactly the intended input path.

**Fix** Bump to ≥ 9.0.967, and cap submitted HTML size before sanitizing. Until then,
the upstream workaround is to disallow the `style` attribute.

**Verify** OSV query for `HtmlSanitizer` returns no hits for the shipped version.

---

## VULN-11 — Anonymous destructive endpoints guarded only by environment name

**Status — closed.** `[Authorize(Roles = "Admin")]` on the controller; `DeleteAllUsers` and `ResetDatabase` deleted outright; `RunSeed` is now `[HttpPost]` + `[ValidateAntiForgeryToken]` and no longer echoes exception text or stack traces. Applied without a compile — see the caveat in `report/report.md` §5.3.

**CVSS** `CVSS:3.1/AV:N/AC:L/PR:L/UI:N/S:U/C:N/I:H/A:H` → **6.8**

**Evidence** `ticket-masala/src/TicketMasala.Web/Controllers/SeedController.cs`
— no `[Authorize]`; actions `RunSeed` (:34), `DeleteAllUsers` (:55),
`ResetDatabase` (:82), `Debug` (:116), `Index` (:138) are all `[HttpGet]` and each
guarded *only* by `if (!_env.IsDevelopment()) return NotFound();`.
`demo/docker-compose.prod.yml` does not set `ASPNETCORE_ENVIRONMENT`, so correctness
depends on the Dockerfile/base-image default staying `Production`.

**Impact** `GET /Seed/DeleteAllUsers` and `GET /Seed/ResetDatabase` destroy data, and
they are `GET`s, so a prefetch, a crawler, or an `<img src>` can trigger them once the
environment guard is wrong. One mis-set variable turns a demo helper into remote data
destruction — and the guard is a *name*, not a capability check.

**Fix** Delete `DeleteAllUsers`/`ResetDatabase` from the deployed image (move seeding
to a CLI/migration), require `[Authorize(Roles="Admin")]`, and use `POST` with an
anti-forgery token if they must stay. Add a startup assertion that
`ASPNETCORE_ENVIRONMENT=Production` in the prod compose profile.

**Verify** With `ASPNETCORE_ENVIRONMENT=Development`, an unauthenticated
`GET /Seed/DeleteAllUsers` still returns 401/403 after the fix.

---

## VULN-12 — Path traversal via `domainId` in model persistence

**Status — closed.** `ModelPersistenceService` validates `domainId` and `modelName` against `^[a-zA-Z0-9_-]+$` and asserts the resolved path stays under the models root. Applied without a compile — see `report/report.md` §5.3.

**CVSS** `CVSS:3.1/AV:N/AC:L/PR:L/UI:N/S:U/C:L/I:H/A:N` → **5.9**

**Evidence** `ticket-masala/src/TicketMasala.Web/Engine/GERDA/Persistence/ModelPersistenceService.cs:100`
and `:140` — semgrep `unsafe-path-combine`: `domainId` reaches `Path.Combine` without
validation, so `../` sequences traverse out of the models directory. Reachability
depends on whether a controller passes user input as `domainId` (worth confirming in
the review; current callers appear tenant-scoped).

**Impact** Write-outside-intended-directory (config or model poisoning) and potential
read of adjacent files, if a tenant/domain identifier is attacker-controlled.

**Fix** Validate `domainId` against `^[A-Za-z0-9_-]{1,64}$`, resolve the final path,
and assert `Path.GetFullPath(result).StartsWith(allowedRoot + Path.DirectorySeparatorChar)`.

**Verify** A request with `domainId=..%2f..%2fetc` returns 400 and writes nothing.

---

## VULN-13 — Committed `.vs/` IDE artifacts

**Status — closed (index).** `git rm -r --cached .vs` untracks all 19 artefacts; `.gitignore` already excluded `.vs`. The blobs remain in earlier commits until history is rewritten.

**CVSS** `CVSS:3.1/AV:N/AC:L/PR:L/UI:N/S:U/C:H/I:N/A:N` → **6.3**

**Evidence** 19 tracked files under `ticket-masala/.vs/`, including
`.vs/IT-Project2526/CopilotIndices/18.5.39194.52559/CodeChunks.db` (embedded source
chunks and Copilot context), `config/applicationhost.config` (two `sessionKey`
values flagged by gitleaks at HEAD, lines 127-128), `v18/.suo`,
`FileContentIndex/*.vsidx`, and `DocumentLayout.json`. `.gitignore` does not exclude
`.vs/`.

**Impact** A local-only ASP.NET session key and an index of source content are
published; the code index also drags IDE-derived content into the repo where nobody
reviews it. Session keys can matter if reused across environments.

**Fix** `git rm -r --cached .vs && echo '.vs/' >> .gitignore`, rotate anything in
`applicationhost.config`, and add a `git check-ignore`-based pre-commit guard for
IDE/temp artifacts.

**Verify** `git ls-tree -r HEAD --name-only | grep -c '^\.vs/'` → 0.

---

## VULN-14 — Flat network, single ingress, no segmentation

**Status — closed.** Three networks replace the single bridge: `garamatic_edge` (published front ends), `garamatic_app` (services and broker), `garamatic_data` (`odoo`, `odoo-db`). The tunnel joins edge + app and never data. Verified structurally by `security-review/proofs/scorecard.sh` and `docker compose config`.

**CVSS** `CVSS:3.1/AV:N/AC:H/PR:L/UI:N/S:C/C:H/I:L/A:L` → **5.4**

**Evidence** `demo/docker-compose.yml` attaches every service to one default network;
`docker-compose.tunnel.yml` publishes the whole stack through a single Cloudflare
tunnel with `--no-autoupdate`, and no per-service ingress policy is committed.
There is no IDMZ equivalent between the citizen-facing edge (`portal`, `nginx`) and
the back office (`ticket-masala`, Odoo, RabbitMQ, Grafana).

**Impact** The lecture's convergence argument in miniature: one foothold in the edge
container reaches RabbitMQ, the ERP, and the LLM agent over an unsegmented bridge.
Combined with VULN-07 (default creds), a single portal compromise is a full-stack
compromise.

**Fix** Define three compose networks — `edge` (portal↔gatekeeper only),
`app` (services↔RabbitMQ), `data` (DB/ERP, no published ports). Publish only the
portal; restrict tunnel ingress to explicit hostnames with per-route auth. That is
the Purdue/IDMZ pattern expressed in compose.

**Verify** `docker network inspect` shows the portal container on `edge` only;
`docker exec portal wget -qO- ticket-masala:8080` fails.

---

## VULN-15 — Missing CSP / HSTS / Permissions-Policy

**Status — closed.** `portal/nginx.conf` now sends `Content-Security-Policy` (allowing only `self`, the Google Fonts stylesheet/host actually used by `index.html`, and `data:`/`blob:` images), `Permissions-Policy` and `Strict-Transport-Security`.

**CVSS** `CVSS:3.1/AV:N/AC:H/PR:N/UI:R/S:U/C:L/I:L/A:N` → **3.7**

**Evidence** `portal/nginx.conf` sets `X-Frame-Options`, `X-Content-Type-Options`,
`Referrer-Policy`, but no `Content-Security-Policy`, no
`Strict-Transport-Security`, no `Permissions-Policy`. TLS terminates at the
Cloudflare tunnel, so HSTS must be set at the edge *and* can be set here harmlessly
for direct access.

**Impact** No defence-in-depth against script injection or clickjacking chains beyond
XFO; a citizen portal handling personal data benefits from a nonce-based CSP.

**Fix** Add
`Content-Security-Policy: default-src 'self'; script-src 'self' 'nonce-<per-request>'; object-src 'none'; base-uri 'none'; frame-ancestors 'none'`
(vite build supports SRI/nonce wiring), plus `Strict-Transport-Security: max-age=31536000; includeSubDomains`
and `Permissions-Policy: geolocation=(), camera=(), microphone=()`.

**Verify** `curl -sI https://portal-host/ | grep -i content-security-policy`.

---

## VULN-16 — Email confirmation not required

**Status — closed on 2026-12-24, after being recorded closed too early.** The first fix set
`RequireConfirmedEmail`, but `Register.cshtml.cs` tests `RequireConfirmedAccount` before it
signs a new account in, so a stranger still got a session without confirming anything
(measured: register `302` with a session cookie, then `GET /api/tickets` `200`). The
confirmation page also printed the confirmation link itself, for any address. Now
`RequireConfirmedAccount` is set, the page no longer prints the link or reveals which
addresses exist, and self-registration is **off** unless `Registration:Enabled` is true,
because no `IEmailSender` is registered to deliver a confirmation. Switch both on together.
Proof: `SelfRegistrationTests`; the scorecard row now checks each of these.

*Original note:* `options.SignIn.RequireConfirmedEmail = true`. Applied without a compile — see `report/report.md` §5.3. The seeder must therefore mark seeded accounts confirmed, which the follow-up list records.

**CVSS** `CVSS:3.1/AV:N/AC:H/PR:N/UI:N/S:U/C:L/I:N/A:N` → **3.1**

**Evidence** `ticket-masala/src/TicketMasala.Web/Extensions/WebApplicationBuilderExtensions.cs:69`
sets `options.SignIn.RequireConfirmedEmail = false` while
`options.User.RequireUniqueEmail = true`.

**Impact** An account can be created on an address the registrant does not control;
combined with notification mail (SendGrid) this is an impersonation and mail-relay
vector inside the municipal domain.

**Fix** Set `RequireConfirmedEmail = true` for any non-demo environment; keep the
demo relaxation behind the same environment switch as `SeedController`.

**Verify** Registering an account yields a "confirm your address" state before any
ticket access.

---

## VULN-17 — Mutable image tags and branch-tracking submodule

**Status — closed.** The four `:latest` references were pinned first; the rest was
still open and the scorecard said otherwise, which is the more useful part of this
entry. The row grepped for the string `:latest`. That string reached zero while
**33 references still moved**: `nginx:alpine`, `odoo:17.0`,
`rabbitmq:3-management-alpine`, `postgres:15-alpine`, and every
`FROM mcr.microsoft.com/dotnet/sdk:10.0` in nine Dockerfiles. A version-shaped tag
is not a fixed image, so the row reported CLOSED for a property it never measured
— the same shape as VULN-37, AI-07 and VULN-56.

Every compose image and every Dockerfile base is now pinned to its **index**
digest (`name:tag@sha256:…`), 33 references across 11 files. The index, not a
per-platform manifest, so the ARM/x64 work (VULN-19) still holds: one digest
covers every architecture. `bin/pin-images.py` does the resolution and
`--check` is the offline gate, wired into `just sec` and scored by the row.
`.gitmodules` carries no `branch =` entry, so each submodule already resolves to
the committed SHA rather than a moving branch head — that half of the original
finding had been fixed without the record being updated.

**CVSS** `CVSS:3.1/AV:N/AC:H/PR:N/UI:R/S:U/C:L/I:H/A:L` → **3.5**

**Evidence** `demo/docker-compose.yml` uses `mailhog/mailhog:latest`,
`nginx:alpine`, `nginx:1.27-alpine`; `docker-compose.tunnel.yml` uses
`cloudflare/cloudflared:latest` with `--no-autoupdate` (so the tag can move while the
container never updates). Base images in `portal/Dockerfile` (`node:22-alpine`,
`nginx:1.27-alpine`) are tag-pinned, not digest-pinned. `git submodule status` shows
`agentic-service` on `heads/main` rather than a fixed SHA; `mailing-service` is
detached at `41e4498`.

**Impact** The same tag can resolve to different bytes on different days — builds are
not reproducible, and a compromised upstream tag reaches production on the next
rebuild with no review step. The `latest` + `--no-autoupdate` pair means nobody
receives security patches either.

**Fix** Digest-pin every image (`image@sha256:…`, `FROM node:22-alpine@sha256:…`),
replace `latest` with a specific version, drop `--no-autoupdate` in favour of
scheduled updates, and pin `agentic-service` to a commit SHA in `.gitmodules` usage.
Generate an SBOM (`syft`) per build and diff it in CI.

**Verify** `python3 bin/pin-images.py --check` → `ok: every image reference is
pinned to a digest`; `just pin-images-check` runs it, and the scorecard row
delegates to it so the two cannot disagree. Mutations: unpinning one compose image
and unpinning one Dockerfile base each flip VULN-17 to OPEN, naming the file and
the reference. A pinned reference still resolves — `docker compose build portal`
with a digest-pinned `FROM`, and `docker pull mailhog@sha256:…`, both succeed.

---

## VULN-18 — Non-constant-time API key comparison

**Status — closed.** `hmac.compare_digest` in both middlewares, asserted by the MCP regression test.

**CVSS** `CVSS:3.1/AV:N/AC:H/PR:N/UI:N/S:U/C:L/I:N/A:N` → **2.6**

**Evidence** `agentic-service/src/agentic_service/server.py:133` and `api.py:254` both
compare with `if token != expected:` — early-exit string comparison.

**Impact** Theoretical timing oracle on the shared secret. Low practical risk over a
network for a 32-byte key, but it is a one-line fix and belongs in a code-review
chapter rather than being ignored.

**Fix** `hmac.compare_digest(token, expected)` in both places.

**Verify** Static check: grep for `!= expected` returns nothing.

---

## Cross-cutting: what the codebase does well

Keep these visible in the report so the review reads as balanced:

- Parameterized FTS5 SQL (`EfCoreKnowledgeSnippetRepository.cs:49`).
- Deliberate Identity password policy + lockout (`WebApplicationBuilderExtensions.cs:59-68`).
- Non-root, chiseled runtime image (`ticket-masala/Dockerfile:91`).
- Clean `portal/.env.production`, `X-Api-Key` never sent to the browser.
- 25 `[Authorize]`-decorated controllers; `[AllowAnonymous]` confined to Identity pages.
- Existing nginx security headers.
- Zero leaked secrets in six of seven repositories' full histories.

---

## VULN-19 — Build inputs that contradict the image (found by running)

**Status — closed.** Two conditions, both found only by building and running:

1. portable publish (no RuntimeIdentifier) in all four .NET Dockerfiles;
2. `masala-web`'s builder image moved from `node:18-alpine` to `node:22-alpine`,
   because the bundler the SCA fix installed requires Node >= 20.

**CVSS** `CVSS:3.1/AV:L/AC:H/PR:N/UI:N/S:U/C:N/I:N/A:H` → **5.3** (availability,
local precondition). Not a confidentiality issue, which is exactly why no static
tool flagged it: the code is correct, the *build* is wrong.

**Evidence** `ticket-masala/Dockerfile`, `ticket-masala/src/GatekeeperApi/Dockerfile`,
`mailing-service/Dockerfile` and `odoo-integration/Dockerfile` all hardcoded
`dotnet publish … -r linux-x64` while their base images are multi-arch. On an
arm64 host the container starts and dies immediately:

```
Unhandled exception. System.IO.FileLoadException: Could not load file or assembly
'/app/TicketMasala.Web.dll'. The assembly architecture is not compatible with the
current process architecture.
```

Reproduced on 2026-12-13 with `docker compose up`: `ticket-masala` went
`unhealthy`, then `gatekeeper-api`, and the portal never started because its
dependency never became healthy. The PE header of the shipped DLL was
`machine=0x8664 (x86-64)` inside an arm64 image.

**Second condition — the bundler outgrew the image.** Fixing VULN-09 raised
`masala-web` to `vite 8`; its builder image was still `node:18-alpine`, and
rolldown imports `styleText` from `node:util`, which Node 18 does not export:

```
> vite build && node scripts/postbuild.js
file:///app/node_modules/rolldown/dist/shared/validator-o1ADNlww.mjs:1
import { styleText as styleText1 } from "node:util";
SyntaxError: The requested module 'node:util' does not provide an export named 'styleText'
Node.js v18.20.8
ERROR: process "/bin/sh -c npm run build" did not complete successfully: exit code: 1
```

`npm run build` passed on the development machine (Node 24) and failed in the
image, which is the same class of defect as the pinned RID: the build input does
not match the build requirement, and nothing in the source reveals it.

**Impact** On Apple Silicon — the default machine for most of the team — the demo
is unrunnable, so `make up`, the demo video and any runtime testing all fail. It
also makes the image architecture depend on the build host rather than on the
target, which is a supply-chain determinism problem in miniature (VULN-17).

**Fix** Publish portable: `dotnet restore`/`dotnet publish` without `-r`. The
assemblies become IL-only and run on any architecture. An `ARG TARGETARCH`
substitution was tried first and did **not** work here: this builder does not set
`TARGETARCH`, so the default re-created the same bug (verified: rebuilt image was
still `machine=0x8664`).

**Verify** `docker compose up -d ticket-masala` reaches `healthy`; the DLL is
portable rather than x64-only; `docker compose build masala-web` succeeds. The
scorecard asserts both conditions and was mutation-tested by reverting each one.

---

## VULN-20 — Portal login mail never delivered (SMTP forced STARTTLS)

**Status — closed.** `Email:SmtpSecurity` is now configurable, default `Auto`.

**CVSS** `CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:N/I:N/A:H` → **7.4** for the
affected function: the login flow cannot complete for any user.

**Evidence** `ticket-masala/src/TicketMasala.Web/Engine/Core/EmailService.cs:76`
called `client.ConnectAsync(smtpHost, smtpPort, SecureSocketOptions.StartTls, …)`.
The compose stack points SMTP at Mailhog (`Email__SmtpHost=mailhog`,
`Email__SmtpPort=1025`), which speaks plain SMTP:

```
Failed to send email to e2e.citizen@example.be
System.NotSupportedException: The SMTP server does not support the STARTTLS extension.
   at MailKit.Net.Smtp.SmtpClient.PostConnectAsync(...)
   at TicketMasala.Web.Engine.Core.EmailService.SendEmailAsync(...)
```

The exception is caught and logged (`// Don't throw - email failures should not
break the application flow`), so the endpoint still answers `202 Accepted`, the
API looks healthy, and **no mail is ever sent**. Every notification message in the
stack shares this path, not just the login link.

**Impact** VULN-04's fix — a magic link — was non-functional in the demo
environment: the user asks for a link, is told to check their inbox, and nothing
arrives. The failure is silent by design, so neither the UI nor the health check
notices. This is the classic "fix verified by unit test, broken in the stack"
case, and it is why the runtime run mattered more than another review pass.

**Fix** Read `Email:SmtpSecurity` and default to `SecureSocketOptions.Auto`, which
negotiates STARTTLS when the server advertises it and falls back to plaintext
otherwise. Production relays still get STARTTLS; Mailhog works.

**Verify** Request a link, then read Mailhog at `:8025/api/v2/messages` — the
message must be present (confirmed 2026-12-13).

---

## VULN-07 regression — broker credentials dropped with the default password

Closed correctly in the static sense, then broken at runtime, then fixed. Recorded
because the *instrument* was at fault, not the code:

Removing `guest:guest` also removed the credentials the two .NET consumers were
relying on. `RabbitMqPublisher` falls back to `guest` when
`RabbitMQ:UserName`/`Password` are absent (`RabbitMqPublisher.cs:86-87`), so
`ticket-masala` and `gatekeeper-api` authenticated with a user that no longer
existed:

```
fail: RabbitMqConnector.RabbitMqPublisher[0]
      Failed to initialize RabbitMQ publisher (host: rabbitmq:5672)
      ---> RabbitMQ.Client.Exceptions.AuthenticationFailureException:
           ACCESS_REFUSED - Login was refused using authentication mechanism PLAIN.
```

Outbox messages piled up with `RetryCount` incrementing on a 3-attempt schedule.
The VULN-07 scorecard check only grepped for *literal* credentials, so it reported
CLOSED while the messaging layer was dead. The check now also asserts that every
service declaring `RabbitMQ__HostName` also declares `RabbitMQ__UserName` and
`RabbitMQ__Password` — a structural property, not a string.

---

## VULN-21 — Generated demo credentials rejected by the application's own policy

**CVSS** `CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:N/I:N/A:H` → **6.5**

**Evidence** `make secrets` wrote `MASALA_SEEDED_*_PASSWORD=$(openssl rand -hex 16)`.
A hex string is `[0-9a-f]`: no uppercase letter, no non-alphanumeric character. The
Identity policy this project enforces (`WebApplicationBuilderExtensions.cs:59-63`)
requires both, so `UserManager.CreateAsync` rejected **every** seeded user:

```
fail: TicketMasala.Web.Data.Seeding.UserSeedStrategy[0]
      Failed to create Admin user gustave@desgoffe.gov: Passwords must have at
      least one non alphanumeric character., Passwords must have at least one
      uppercase ('A'-'Z').
```

while the seeder still logged `Users and employees seeded successfully`. The stack
came up with **zero accounts** and answered "Invalid login attempt" to everything.
Found by trying to log in — not by reading, and not by any of the six check classes
that had already passed on this tree.

**Impact** A demo that looks seeded and cannot be entered. Worse, the failure was
silent: the informative line is logged per user, above a summary that contradicts
it. It also means the seeded-role path (`RequireConfirmedEmail`, lockout, policy)
was never exercised by anyone before submission.

**Fix** `scripts/seeded-password.sh` generates against the enforced policy rather
than a generic strength rule: 20 random base64url characters plus `A9!z`, so
upper, lower, digit and symbol are guaranteed. `UserSeedStrategy` counts successes
and throws when it created none while rejections exist, naming the policy.

**Verify** `curl -s http://127.0.0.1:8100/... ` — on a fresh volume: 3 admins
created, 0 failures, login returns **302**. Scorecard VULN-21 runs the generator
and asserts all four classes, and greps for the fail-loud path.

---

## VULN-22 — Culture cookie without HttpOnly/SameSite

**CVSS** `CVSS:3.1/AV:N/AC:H/PR:N/UI:R/S:U/C:L/I:N/A:N` → **3.1**

**Evidence** ZAP baseline against `ticket-masala:8080`: `10010 Cookie No HttpOnly
Flag` and `10054 Cookie without SameSite Attribute`, both on
`/Culture/SetCulture`. The action stored the `culture` query value verbatim with
`new CookieOptions { Expires = … }` and nothing else.

**Impact** A site-wide cookie readable from script, written from an
attacker-supplied parameter: any XSS gains locale poisoning, and a crafted link can
set a locale the app does not support.

**Fix** `CultureController` allowlists `en`/`nl`/`fr` (accepting `fr-BE` style
tags), ignores anything else, and sets `HttpOnly`, `SameSite=Lax` and `Secure` on
HTTPS.

**Verify** `curl -D- 'http://127.0.0.1:8085/Culture/SetCulture?culture=fr&returnUrl=%2F' | grep -i set-cookie`
→ `httponly; samesite=lax`; `culture=zz` sets no cookie.

---

## VULN-23 — Static assets served without security headers

**CVSS** `CVSS:3.1/AV:N/AC:L/PR:N/UI:R/S:U/C:L/I:L/A:N` → **5.4**

**Evidence** nginx does not merge `add_header`: a `location` that declares any of
its own discards everything inherited from `server`. The portal's asset `location`
declared `Cache-Control`, so:

```
$ curl -D- http://127.0.0.1:8093/assets/index-*.js | grep -iE 'nosniff|content-security|x-frame'
Cache-Control: public, immutable      # …and nothing else
```

Every JS and CSS response shipped with no `X-Content-Type-Options`, no CSP and no
`X-Frame-Options`. My earlier header sweep measured `/` only and reported the
headers present — measuring the entry point is not measuring the surface.

**Impact** MIME sniffing on a script response is the standard step in a
content-type confusion attack, and a direct asset fetch bypasses the page CSP
entirely.

**Fix** The asset `location` repeats the full header set, with a comment naming the
nginx rule so nobody "tidies" the duplication away.

**Verify** `curl -D- http://127.0.0.1:8093/assets/<any>.js` → nosniff, CSP, XFO,
COOP and CORP all present. Scorecard VULN-23 asserts both `add_header` blocks exist.

---

## VULN-24 — CDN scripts loaded without Subresource Integrity

**CVSS** `CVSS:3.1/AV:N/AC:H/PR:N/UI:R/S:U/C:L/I:L/A:N` → **4.8**

**Evidence** ZAP `90003 Sub Resource Integrity Attribute Missing` ×5 and
`10017 Cross-Domain JavaScript Source File Inclusion` ×5. Seven resources from four
origins (code.jquery.com, cdn.jsdelivr.net, cdnjs.cloudflare.com, unpkg.com); only
the htmx tag carried `integrity`.

**Impact** A hijacked CDN serves arbitrary JavaScript into a staff session — the
supply-chain failure mode of this course, sitting on the ERP's request path rather
than in a dependency file where SCA would see it.

**Fix** SHA-384 for all seven, computed from byte-identical fetches and
cross-checked against the vendors' published values (Bootstrap, jQuery). Verifying
User-Agent invariance first is not optional: a hash from a different build than the
browser receives blocks the asset with no visible error in the HTML.

**The trap worth recording:** the attributes were correct in source and absent in
the response. WebOptimizer's tag helpers rebuild `<link>`/`<script>` from a fixed
attribute list, so `integrity` and `crossorigin` were silently dropped. The tags are
now emitted through `Html.Raw`, with a comment explaining why they must stay that
way. I proved it by `curl` on a page that uses `_Layout` — `/Home/Demo`, since the
Identity login page sets `Layout = null` and my first check measured that page and
reported 0.

**Verify** `curl -s http://127.0.0.1:8085/Home/Demo | grep -c 'integrity="sha384-'` → 5.

---

## VULN-25 — Container base images carried fixable advisories

**CVSS** `CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:N/A:N` → **7.4**

**Evidence** `trivy image` (0.77, via `nixpkgs`) over the seven images in the demo
stack, CRITICAL/HIGH only, 2026-12-13:

| Image | Base | Findings |
|---|---|---|
| `portal` | alpine 3.21.3 | 80 |
| `masala-web` | alpine 3.21.3 | 80 |
| `agentic-service` | debian 13.8 slim | 56 |
| four .NET services | ubuntu 24.04 chiselled | 1 each |

**All 218 had a fixed version published.** Not one came from this repository's
source: the portal's set was `libexpat` 13, `libxml2` 13, `libssl3` 9,
`libcrypto3` 9, `libpng` 6, `curl` 5 — the base image simply never took the
updates. Two of the three CRITICALs were `libssl3`/`libcrypto3`.

**Why no earlier scan found it.** `npm audit` and the OSV query read *declared*
dependencies. Distribution packages inside an image are invisible to both, and the
earlier DAST passes looked at HTTP behaviour, not at what was installed. The tools
were also absent from the analysis host; `nix run nixpkgs#trivy` removed that
excuse.

**Fix** `apk upgrade --no-cache` in the nginx stages of `portal` and `masala-web`,
`apt-get update && apt-get upgrade` in the final stage of `agentic-service`. Both
Alpine images go **80 → 0**; agentic goes 56 → 47, and those 47 are `util-linux`
advisories for which Debian publishes **no fix** (measured: `bookworm` is worse at
87). The four .NET images keep `CVE-2026-136270` in `libc6`, because their
chiselled base has no package manager and the newest published base still ships the
vulnerable version — recorded in `security-review/sca/accepted.tsv` with that
reason, not silently ignored.

**Verify** `just sca-images` → 0 fixable, with `accepted` and `unfixable` columns
shown separately. The gate's classification was mutation-tested: deleting the
accepted entry flips the exit code to 1 and names the finding.

---

## VULN-26 — Python lockfile carried 97 advisories and was never audited

**CVSS** `CVSS:3.1/AV:N/AC:H/PR:N/UI:N/S:U/C:H/I:H/A:N` → **7.5**

**Evidence** `agentic-service/uv.lock` pinned the tree but nothing read it:
`npm audit` covers Node, `bin/osv-dotnet.py` covers NuGet, `trivy image` covers
what ends up in a layer — no gate looked at the Python dependency graph.
`pip-audit -r` against the exported lock reported **97 advisories in 23 packages**,
including `starlette`, `mcp`, `pyjwt`, `cryptography` and `python-multipart`. Every
one had a published fix.

**Impact** The service terminates HTTP, parses multipart uploads, verifies JWTs and
performs cryptography. Advisories in those four areas are the request path, not
tooling: this is the dependency class that `pip-audit` exists for, absent from the
chain.

**Fix** Lock upgraded. One instructive failure on the way: the newest `mcp` is a
**major** bump that removed the `completion()` API the server calls, so the suite
failed at collection. We took the newest **1.x** that carries the fixes instead of
pinning a broken major. Result: 23 packages / 97 advisories → **0**, with 263 tests
passing.

**Verify** `just sca-python` exports the lock with `uv export` and audits that —
from the lock, not a live venv, so CI needs no resolved environment. Mutation-tested:
restoring the previous lockfile makes it exit 1 again.

---

## VULN-27 — Images ran as root and one tag floated

**CVSS** `CVSS:3.1/AV:N/AC:H/PR:L/UI:N/S:U/C:L/I:L/A:L` → **5.3**

**Evidence** `trivy config` over the ten Dockerfiles (via nixpkgs, `just sca-iac`):
**DS-0002** on six of them — no `USER` instruction, so the container process is
root — and **DS-0001** on one `:latest` reference. The portal and masala-web served
the citizen UI; the test-runner executed the integration suite.

**Impact** A root process in a container that is reached through a published port
turns any code-execution bug into a container-level foothold rather than a
single-service compromise, and `:latest` means two builds of the same commit can
differ. Neither is visible from the application source, which is why six review
passes missed them.

**Fix** `nginx-unprivileged` bases with `USER 101` for the two front ends (the .NET
images already used `USER 1654`), `USER node` plus `NODE_PATH` for the test-runner,
and every tag pinned. The Makefile hands the runner's two writable bind mounts to
its uid, because virtiofs/colima presents them root-owned.

**One caveat stated rather than buried.** The runner's contract validator resolves
`ajv` from `/integration-contracts`, which is why the script used to `npm install`
into that checkout at run time — mutating a git submodule during a test run. With
`NODE_PATH=/runner/node_modules` the dependencies come from the image, so the
contracts mount is now **read-only**.

**Verify** `just sca-iac` → exit 0, accepted-list empty. Mutation-tested both ways:
deleting `USER node` returns `DS-0002 … OPEN` / exit 1, and floating a tag returns
`DS-0001 … OPEN` / exit 1.

---

## VULN-28 — Odoo master password left at the image default (unauthenticated dump)

**CVSS** `CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:N` → **9.3**
(`AV:A` and the loopback-only port binding would take it to ~7.1; the binding is
the only thing that lowers it today, and it lowers it for the *host*, not for any
process already on it.)

**Found by** nuclei (`odoo-unprotected-database`), then read out of Odoo's own
source and reproduced end to end.

**Evidence.** `demo/docker-compose.yml` sets `HOST`, `USER`, `PASSWORD` and
`DATABASE` for the Odoo service but never `admin_passwd`, and the stock
`odoo:17.0` config ships it commented:

```
$ docker exec garamatic_demo_odoo grep admin_passwd /etc/odoo/odoo.conf
; admin_passwd = admin
```

With the master password still at that default, Odoo's unauthenticated database
controllers
(`odoo/addons/web/controllers/database.py`, routes `auth="none", csrf=False`)
do this before checking anything:

```python
insecure = odoo.tools.config.verify_admin_password('admin')   # True while default
if insecure and master_pwd:
    dispatch_rpc('db', 'change_admin_password', ["admin", master_pwd])
odoo.service.db.check_super(master_pwd)                        # now passes
```

The caller's value is **installed as the master password and then verified against
itself**. So any non-empty password succeeds, once per instance — and the attacker
picks the master password the operator is left with.

Measured against a throwaway `odoo:17.0` on the demo network, first request only:

```
$ curl -X POST http://127.0.0.1:18070/web/database/backup \
       -d 'master_pwd=arbitrary-9137&name=odoo&backup_format=zip'
http=200 type=application/octet-stream size=1143604
  RESULT: FULL DATABASE DUMP RETURNED
  zip members: ['dump.sql', 'manifest.json'] | dump.sql bytes: 9579336
```

`/web/database/drop`, `/restore` and `/duplicate` sit behind the same check, so the
same request authorises deleting the ERP database. `/web/database/list` also
answered unauthenticated: `{"result": ["odoo"]}`.

**Impact.** This is the lecture's Odoo database-manager case study
(CVE-2026-25137) reproduced in our own stack: an ERP holding customer, invoice and
payment records, dumpable and droppable by an unauthenticated POST, because a
configuration default was never overridden. The port is bound to `127.0.0.1` (the
VULN-07 fix), which keeps it off the LAN — but the demo's own documentation tells
operators to reach it on that port, and `odoo-integration/docs/odoo-automation.md`
recommends the literal `admin_passwd = admin`.

**Fix.** `scripts/odoo-init.sh` now requires `ODOO_MASTER_PASSWORD` and writes it
into `/etc/odoo/odoo.conf` before Odoo starts, appends `list_db = False` and
`dbfilter = ^odoo$`; compose passes
`ODOO_MASTER_PASSWORD=${ODOO_MASTER_PASSWORD:?…}` and `make secrets` generates it.
Database dumps become an operator task (`pg_dump`), not a web endpoint.

**Verify** (live, after the fix)

```
$ curl -X POST .../web/database/backup -d 'master_pwd=arbitrary-9137&name=odoo&backup_format=zip'
  blocked                       # no ZIP; AccessDenied page
$ curl .../web/database/list
  {"error": {"name": "odoo.exceptions.AccessDenied"}}
$ nix run nixpkgs#nuclei -- -u http://127.0.0.1:8069 -severity critical,high,medium
  0 findings                    # was: CRITICAL odoo-unprotected-database
```

Regression guard: `scorecard.sh` VULN-28 asserts that compose passes
`ODOO_MASTER_PASSWORD` **and** that `odoo-init.sh` pins `admin_passwd` and sets
`list_db = False`. Mutation-tested by deleting each in turn.

**Incident, stated plainly.** While probing this I sent
`master_pwd=definitely-wrong` to the *running demo* container. Because of the
behaviour above, that rotated the demo's master password to a guessable string
(and rewrote `odoo.conf` at 13:48). It has been rotated to the generated
`ODOO_MASTER_PASSWORD`; no data was read out or destroyed beyond the dumps used as
evidence (synthetic demo data, deleted). The lesson is the finding: probing an
unauthenticated endpoint that *changes state* is not read-only, and I should have
proven it on the throwaway container first.

---

## VULN-29 — Prometheus `/metrics` unauthenticated on every back-end service

**CVSS** `CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:L/I:N/A:N` → **5.3** — **fixed**

**Evidence.** nuclei `prometheus-metrics` (Medium) matched five endpoints, all
published on `0.0.0.0` by `demo/docker-compose.yml`:

```
localhost:3001  agentic-service
localhost:8085  ticket-masala
localhost:8086  gatekeeper-api
localhost:8087  mailing-service
localhost:8089  odoo-integration
```

Each returns counters, latency histograms, process memory, thread and connection
counts, and internal service names. No ticket content, credentials or PII. The
agentic-service check (DAST-01) already records the same class and the same
weakness in my own mitigation: an RFC1918 peer test is meaningless behind Docker
NAT, where every published-port request arrives from the bridge gateway.

**Fixed.** `/metrics` now requires `Authorization: Bearer $METRICS_TOKEN` in all
five services (constant-time compare), Prometheus carries the credential per job
via `credentials_file: /etc/prometheus/metrics_token` (mounted read-only, written
by `make secrets`), and the token never enters an image layer.

Verified against the running stack rather than by reading the code:

```
port 3001/8085/8086/8087/8089   no-token=401   token=200   wrong=401
prometheus /api/v1/targets      agentic, gatekeeper, mailing, odoo-integration,
                                ticket-masala: up
```

That distinction matters here. The scorecard row for this finding was green while
the wire was still open, because it only grepped compose for the variable name and
the running images predated the gate. The row now requires both that every guarded
service is wired to the token and that each of the four source trees enforces it,
and the runtime behaviour is recorded in `proofs/RUNTIME.md`.

---

## VULN-30 — The documented setup path could not generate credentials

**CVSS** `CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:N/I:N/A:H` → **5.0**

**Evidence.** `make secrets` — the only documented way to produce `.env` — failed
two ways, both invisible to review:

1. Three `#` comment lines sat inside a `{ …; } >> .env` group. Make joins
   continued recipe lines into one shell command, so the `#` commented out the
   rest of the joined line, taking the closing `}` and `fi` with it:

   ```
   /bin/sh: -c: line 1: syntax error: unexpected end of file
   make: *** [secrets] Error 2
   ```

2. Even once that parsed, the guard was all-or-nothing: `if .env has
   RABBITMQ_PASSWORD, say "already holds generated credentials" and stop`. A
   `.env` written before `METRICS_TOKEN` existed was therefore never repaired,
   and `docker compose` refused to start on
   `${METRICS_TOKEN:?METRICS_TOKEN must be set}` — while the target reported
   success. This is the state the live demo stack was actually in.

**Impact.** A fresh clone cannot be set up, and an existing checkout silently
drifts out of sync with the variables compose requires. The pressure it creates —
editing `.env` by hand — is how weak or reused credentials appear.

**Fixed.** The logic moved out of the recipe into `scripts/ensure-secrets.sh`,
which reconciles **per variable** (existing values are preserved, missing ones
generated), and projects `.secrets/metrics_token` from `.env` so the scrape
credential cannot go stale. `bin/setup-check.py` verifies both paths: a clean
`.env` and a partially initialised one.

**Verify**

```bash
python3 bin/setup-check.py   # clean + partial; mutation-tested both ways
```

Mutations proven to fail it: restoring the all-or-nothing guard (reports the 13
missing variables), and pointing the recipe at a missing script.

---

## VULN-31 — Anonymous full CRUD on `/api/v1/work-containers`

**CVSS** `CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H` → **9.1**

**Evidence** `ticket-masala/src/TicketMasala.Web/Controllers/Api/V1/WorkContainersController.cs`
carried no `[Authorize]`. The only protection was the global fallback policy, and
that policy was installed conditionally
(`Extensions/WebApplicationBuilderExtensions.cs`, original lines 84–89):

```csharp
if (!builder.Environment.IsDevelopment() && !builder.Environment.IsEnvironment("Testing"))
{
    options.FallbackPolicy = new AuthorizationPolicyBuilder().RequireAuthenticatedUser().Build();
}
```

`demo/docker-compose.yml` sets `ASPNETCORE_ENVIRONMENT=Development`, so the fallback
did not exist in the demo deployment and the endpoint had **no authorization at all**.
Measured live, no cookie and no key:

```
1. anonymous GET        -> 200, 7 projects
   harvested managerId=e00e0ac0… customerId=fb03d26c…
2. anonymous POST       -> 201   (created using the harvested ids)
3. anonymous PUT        -> 204
4. anonymous DELETE     -> 204
5. projects after       -> 7 (was 7); throwaway removed
```

The anonymous read hands over `managerId` and `customerId`, which are exactly the
foreign keys create requires — so this is one chain, not four separate leaks.

**Impact, measured a second way.** The authenticated active scan in §6.2 — which needs a
session, and has one injected on the wire — *deleted all seven projects* simply by sending
attack payloads through the reachable verbs. Before this finding was fixed, none of those
verbs required a session at all, so the same destruction needed no credentials whatsoever.

**Impact** Read *and modify* every project record anonymously: municipal project names,
descriptions, customer identifiers, managers, notes and AI roadmaps. `PUT` rewrites and
`DELETE` removes, so this is integrity and availability as well as confidentiality.
A static scan that reads the controller alone concludes "protected by the global
default"; the default was absent in the deployment that ships.

**Fix** Two changes, either of which alone would have prevented it:

1. the fallback policy is installed unconditionally, so secure-by-default no longer
   depends on an environment *name*;
2. `[Authorize(Roles = "Admin,Employee")]` on the controller, so it does not rely on a
   global default.

Endpoints that are genuinely public already said so (`PortalsApiController`,
`CultureController` both carry `[AllowAnonymous]`), which is what makes an
unconditional fallback safe.

**Verify** Live, after the fix: staff cookie `200`, anonymous `401`, `/Employee` still
`302`, `/Identity/Account/Login` still `200`, `/Culture/SetCulture` still `302`,
`/api/portal/tickets` still `401`. Regression test
`WorkContainersApiAnonymousAccessTests`, mutation-tested by reverting both halves
(`200 / 404 / 500` and three failures). Evidence: `proofs/RUNTIME-2026-12-13-anonymous-crud.md`.

**Lesson for the register.** The review had previously recorded T-42 ("missing role
checks") as *Partial* and attributed the fallback to "disabled in Development" — the
right cause, understated consequence. It was found by running the stack and asking
whether an endpoint could be reached, not by re-reading the controller.

---

## VULN-32 — Stack traces returned to unauthenticated callers

**CVSS** `CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:L/I:N/A:N` → **5.3**

**Evidence** The same probe as VULN-31 returned, in Development:

```json
{"title":"System.ArgumentException","status":500,
 "detail":"Invalid user ID (Parameter 'userId')",
 "exception":{"details":"System.ArgumentException: Invalid user ID (Parameter 'userId')
   at TicketMasala.Web.Engine.Projects.ProjectWorkflowService.CreateProjectAsync(NewProject viewModel, String userId)
   at TicketMasala.Web.Controllers.Api.V1.WorkContainersController.Create(WorkContainerDto container)
   at Microsoft.AspNetCore.Mvc.Infrastructure.ActionMethodExecutor…"}}
```

Internal type names, method names, call order and class layout, to a caller with no
credentials. `App.UseDeveloperExceptionPage()` is added when `env.IsDevelopment()`
(`Extensions/WebApplicationExtensions.cs:38`) — reasonable for local work, wrong for a
deployment. `demo/docker-compose.tunnel.yml` publishes this stack at
`tickets.$(CLOUDFLARE_DOMAIN)`, so the disclosure path is designed, not hypothetical.

**Impact** Error-driven reconnaissance: which ORM, which service layer, which endpoint
bodies exist. It also breaks the accuracy of the review's earlier claim that stack
traces were contained (T-39, "developer page only in Development") — the mitigation is
void in the configuration the demo ships.

**Fixed** Two parts:

1. `ASPNETCORE_ENVIRONMENT` is overridable
   (`${ASPNETCORE_ENVIRONMENT:-Development}`) on the four .NET services, so running the
   stack in `Staging` no longer requires editing compose;
2. `scripts/tunnel-preflight.sh` refuses to publish a stack running in Development, and
   `make tunnel-up` runs it first. Verified in three states: Development → exit 1,
   Staging → exit 0, absent container → exit 2.

Measured with the stack restarted in `Staging`, same failing request:

```
POST /api/v1/work-containers -> 400
{"error":"VALIDATION_ERROR","message":"Invalid user ID (Parameter 'userId')",
 "correlationId":"7eebc31a-…","details":null}
leaks internals: no
```

Login (`302`), staff API (`200`), anonymous API (`401`), login page (`200`) and the
portal gate (`401`) all still behave, so the environment change costs nothing evident.

**Residual, recorded not hidden** The message still echoes the framework's parameter
name. The demo's *default* environment remains Development (it is the local development
convenience), so a locally-run stack still shows developer error pages; the gate is on
the exposure path, which is where the risk is.

**Verify** `./scripts/tunnel-preflight.sh` against the running stack (exit 1) and
against a `Staging` container (exit 0).

---

## VULN-33 — The functional test suite could not detect an authorization regression

**CVSS** `CVSS:3.1/AV:L/AC:H/PR:L/UI:N/S:U/C:N/I:H/A:N` → **3.1**

**Evidence** `ticket-masala/src/TicketMasala.Tests/Functional/WorkContainersApiFunctionalTests.cs`
replaces `IAuthenticationService` with a stub whose `AuthenticateAsync` returns success
for *every* scheme and request. Under that harness, authorization is inert for the whole
host. Proof: `/Employee` has carried `[Authorize(Roles = "Employee,Admin")]` for months,
and through this harness a **Customer** principal receives `200`:

```
[InlineData("/Employee")]  ->  Expected: Forbidden  Actual: OK
```

Consequence: the suite that existed specifically to test this controller would have
returned green on the unfixed code. It is the same failure mode as the other gates this
review criticises — a test that cannot fail is not evidence.

**Fixed** `WorkContainersApiAnonymousAccessTests` registers no authentication mock, so
the real Identity pipeline runs; the anonymous case is asserted in the Development
environment, which is where the defect lived.

**Scope of the defect, corrected after checking.** The project already had the right
pattern next door: `WorkItemsApiFunctionalTests.Create_WorkItem_Unauthenticated_User_Is_Unauthorized_Or_Redirected`
uses a plain client with redirects disabled and asserts `401`/`302`. So this was not a
project-wide absence of practice — it was one suite that only ever tested the
authenticated path, on the one controller that had no `[Authorize]` of its own. The
two facts are not a coincidence: the suite was written against the endpoint's happy
path, so nothing in it ever asked what happens without a session. Mutation-tested: reverting the fix produces
`200 / 404 / 500` and three failures.

**Measured (2026-12-14): the stub is the mechanism, and a correction was itself corrected.** The
paragraph above was inferred from the `/Employee` + Customer observation rather than measured, so it
was tested — and the first test said the inference was wrong. That test was wrong too. The honest
sequence, because it is the finding this row now carries:

1. *Hypothesis.* The `IAuthenticationService` stub is what authenticates that host's requests.
2. *First experiment.* Replace its blanket `Success` with `NoResult()` for credential-less requests,
   expecting the refusal `WorkContainersApiAnonymousAccessTests` observes. Reported **`200`**. Written
   up as a retraction: "the stub is not the mechanism; the difference is elsewhere in the fixture."
   The register, the report, a worksheet and `FEEDBACK.md` were all amended, and the patch was
   reverted rather than shipped.
3. *Second experiment.* The retraction rested on one unreproducible run, so the same fixture was
   probed four ways in a single test run instead — every combination of stub present/absent and the
   `Authorization: Test` header present/absent:

   | stub | `Authorization: Test` | `GET /api/v1/work-containers` |
   |---|---|---|
   | yes | yes | **200** |
   | yes | no | **200** |
   | no | yes | **401** |
   | no | no | **401** |

   The stub is necessary and sufficient; the header is decorative, because no scheme named `Test` is
   registered on that host. The first experiment's `200` could not be reproduced and its cause was
   never established — most likely a stale test binary, which is itself the reason to distrust a
   single run. It is withdrawn as unreliable, not explained.
4. *Consequence.* The original claim stands: the stub answers every scheme with an `Employee`
   principal, so authorization is inert for that host and the suite could not have caught VULN-31.
   The header line was **removed** from the fixture (behaviour-neutral, 6/6 still green) because it
   implied an authentication that never happens, and the comment left in its place records the
   measurement.

The lesson is not "verify claims" — that was already the lesson. It is that a *retraction* is a claim
too: it needs the same evidence standard as the thing it retracts, and a negative result from one run
is weaker evidence than a positive result from one run, because it has no output to inspect.

**Impact** Assurance, not runtime: an invitation for the next change to reintroduce the
hole undetected. Recorded separately because the *fix* to VULN-31 is worth nothing if it
cannot regress loudly.

**Verify** `dotnet test --filter FullyQualifiedName~WorkContainersApi` → 6 passed;
mutation test in `proofs/RUNTIME-2026-12-13-anonymous-crud.md` §3.


## VULN-34 — The agentic sidecars could not open their approval store

**CVSS** `CVSS:3.1/AV:N/AC:H/PR:N/UI:N/S:U/C:N/I:N/A:H` → **5.9**

**Evidence** Moving the three agentic images to `USER app` (VULN-27) left their
`/app/data` tmpfs mounts owned by root. Only the API container carried
`uid`/`gid` options; the MCP server and the consumer did not, so both
restart-looped on the shared SQLite approval store while the API served:

```
sqlite3.OperationalError: unable to open database file
```

The processes that were down are the ones that execute tools and gate spending —
the paths this review cares most about — and the container that stayed up made
the stack look healthy from `docker ps | grep healthy`.

**Fixed** every agentic data mount in `demo/docker-compose.yml` declares
`uid=10001,gid=10001,mode=0700`, matching the image's user, and all three
containers set `AGENT_DB_PATH=/app/data/approvals.db`. All three report healthy.

**Verify** row VULN-34 counts owned mounts against agentic containers, so a
fourth sidecar cannot be added without the ownership:
`./security-review/proofs/scorecard.sh | grep VULN-34`. Mutation: dropping the
options from one mount → `OPEN ... owned_mounts=2 agentic_containers=3`
(`proofs/mutation-vuln-34-38.log`, M1).

**Impact** Availability of the agent's money and mail paths, and a misleading
health signal: a partially dead stack that reports green.

## VULN-35 — Broker consumers left authenticating as the deleted account

**CVSS** `CVSS:3.1/AV:N/AC:H/PR:N/UI:N/S:U/C:N/I:N/A:H` → **5.9**

**Evidence** VULN-07 removed RabbitMQ's `guest` account. Three consumers were
never told the new credentials: the agentic API, the MCP server and the consumer
authenticated as the deleted user, and the seeding orchestrator's management-API
readiness probe answered `401` on every attempt until the seed aborted — so
`make up` produced an empty demo with a green scorecard, because the row grepped
for a literal password and the literal was gone.

**Fixed** the credentials are bound in the agentic trio and in the seeder
(`RABBITMQ_USER=${RABBITMQ_USER:?...}`, `RABBITMQ_PASSWORD=...`). The row now
delegates to a structural checker, `proofs/amqp-credential-check.py`, which
understands the three spellings this stack uses — .NET configuration keys,
pydantic settings, and the management-API probe — and reports a per-service
offender rather than a count.

**Verify** `python3 security-review/proofs/amqp-credential-check.py
demo/docker-compose.yml` → empty, exit 0. Mutation: deleting one consumer's
password → `OPEN ... seeder:RABBITMQ_PASSWORD` (`mutation-vuln-34-38.log`, M2).
Runtime: seeder exit 0, `Failed: 0`.

**Impact** A dead messaging layer and an empty demo, both masked by a check that
could not see the failure mode it was written for.

## VULN-36 — The seeder created a directory it does not own

**CVSS** `CVSS:3.1/AV:L/AC:L/PR:L/UI:N/S:U/C:N/I:N/A:L` → **3.3**

**Evidence** `demo/seeding/scripts/seed-odoo-integration.sh` ran `mkdir -p
/app/data`. The LiteDB directory is provided to the `odoo-integration` container
as a tmpfs and belongs to *that* container; on the seeder, which no longer runs
as root, the `mkdir` failed with EACCES and `set -e` turned a healthy seed into
`Failed: 1` and exit 1.

**Fixed** the `mkdir` is gone, with a comment explaining why the directory is not
the seeder's to create. The script now reports what it verified instead.

**Verify** row VULN-36 fails if any `mkdir -p /app…` returns to that script.
Mutation: re-adding the line → `OPEN` (`mutation-vuln-34-38.log`, M3).

**Impact** A startup that reports failure while the system is fine, and a write
attempt aimed at a volume that is not mounted there.

## VULN-37 — The authorization challenge shadowed the metrics token guard

**CVSS** `CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:N/I:N/A:L` → **5.3**

**Evidence** Making the fallback policy unconditional (the fix for VULN-31) put an
authorisation challenge in front of every endpoint, `/metrics` included. The
metrics token guard runs as middleware *after* `UseAuthorization`, so it never
ran: a correct scrape credential was redirected to the login page and Prometheus
recorded the target as down — monitoring, the thing that makes every other defect
visible, went quiet as a side effect of a security fix.

Reproduced by rebuilding `ticket-masala` with `.AllowAnonymous()` removed and
measuring **the right service** (port 8085):

```
without opt-out   /metrics  none=302  token=302   → 302 /Identity/Account/Login?ReturnUrl=%2Fmetrics
with opt-out      /metrics  none=401  token=200  wrong=401   redirect: (none)
```

**Fixed** `app.MapMetrics().AllowAnonymous()` in `ticket-masala`: the endpoint
opts out of the fallback policy and the token guard is the access control. The
comment above the call already asserted this was required; the call was missing.

**Fixed in the instrument, which is the durable part.** The scorecard row
iterated over

```
grep -rl 'FallbackPolicy' */src | grep 'Program.cs$'
```

and the policy is set in `WebApplicationBuilderExtensions.cs`, never in
`Program.cs`. The list was always empty, the loop body never ran, and the row
reported CLOSED for *any* code — including a tree with no `.AllowAnonymous()` at
all. It was green over the exact property it was written to measure. The row now
walks each `Program.cs` that maps `/metrics`, asks that project's own sources
whether a fallback policy exists, requires the opt-out only where it does, and
reports OPEN when it inspected nothing.

**Correction: an earlier conclusion of mine was wrong, and how.** I first recorded
this finding as *latent* — "the 302 did not recur on re-test" — because the
re-test measured port **8086**, which is `gatekeeper-api`, not `ticket-masala`.
Gatekeeper sets no fallback policy, so of course it answered `401`/`200`. The
claim was false in the direction of under-reporting my own fix: the port label
came from an earlier note rather than from `docker ps`. The lesson is the one
this review keeps teaching — a measurement is only as good as the identity of
what it measured, and port numbers are labels, not evidence.

**Verify** `./security-review/proofs/scorecard.sh | grep VULN-37`; live on 8085:
`401`/`200`/`401`; mutation: removing `.AllowAnonymous()` → `OPEN ... shadows the
metrics guard in: TicketMasala.Web` (`proofs/mutation-vuln-34-38.log`, M4).

**Impact** Silent loss of monitoring at the moment a control is tightened, and a
defect that hides the next one.

## VULN-38 — A make banner could reach a credential value

**CVSS** `CVSS:3.1/AV:L/AC:L/PR:L/UI:N/S:U/C:L/I:N/A:N` → **3.3**

**Evidence** The Makefile loads `.env` with `include` and `export`, so a recipe
that expands a credential prints the real secret. Two spellings do it, and only
one is obvious:

```
@echo "admin / $(ODOO_ADMIN_PASSWORD)"     make expands  -> prints the value
@echo "admin / $$ODOO_ADMIN_PASSWORD"      shell expands -> prints the value
@echo "admin / password in .env as ..."    names it      -> prints the name
```

Measured on a throwaway copy of the Makefile with a canary: the first two print
the canary, the third prints the text. The shipped banner also advertised
`guest/guest` verbatim, a credential pair that was valid until VULN-07 removed
the account.

**Fixed** every banner names the variable and never expands it. The row is now
behavioural: it extracts every `echo` recipe line, runs it through make with a
canary in each credential variable and `-e` so the environment beats `.env`, and
fails if the canary is printed. `-k` matters — one failing line otherwise aborts
make before the leaking target runs, which would report CLOSED for the wrong
reason.

**Fixed in the instrument.** The first version grepped for `$$VAR` only, and a
`make -n` dry-run cannot observe shell expansion at all, so it reported CLOSED
against both spellings. Mutation: planting either spelling → `OPEN ... a make
echo prints a credential value` (`mutation-vuln-34-38.log`, M5).

**Impact** A secret in terminal scrollback, CI logs and screen shares, on a
project whose demo path the lecturer is expected to run.


## VULN-39 — The portal submission discarded the service the citizen chose

**CVSS** `CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:N/I:L/A:N` → **5.3**

**Evidence** Found by submitting the form in a browser, which no test did. The
portal posts `WorkItemType=VOIRIE`, `PortalSubmissionViewModel` binds it, and
`Submit` never read it: the ticket was created with no type code, and
`GetTickets` renders `t.WorkItemTypeCode ?? "DEMANDE"`. The citizen's own list —
and the back office — therefore showed **“Demande générale”** for a road-defect
report:

```
submitted:  Voirie / Nid-de-poule / Rue de la Gare 12
dashboard:  "Demande 3C3A9917 — Demande générale"
```

The type drives routing and the SLA shown next to the demande, so this is intake
integrity rather than a label bug: the ticket is filed where nobody who handles
voirie will look.

**Fixed** `Submit` persists the posted type, trimmed, upper-cased and capped at
the column's 50 characters. Re-verified in the browser with a second submission:

```
submitted:  Propreté / Place du Centre 3
dashboard:  "Demande F6A944EA — Propreté"
```

**Verify** row VULN-39 requires the action to read `model.WorkItemType` *and*
call `SetWorkItemTypeCode(`; mutation: deleting the block → `OPEN`.
`dotnet build` 0 errors, `dotnet test` 452 passed.

**Note on the check.** The first draft of the row looked for one literal
expression the implementation did not happen to use, and reported OPEN against
correct code. Both halves of the property are now asserted separately.

## VULN-40 — The login copy promised single-use links

**CVSS** `CVSS:3.1/AV:N/AC:H/PR:N/UI:R/S:U/C:N/I:L/A:N` → **3.1**

**Evidence** The login page said *“Le lien est valable 15 minutes et ne fonctionne
qu'une seule fois.”* and the email repeated it. The token is purpose-bound and
expires in 15 minutes, but it is **not** consumed:

```
GET /api/portal/session/verify?t=…    first=302   second=302   third=302
```

A link forwarded, quoted in a mail client, or left in shell history therefore
keeps working for the rest of its window, and the citizen has been told the
opposite. This is the same class as every other defect in this review: a claim
that the code does not support.

**Fixed (copy, deliberately)** both strings now state only the 15-minute expiry.
Single use needs a consumption store — a table of spent token ids with a
migration, or Redis with a TTL — which is a design change, not a patch; it stays
a recorded gap rather than a half-built control.

**Verify** row VULN-40 fails if the phrase returns to the portal sources or the
controller's mail body. Mutation: re-adding the sentence → `OPEN`. Browser check:
`document.body.innerText.includes('une seule fois')` → `false`.

**Impact** A citizen treats a reusable link as spent, and anyone who obtains it
within 15 minutes inherits the session. Low because the window is short and the
token never leaves the mailbox, but the honest fix was to stop claiming it.


## VULN-41 — The staff chat page was broken by the agent's own hardening

**CVSS** `CVSS:3.1/AV:N/AC:H/PR:L/UI:N/S:U/C:N/I:N/A:H` → **5.3**

**Evidence** `Views/Home/AgentChat.cshtml` called the agent directly from the
browser:

```
const agenticUrl = window.__AGENTIC_URL__ || 'http://localhost:3001';
fetch(`${agenticUrl}/agent/chat/stream`, …)     // no credential
fetch(`${agenticUrl}/agent/threads`)            // no credential
```

That only ever worked for someone running the stack on their own laptop, and once
`/agent/*` required a key (VULN-02) it stopped working at all: the page rendered
and every action failed. Putting the key in the page would hand a
tool-executing credential to anyone who opens DevTools.

**Fixed** `AgentProxyController` at `/api/agent/*`:

- `[Authorize(Roles = "Admin,Employee")]` — the staff member's Identity session is
  the authorisation decision; no cookie, no chat;
- the key is added server-side from `Agentic:ApiKey`;
- `/chat/stream` copies the upstream event stream through as it arrives, with
  `ResponseHeadersRead` and no buffering, so answers still stream;
- `Agentic:InternalUrl` (compose network) is used instead of the browser-facing
  `Agentic:ApiUrl`;
- `connect-src` narrowed to `'self'` in the CSP, and `window.__AGENTIC_URL__`
  removed from the layout so no page advertises an agent origin.

**Verify** in a browser as `gustave@desgoffe.gov`:

```
GET /api/agent/threads         staff session → 200 ; no session → 302 /Identity/Account/Login
GET /agent/threads (agent)     no key → 401
/Home/AgentChat HTML           contains /api/agent ; does not contain the key or port 3001
chat "Combien de tickets ouverts avons-nous ?"
   → tool call "get_customer_context done" then a French answer over the seeded data
```

`dotnet build` 0 errors; `dotnet test` 452 passed.

**Impact** The AI feature was unusable for staff, and the obvious workaround —
paste the key into the page — would have converted a fixed Critical into an open
one.

## VULN-42 — Every chat message was rejected: “Model override is not allowed”

**CVSS** `CVSS:3.1/AV:N/AC:L/PR:L/UI:N/S:U/C:N/I:N/A:H` → **6.5**

**Evidence** Found only after the proxy made the requests reach the agent. Every
message came back:

```
⚠️ Model override is not allowed
```

The page always sends `model: selectedModel`, and the agent refuses caller-supplied
models unless they appear in `allowed_llm_models`, which defaults to empty:

```python
allowed = get_settings().allowed_llm_model_list
if model not in allowed:
    raise HTTPException(400, "Model override is not allowed")
```

So the hardening that stops a caller choosing an arbitrary (expensive) model
rejected the one model the deployment actually runs.

**Fixed** `ALLOWED_LLM_MODELS=${LLM_MODEL:-qwen3.5:2b-q4_K_M}` in the demo
compose, next to `LLM_MODEL` so the two cannot drift. The control is intact — a
caller still cannot select a model outside the list — and the selector works.

**Verify** browser chat returns a streamed answer with a tool call instead of the
400; `docker exec garamatic_demo_agentic env | grep ALLOWED` shows the allowlist.

**Impact** Total loss of the AI feature in the shipped configuration, discovered
only by sending a message.

## VULN-43 — A citizen submission carried its own priority

**Found** while tracing AI-08. The AI chapter had established that *keyword
sentiment* in a citizen's prose could escalate a ticket; the request body was a
more direct path to the same field.

`PortalSubmissionViewModel` declared `public int? PriorityScore`, and `Submit`
passed it straight into the ticket:

```csharp
var ticket = Ticket.CreateFromPortal(
    model.Description,
    customer?.Id,
    priorityScore: model.PriorityScore ?? 5,
```

The portal front end never sends the field — `SubmitPage.tsx` has no reference to
priority — so this was purely an accepted-input problem: a POST carrying
`"priorityScore": 100` filed the demande at 100/100. Priority drives the triage
queue and the urgency shown to staff, and the requester is the one party who
should not control it.

**Fixed** the field is no longer bound (`PortalSubmissionViewModel` has no
priority property; a comment records why) and the controller files every portal
submission at a named constant, `DefaultPortalPriorityScore = 5`. Anything above
that is a staff decision made after triage.

**Verify** row VULN-43 asserts three properties — the view model binds no
priority, the controller uses the constant, and the controller no longer reads a
client value. Each was mutation-tested: reinstating the property, and replacing
the constant with a literal, both flip the row to OPEN. A unit test deserialises
`{"priorityScore":100}` and asserts the model binds no such property.

**Impact** A citizen could jump the queue they were placed in, and the number
they chose was displayed next to their demande as if staff had set it.

**Related** AI-08 (`ai-agentic-findings.md`) is the same field reached through
prose rather than the body; closing one did not close the other.

## VULN-44 — The rate limiter could not see the endpoint

**Found** while adding a budget to the AI generation endpoints: a test that
posted twelve times expecting a `429` saw twelve `404`s. `RateLimitingMiddleware`
reads its policy from the selected endpoint's metadata, and the pipeline
registered it *before* routing:

```csharp
app.UseSecurityHeaders();
app.UseRateLimiter();     // no endpoint selected yet
...
app.UseRouting();         // too late for the limiter
```

With no endpoint, the middleware finds no `[EnableRateLimiting]` attribute and no
default policy, and passes every request through. So the five configured budgets
— `login` (5 per 15 min), `ExternalSubmission` (3 per 5 min), `api`, `general`,
and any AI cap — had never been applied. The register had been describing
brute-force and spam protection that did not exist.

**Fixed** the limiter moved to after `UseRouting()` and `UseAuthorization()`, so
the endpoint and its policy are known. Two consequences had to be handled:

- The arithmetic in the budgets became real. `login` was a named limiter with no
  partition, meaning one bucket shared by every caller — five failed logins
  anywhere would lock the login page for everyone, a denial of service wearing a
  control's clothes. It is now a policy partitioned by client address.
- The end-to-end suite drained the shared buckets and seven tests failed with
  `429` on their first attempt. The budgets are now read from configuration
  (`RateLimit:*`), and `appsettings.Testing.json` raises the login and general
  budgets. It deliberately leaves the AI budget at its shipped value, because
  `AiRateLimitTests` asserts that number.

**Verify** row VULN-44 asserts the limiter is not registered in the pre-routing
stage, that it appears after `UseAuthorization()`, and that the enforcement test
and testing budget exist. Mutations both ways — reinstating the pre-routing call,
and moving the call above `UseAuthorization` — flip the row to OPEN. Live, as
`gustave@desgoffe.gov`:

```
ai-summary statuses: 404 404 404 404 404 404 404 404 404 404 429 429
```

**Residual** the partition key is `Connection.RemoteIpAddress`. `UseForwardedHeaders`
is already in the pipeline and the trust list is already empty — deliberately, so
the header is ignored and no caller can pick its own partition. The residual is
that behind the demo's tunnel every citizen therefore shares the proxy's bucket.
The trust list is now configurable (`ForwardedHeaders:KnownProxies`, default
empty) so a deployment can name its proxy; until it does, the header stays
ignored. Measured: with the write budget spent, rotating `X-Forwarded-For`
through three addresses returns `429` every time.

**Impact** Absent rate limiting on authentication is a brute-force and
credential-stuffing path; absent throttling on external submission is a spam
path. Both were reported as controlled and were not.

## VULN-45 — The flood-prone writes had no budget

**Found** straight after VULN-44. With the limiter finally running, the endpoints
that most needed it were still untagged: `POST /api/portal/submit` (a citizen route
that requires no account, only the portal secret nginx injects), the attachment
upload, and staff ticket creation. A single caller could fill the database or the
upload volume at line rate.

**Fixed** a `write` policy — fixed window, 30 requests per 5 minutes, queue 0 —
partitioned by the signed-in user with a fallback to the client address for the
unauthenticated portal path. Partitioning is the point: with `AddFixedWindowLimiter`
(A named limiter with no partition) one caller spending the budget would lock
every other citizen out of submitting. The budget is configurable
(`RateLimit:Write:PermitLimit`) and `appsettings.Testing.json` raises it for the
suite.

**Verify** row VULN-45 requires the policy to be an `AddPolicy` (partitioned, not
a shared bucket), the attribute on all three actions, and the configuration key.
Mutations — removing the attribute from the portal route, and reverting the policy
to a shared fixed-window limiter — both flip the row to OPEN. Live, as
`gustave@desgoffe.gov`, 30 posts to `/Ticket/Create` (each rejected by antiforgery,
so the action never runs):

```
counts:  29 × 400   1 × 429
```

The 31st is refused, and a partition callback that threw would have produced
`500`s instead.

**Residual** the same as VULN-44: the fallback partition is the connection
address, which behind the tunnel is the proxy, and the forwarded-header trust list
is empty unless a deployment names its proxy. Comments, search, import and the
remaining POSTs are still un-throttled — T-41 stays Partial for that reason.

## VULN-46 — IDOR on ticket attachments and project endpoints (T-37)

**Found** in the core claim-check audit (T-37) and confirmed in code:
`TicketAttachmentsController` carried only class-level `[Authorize]`, so any
authenticated customer could `Download`, `Preview`, or `Upload` attachments on
another customer's ticket (including internal staff-only attachments where
`IsPublic == false`). `ProjectsController` similarly had class-level
`[Authorize(Roles = "Employee,Admin,Customer")]` and filtered `Index()` by
customer, but `Details(Guid id)` and `GenerateAiRoadmap(Guid projectId)` never
verified that the caller owned the project, and `Edit(Guid id)` (GET/POST)
lacked the staff-only role restriction that the view assumed.

**Fixed** in `ticket-masala`:
- `TicketAttachmentsController`: `Upload`, `Download`, and `Preview` now load
  the parent ticket and enforce `ticket.CanBeViewedBy(userId, roles)`. For
  non-staff callers, `Download` and `Preview` additionally require
  `doc.IsPublic || doc.UploaderId == userId` so internal staff attachments
  remain unreadable to customers, and `Upload` forces `IsPublic = true`.
- `ProjectsController`: `Details` and `GenerateAiRoadmap` now enforce
  `CanAccessProject` (Admin/Employee allowed; Customer must match
  `project.ProjectDetails.CustomerId`, else `Forbid()`). `Edit` (GET and POST)
  now carries `[Authorize(Roles = "Employee,Admin")]`.

**Verify** 14 unit/security tests in `TicketAttachmentsControllerTests` and
`ProjectAuthorizationTests` verify cross-customer `ForbidResult` on upload,
download, preview, project details, and AI roadmap generation, customer denial
on private staff attachments, staff access, and the `[Authorize]` attributes on
`Edit`. Scorecard row `VULN-46` checks all three controllers and the test file.

## VULN-47 — Account lockout configured but switched off at login (T-30)

**Found** in the core claim-check audit (T-30): `WebApplicationBuilderExtensions.cs`
configured ASP.NET Core Identity lockout (5 failed attempts → 5-minute lockout,
enabled for new users), but both `PasswordSignInAsync` calls in
`Areas/Identity/Pages/Account/Login.cshtml.cs` passed `lockoutOnFailure: false`,
so failed logins never incremented the failure counter and lockout could never
trigger.

**Fixed** in `Login.cshtml.cs`: both `PasswordSignInAsync` calls now pass
`lockoutOnFailure: true`.

**Verify** scorecard row `VULN-47` asserts that `lockoutOnFailure: false` does
not appear in `Login.cshtml.cs` and `lockoutOnFailure: true` is present. Full
`TicketMasala.Tests` suite (397 tests) passes.

## VULN-48 — Unvalidated file uploads and portal writes into `wwwroot` (T-40)

**Found** in the core claim-check audit (T-40): `SafeFileUploadAttribute` was
defined in `Utilities/SecurityValidationAttributes.cs` but applied nowhere.
`PortalsApiController.Submit` wrote uploaded files as `{Guid}_{clientFileName}`
directly into `wwwroot/uploads/portal` (web-served static directory + path
traversal via client filename). `TicketAttachmentsController.Upload` accepted
any extension/size, and `Preview` rendered arbitrary content types inline.

**Fixed** in `ticket-masala`:
- `SafeFileUploadAttribute`: added reusable static `ValidateFile` helper with a
  10 MB limit and explicit allowlist (`.png`, `.jpg`, `.jpeg`, `.gif`, `.webp`,
  `.pdf`, `.txt`, `.csv`, `.docx`, `.xlsx`).
- `PortalSubmissionViewModel` & `PortalsApiController`: applied
  `[SafeFileUpload(...)]` on `Attachment`, validated defensively in `Submit`,
  moved storage out of `wwwroot` into `App_Data/Uploads/portal`, and replaced
  client filenames with `{Guid}{extension}`.
- `TicketAttachmentsController`: validates uploads via `SafeFileUploadAttribute.ValidateFile`,
  sanitizes `Preview` `Content-Disposition` filenames, and forces download
  (`application/octet-stream`) for non-safe MIME types.

**Verify** `UploadAndCsrfSecurityTests` tests disallowed extensions (`.html`,
`.svg`, `.js`, `.exe`, `../../etc/passwd`, no extension), oversized files,
`[SafeFileUpload]` presence on `PortalSubmissionViewModel`, upload rejection on
`TicketAttachmentsController`, and forced download on HTML preview. Scorecard
row `VULN-48` checks all three files.

**Residual** no antivirus/malware scanner (e.g. ClamAV) is deployed; T-40 moves
from Open to **Partial**.

## VULN-49 — Unguarded MVC POST actions without CSRF token (T-34)

**Found** in the core claim-check audit (T-34) plus an assembly reflection check:
eight MVC `[HttpPost]` actions lacked `[ValidateAntiForgeryToken]` —
`DomainController.SetDomain`, `ImportController.ExecuteImport`,
`NotificationController.MarkAllRead`, `ProjectTemplateController.AddTicket` /
`DeleteTicket`, `ProjectsController.GenerateAiRoadmap`,
`TicketController.GenerateAiSummary`, and `Areas/Admin/Controllers/UsersController.ToggleLock`
(caught by the reflection invariant test). All corresponding Razor views already
sent the token via form tag helpers or `RequestVerificationToken` headers.

**Fixed** added `[ValidateAntiForgeryToken]` to all eight actions and locked the
invariant in `UploadAndCsrfSecurityTests.AllMvcPostActions_CarryValidateAntiForgeryToken`
so any future unguarded MVC POST fails the test suite.

**Verify** `dotnet test` (412 tests) passes; scorecard row `VULN-49` checks for
the reflection invariant test. T-34 moves to **Fixed**.

## VULN-50 — One shared key, one invented user: no tool call had a caller

**Found** by reading the authentication handler once the AI chapter was the last
thing open (AI-03 / T-03). `ApiKeyAuthenticationHandler` answered *every* valid
`Agentic:ApiKey` with the same principal:

```csharp
new Claim(ClaimTypes.NameIdentifier, "system"),
new Claim(ClaimTypes.Role, "System")
```

So the key proved that the agent was calling and simultaneously asserted that it
was everybody. Any holder of that one credential could list, create, update and
delete every ticket on the instance, and the audit trail recorded `system` as the
actor. The staff chat page was worse than that: `AgentProxyController` did check a
real Identity session before forwarding — and then discarded it, because the only
thing it passed on was the key.

**Fixed** as a chain, because a link missing anywhere reopens it:

- **`Security/AgentDelegationService.cs`** — mints a 15-minute HMAC-SHA256 token
  binding `subject | roles | expiry`, with the kind inside the signed payload so a
  portal login token (same construction, different key) can never be replayed as a
  delegation. Unset key ⇒ refuses to mint and accepts nothing.
- **`ApiKeyAuthenticationHandler`** — key, then token. A valid token makes the
  principal the staff member it names, with the roles captured at mint time
  (demotion therefore takes effect at the next message). A token that is present
  but invalid is refused outright; it never degrades to the service principal.
- **`AgentProxyController`** — mints one token per request and sends it in
  `X-Agent-Delegation`. It also now requires the antiforgery token on the chat
  POST and the thread DELETE, which the earlier CSRF invariant had silently
  excluded (`ControllerBase` is not `Controller`, so the reflection test never saw
  it).
- **`agentic-service`** — `delegation.py` holds the token in a `ContextVar`, so the
  binding is per request by construction; a request hook on the ticket client
  forwards it on every call, including retries. 14 tool signatures unchanged.
- **`WorkItemsController`** — list, create, update, delete and resolve require
  `Admin,Employee`, as does the full `GET {id}`. Only
  `GET {id}/notification-recipient` (roles `Service,Admin,Employee`) stays open to
  a service principal, and it returns a projection rather than the ticket.

**What "no token" now means.** Key alone is a `Service` principal: not a user and
with no staff role. It cannot use the general work-item read. The background
notification consumer has a separate `notification-recipient` endpoint that
returns only the ticket id, customer email/name and title it needs to address a
message. Notification delivery must use that narrow endpoint; the general ticket
DTO remains staff-only.

**Verify** `proofs/agent_delegation_e2e.sh` — 15 checks, all passing:

```
key only, list every work item                403    staff token, list every work item  200
key only, read a full work item by id         403    token with no roles                403
key only, notification-only read, unknown id  404    expired token                      401
key only, create a work item                  403    token signed with another key      401
wrong key                                     401    staff login                        302
chat POST without an antiforgery token        400    chat POST without a session        302
delegated chat completed (attempt 1/3)        yes    no authorisation error             yes
chat POST without a session           302      delegated chat completed            yes
a ticket tool ran under the delegation yes     no authorisation error              yes
```

The last three are the point: the real staff page, through the real proxy, with the
agent's real tool call (`get_customer_context`, `list_customer_tickets` — 22 seeded
tickets returned) succeeding. Unit tests: 14 in `AgentDelegationTests` (round trip,
expiry, tampered subject, tampered role, foreign key, portal-token replay, garbage,
unconfigured, key-only principal, forged token, wrong key, duplicate header) and 11
in `agentic-service/tests/test_delegation.py`.

**Residual** the token is purpose-bound and short-lived, not single-use and not
audience-restricted beyond the service it is sent to. `AI-04` (threads have no
owner) is now unblocked but still open: `thread_id` is caller-supplied, so one
staff member can resume another's conversation. The MCP surface has no staff
session, so its cross-customer tool now fails closed (`get_customer_context` →
403) — recorded, not hidden.

## VULN-51 — The sign-in page spent the login-attempt budget

**Found** by trying to run the delegation proof three times in a row: the fourth
attempt to *load* the page answered `429`.

```
login page: 429
```

One per-address sliding window served both the `GET` of
`/Identity/Account/Login` and the `POST` of a credential. Six reloads spent the
budget, so the next visitor from that address could not reach the form at all —
and behind the tunnel every citizen shares one address.

**Fixed** with `Infrastructure/RateLimiting/LoginRateLimitPolicy.cs`: the partition
key is `address:METHOD` and page loads get `PermitLimit × 20`. Attempts keep the
configured cap, so guessing is unchanged; a reload cannot spend it.

**Verify** row VULN-51 (policy present, method in the key, page/attempt split,
wired in the builder, tests present) — mutation-tested: dropping the method from
the key, or un-wiring the policy, both flip it to OPEN. `LoginRateLimitTests` pins
the pure rule. Live: two consecutive runs of the delegation proof (12 sign-in page
loads, 2 logins) both pass; before the split the second run was refused.

**Residual** page loads are still capped per address, just at a higher number; a
determined reload loop will eventually see 429s.

## VULN-52 — An approval was signed with the name the caller supplied (T-06)

**Found** while closing AI-04 and reading the approval handlers for the thread
work. `api_approve` took the approver from `request.headers["X-Approver-Id"]` and
fell back to the literal `"api-operator"`, so the recorded decision was whatever
the caller typed. VULN-50 had already replaced the invented `system` principal
with a delegated subject, which meant the honest answer was now available one
call away and still unused.

**CVSS** `CVSS:3.1/AV:N/AC:L/PR:L/UI:N/S:U/C:N/I:L/A:N` → **4.3**

**Fixed** in `agentic-service`:

- `api.py` — `api_approve` and `api_reject` take the actor from
  `_current_subject(rid)`; a caller with no delegated subject is refused with
  `403` instead of being given a default identity. `X-Approver-Id` is gone.
- `approval.py` — `reject(approval_id, rejected_by=…)` writes `rejected_by` and
  `rejected_at` alongside `approver_id`, added in place with `ALTER TABLE` so an
  existing store keeps working; a new `get(approval_id)` reads one record.

**Verify** four tests in `tests/test_approval_identity.py`; the older
`tests/test_auth_security.py` case is inverted so it asserts the subject is
recorded, the header is ignored and a key-only caller gets 403. Live: a key-only
`POST /approve` and `POST /reject` both answer `403` on port 3001. Scorecard row
`VULN-52` fails if the header assignment returns; mutation-tested.

## VULN-53 — Successful tool calls left no trace (T-14)

**Found** while instrumenting the agent for the audit claim. `SafeToolNode` (a
`ToolNode` subclass meant to catch malformed tool calls) had never run: it
overrode `_run_one(call, config)`, but the installed LangGraph calls
`_arun_one(call, input_type, tool_runtime)` on the async path the agent uses.
The "protection" had been dead code, and no successful call wrote anything at
all.

**CVSS** `CVSS:3.1/AV:N/AC:L/PR:L/UI:N/S:U/C:N/I:L/A:N` → **4.3**

**Fixed** in `agentic-service/src/agentic_service/agent.py`: both `_run_one` and
`_arun_one` are overridden against the installed signature, and each call emits
`agent.tool_call` with the tool name, the delegated subject, the thread id, the
argument *names* (never values, which carry customer data), the outcome and the
duration. Malformed calls are now actually refused.

**Verify** six tests in `tests/test_tool_audit.py`, one of which asserts the
override signature matches the installed `ToolNode`, so a dependency bump that
changes it fails the suite rather than silently disabling the audit again. Live,
on the rebuilt container: one staff message wrote two lines, each naming the
subject, the scoped thread, the tool, the argument names and the outcome —

```text
agent.tool_call arg_keys=['customer_email'] outcome=ok
  subject=f894cf0e-… thread_id=f894cf0e-…:proof-nt-3 tool=get_customer_context
agent.tool_call arg_keys=['customer_email'] outcome=ok
  subject=f894cf0e-… thread_id=f894cf0e-…:proof-nt-3 tool=list_customer_tickets
```
Scorecard row `VULN-53` fails when either override is removed; mutation-tested.

## VULN-54 — Thirty-nine write actions had no budget at all (T-41)

**Found** by reading what T-41 claimed: "rate limits cover five endpoints". That
was accurate, and the other 39 `[HttpPost]` actions — search, import, comments,
notifications — had none, so the flood surface was "pick a different endpoint".

**CVSS** `CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:N/I:N/A:L` → **5.3**

**Fixed** in `ticket-masala`:

- `Infrastructure/RateLimiting/GlobalRateLimitPolicy.cs` — one partition key,
  `user:<id>` for an authenticated caller and `ip:<address>` otherwise.
- `WebApplicationBuilderExtensions.cs` — `options.GlobalLimiter` set from that
  policy, so a new action is throttled by default instead of by remembering to
  decorate it. The two named limiters that were registered but never applied
  (`api`, `general`) are deleted; the per-endpoint policies stay, and are
  stricter.

**Verify** six tests in `TicketMasala.Tests/Security/GlobalRateLimitTests.cs`,
including an invariant that no dead named limiter returns. Live: 200 concurrent
requests to `/health` gave **33 × 200 and 167 × 429**. Scorecard row `VULN-54`
fails when `GlobalLimiter` is removed; mutation-tested.

**Residual** behind the tunnel the partition is the proxy address for every
caller, which is the same `ForwardedHeaders:KnownProxies` gap recorded under
T-41: once the proxy is named, real client addresses partition instead.

## VULN-55 — A forged `From:` became a ticket (T-05)

**Found** by reading the inbound path rather than the claim. `EmailIngestionService`
polled a mailbox and handed every unread message to `EmailTicketProcessor`, which
created the ticket with the literal customer id `"system-email"`. Two consequences,
both real:

- **Nobody's mail was authenticated.** The `From:` header was logged and otherwise
  ignored, so anyone who could deliver to the ticket address put text in the staff
  queue, and nothing distinguished them from a citizen.
- **No email ever became a ticket.** `TicketLifecycle.HandleCreateAsync` looks the
  customer up and answers `Customer not found` for an id no account has. Every
  message failed; the log said so once per cycle and the message stayed unread,
  retried every five minutes forever. The unit test could not see this: it mocks
  `ITicketLifecycle`, so it asserted the command that was built and never that the
  command could run (the VULN-33 pattern).

**CVSS** `CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:L/A:N` → **7.0**

**Fixed** in `ticket-masala`:

- **`Infrastructure/Email/SenderAuthentication.cs`** — pure decision over
  `Authentication-Results` (the only evidence an IMAP consumer can have, because
  this application never speaks SMTP to the sender). Accepts an aligned
  `dmarc=pass`, or `spf=pass` **and** `dkim=pass`; refuses anything else when
  authentication is required, and refuses any domain outside
  `EmailSettings:AllowedSenderDomains`.
- **`EmailSettings`** — `RequireSenderAuthentication` defaults to **true**, so the
  forged case (no header at all) fails closed; `Enabled` defaults to false, so the
  hosted service no longer connects to the shipped placeholder every five minutes
  and logs a stack trace; `PollIntervalSeconds` makes the path measurable.
- **`EmailIngestionService.Classify`** — one testable decision per message: refused
  messages are logged as `email.rejected` with the reason and marked seen (leaving
  them unread would retry them forever), accepted ones as `email.accepted` with the
  mechanism and whether it was verified.
- **`EmailTicketProcessor`** — refuses an unaccepted message again (defence in
  depth), finds or creates the customer for the sender's address, files the ticket
  under that account, and uses **that** id as the audit actor. The old
  `new TicketContext("system")` was a second, independent reason ingestion failed:
  `AuditLogEntry.UserId` is a foreign key, so an invented actor fails the insert.
- **`DispatchController`** — same defect, found by the same proof: `AssignTicket`
  ran as `"system"`. It now uses the signed-in administrator and refuses (401) when
  there is none.
- **`EmailIngestionHealthCheck`** — read `EmailIngestion:ImapServer`, a key nothing
  writes, and was registered nowhere. It now reads `EmailSettings` and is
  registered, so `/health` reports whether ingestion is on.

**Verify** 22 new tests: `Security/EmailSenderAuthenticationTests.cs` (17, including
the forged message, an unaligned DMARC pass and `Classify` over a real
`MimeMessage`) and `IntegrationTests/EmailIngestionAttributionTests.cs` (3, running
the **real** lifecycle over SQLite). Mutation-tested: restoring `"system-email"`
makes the integration tests fail with `Customer not found` — the original defect,
reproduced; making the evaluator accept everything fails 7 tests.

Live proof `security-review/proofs/email_ingestion_e2e.sh` runs the real app against
a throwaway IMAP server and posts three messages:

```text
ok   exactly one message was accepted (1)
ok   the other two were refused (2)
ok   the forged sender is refused for being unauthenticated
ok   the authenticated stranger is refused for being off the allow-list
ok   the vouched-for message is accepted as verified
tickets: [('Probleme de collecte', 'habitant@desgoffe.be')]
customers: ['habitant@desgoffe.be']
```

**Residual** the control trusts the receiver's `Authentication-Results`. An
installation reachable without such a receiver cannot authenticate anything, which
is why the setting is explicit and the default is to refuse rather than to guess.

## VULN-56 — An unset variable sent citizen data to a third party (T-22)

**Found** while working the last open threat. `Settings.llm_provider` defaulted to
`"openai"`, and `llm_adapter.build_llm` resolved that to a hosted endpoint with no
further question. Nothing distinguished the three things that were being
conflated:

- *where the model runs* (`llamacpp`/`ollama` inside the deployment, `openai`/
  `openrouter` outside it);
- *whether anyone agreed to it* — a data processing agreement is a contractual
  act, and the code had no place to record that one exists;
- *what actually leaves* — the agent puts ticket prose, customer names, email
  addresses and phone numbers into the model's context, and a hosted provider
  received all of it verbatim.

**Fixed** in `agentic-service`, in a new `egress.py` plus two call sites:

- the provider default is now `llamacpp`, so the absence of configuration can no
  longer mean "third party";
- `assert_egress_allowed` refuses a hosted provider unless
  `ALLOW_THIRD_PARTY_LLM=1` says so, and it is called from **both** entry points
  (`validate_llm_config`, which the two chat handlers map to a `503`, and
  `build_llm`, so a direct caller cannot route around it);
- `redact_messages` minimises what a hosted model sees — email addresses, phone
  numbers and IBANs are replaced in message content **and** in tool-call
  arguments, because `get_customer_context("habitant@desgoffe.be")` leaves in
  exactly the same way a ticket body does. The checkpoint keeps the real values,
  so the platform's own record and the tool calls against our services are
  unaffected. Local providers are never redacted: the model is inside the
  boundary, and degrading those answers would buy nothing.

**Verify** `tests/test_egress.py` (27 tests) covers classification, refusal in
both entry points, the acknowledgement, redaction of all three identifier types,
the operational text that must survive (ticket ids, ISO timestamps, amounts), and
an end-to-end model call where a hosted provider must not see the address while a
local one does. Scorecard row `VULN-56` slices each function body, so removing the
gate from one of the two call sites opens it.

In the deployed image (`docker exec`, same code and env as the service):

```
provider=llamacpp  ack=False -> allowed
provider=openai    ack=False -> refused: LLM_PROVIDER=openai sends ticket and customer data to a third party...
provider=openai    ack=True  -> allowed
provider=openrouter ack=False -> refused
```

**Residual, and why this is Partial in the threat model.** The acknowledgement is
an operator's statement, not evidence: the code cannot tell a signed DPA from a
hopeful guess. Redaction removes direct identifiers, not the prose that makes a
ticket unique, so a hosted provider still receives operational content. Both are
recorded rather than papered over — the code half of T-22 is done, the
contractual half is not code.

## VULN-57 — A Content Security Policy that allowed the thing it forbids (T-38)

**Found** by asking what the policy actually forbade. `SecurityHeadersMiddleware`
sent `script-src 'self' 'unsafe-inline' 'unsafe-eval' …`, which permits exactly
the two things a CSP exists to stop: inline `<script>` blocks and inline event
attributes (the first token), and `eval`/`Function()` (the second). With AI
output and ticket prose both reaching the DOM, the header was a control that read
as protection and enforced nothing.

**Fixed** in `ticket-masala`:

- **A per-response nonce.** `script-src 'self' 'nonce-…' <cdns>` and no
  `'unsafe-inline'`; every inline block in the fifteen views that has one carries
  `nonce="@(Context.Items["csp-nonce"])"`. A payload injected into ticket text
  cannot guess a value that changes on every response.
- **`'unsafe-eval'` removed.** Nothing in the application used it. The one place
  that needed evaluating code was htmx's `hx-on::after-request`, which compiles
  its attribute with `Function()` — the comment form now declares
  `data-reset-on-success` and `csp-init.js` performs the reset from a
  `htmx:afterRequest` listener.
- **Thirty-one inline handlers converted.** `onclick`/`onchange`/`onsubmit`
  cannot carry a nonce, so each became a `data-csp-click`/`data-csp-change`/
  `data-csp-confirm` attribute dispatched by `wwwroot/js/csp-init.js` to a
  handler the page registers on `window.cspHandlers`. Verbs that were one-liners
  (`reload`, `history.back()`, a redirect, opening another port) live in the
  dispatcher.

**A defect the conversion exposed.** The comment toolbar in `Ticket/Detail.cshtml`
called `insertFormat(...)` and `insertMention(...)`, and **no script defined
either one** — five buttons that threw `ReferenceError` on every click and had
never worked. They are implemented now (insert around the selection in
`#commentBody`).

**Verify** three layers, because each catches something the others cannot:

| Layer | What it proves |
|---|---|
| `ContentSecurityPolicyTests` (4 tests) | the header carries a per-response nonce, `script-src` has neither token, the CDNs the views actually load are still allowed, and the nonce alphabet needs no HTML escaping |
| scorecard row `VULN-57` | structural: nonce issued and base64url-encoded (with the test that pins it), no `unsafe-eval` in the emitting code, zero inline event attributes in 40+ views, zero unnonced `<script>` blocks |
| `proofs/csp_pages_check.py` | against the live stack: every declared `data-csp-*` action resolves to a registered handler, every inline block carries the response nonce, and each block parses |

Mutations: putting `'unsafe-eval'` back and reintroducing one `onclick=` each flip
`VULN-57` to OPEN; so do reverting the nonce encoding and renaming the test that
pins it. The header is issued per response, verified live (base64url, so no
character needs escaping in the attribute):

```
Content-Security-Policy: default-src 'self'; script-src 'self' 'nonce-tnDbKiUZdtB9EhvOFVKLXA' …
```

and a rendered page matches it byte for byte:

```
header: script-src 'self' 'nonce-tnDbKiUZdtB9EhvOFVKLXA'
body:   <script nonce="tnDbKiUZdtB9EhvOFVKLXA">
```

**A defect the live checker found, in the nonce itself.** The first generator used
`Convert.ToBase64String`, whose alphabet includes `+` and `/`. Razor HTML-encodes
attribute values, so whenever the nonce contained `+` — which is about one response
in three — the stamped attribute read `nonce="&#x2B;…"` and no longer matched the
header byte for byte. A browser entity-decodes the attribute before comparing, so
the policy was enforced correctly throughout; what broke was every *textual* check
of it, including this review's own checker, which failed intermittently on
`/TicketSearch`. The nonce is now `WebEncoders.Base64UrlEncode` (128 bits,
`[A-Za-z0-9_-]`), a unit test asserts the alphabet over 200 responses, and the
checker entity-decodes the attribute so it measures what a browser sees. Measured
after the change: **0/40** raw mismatches over 40 renders, against a 29% rate
before, and the live checker passes three consecutive runs.

**Two defects in the checker itself, recorded rather than quietly fixed.** It first
reported `/TicketSearch` as unnonced because `_Layout.cshtml` carries an HTML
comment containing a literal `<script>` that paired with the next real `</script>`;
comments are stripped before matching now. It then failed intermittently because a
dead session redirects to the login page, which answers **200** — so it was
measuring a page it had never rendered. That is exactly the class of defect this
review keeps finding: a check whose failure mode is a plausible-looking pass. It
now refuses to measure a login page, and it reuses its session instead of posting
the form on every run, which had been spending its own five-attempt login budget.

**Residual.** `style-src` keeps `'unsafe-inline'` on purpose: Razor and Bootstrap
emit `style=""` attributes, which no nonce can cover, and a style attribute
cannot execute script (CSS injection can exfiltrate through selectors, which is a
narrower and slower channel than script). `img-src` allows `https:`, so a payload
that reaches the DOM can still beacon out through an image URL if it can also
construct one — recorded rather than claimed otherwise.

**Addendum (found later, by accident).** The change from standard base64 to
base64url left one older assertion behind: `Middleware_emits_a_per_response_nonce`
still matched `'nonce-[A-Za-z0-9+/=]{16,}'`. A base64url nonce containing `-` or
`_` fails that class, so the test passed or failed on whether the random nonce
happened to contain neither — about half the time. It surfaced only because an
unrelated run drew the unfavourable coin. The class is now `[A-Za-z0-9_-]`.

This is the sixth time in this review that a *test* rather than the code was
wrong, and the second time a green run was luck. It is worth stating plainly: a
suite that passes 49% of the time is not a weaker signal than one that passes
100%, it is a different signal, and it is the one that teaches people to re-run
until green.

## VULN-58 — The detection chapter was advice, not code (T-70)

**Found** while closing T-13. The report carried a table of recommended alerts —
credential attack, lockout, service down, LLM cost spike — and the "known
weaknesses" table admitted "**No alert rules** (no Prometheus rules, no Grafana
contact points): nobody is told when something happens". Reading
`monitoring/prometheus/prometheus.yml` showed the sentence was generous:
there was **no `rule_files` directive at all**, so no rule had ever been
evaluated by anything. The recommendation was a paragraph in a document that
only a reader would see.

This is the review's recurring defect in its purest form — a control that exists
as prose, where the only thing that made it look present was that someone had
written it down.

**Fixed**, in three parts, because any one alone would be decorative:

- **Seven rules** in `monitoring/prometheus/alerts.yml`, written against metric
  names queried from the running Prometheus rather than assumed from a library
  README:
  `GaramaticTargetDown` (`up == 0`, 2m), `GaramaticServerErrorRate` (5xx share
  of handled requests > 5%, 5m), `GaramaticMetricsMissing`
  (`absent(...)` — the instrumentation disappearing blinds every other rule, so
  it needs its own alarm), `AuthenticationFailureSpike` (> 20 × 401 in 5m),
  `LoginFailureSpike` (password-check attempts minus successes > 5 in 15m),
  `AuthorizationDenialSpike` (> 20 × 403 in 5m) and `RateLimitSaturation`
  (> 50 × 429 in 5m).
- **The rules are loaded.** `rule_files:` in the Prometheus config, and the file
  mounted read-only in `demo/docker-compose.yml`. Verified live:
  `/api/v1/rules` lists 7 rules across 2 groups, all `health=ok`.
- **A unit test that can fail.** `monitoring/prometheus/alerts.test.yml` feeds
  synthetic counters through each expression with `promtool test rules`. Ten
  cases: each alert must fire on the shape it is written for, and three of them
  assert **no** alert below threshold — otherwise an expression like `up < 2`
  passes while being permanently on. Seven mutations (five thresholds, `up == 0`
  → `up < 2`, and `absent(request metric)` → `absent(up)`) each turn it red.

**Evidence from real traffic, not a synthetic test.** Forty unauthenticated
requests to `/api/v1/work-containers` (under the 50-token global budget, so 401s
and not 429s) produced a genuine firing alert:

```
GaramaticTargetDown          state=inactive health=ok
GaramaticServerErrorRate     state=inactive health=ok
GaramaticMetricsMissing      state=inactive health=ok
AuthenticationFailureSpike   state=firing   health=ok   value=36.16
LoginFailureSpike            state=inactive health=ok
AuthorizationDenialSpike     state=inactive health=ok
RateLimitSaturation          state=inactive health=ok
```

**Three defects found while building it, all mine.**

- The first mutation run reported all five mutations "caught" — and every one was
  the same `path '/p/alerts.yml' does not exist` error, because colima does not
  share `/tmp` with the VM. The mutations had proved nothing. Rerun from
  `$HOME`, seven of seven fail for the right reason, and the gate script now says
  "the rules file was not visible inside the container (mount, not syntax)" when
  that happens, so the next person is not misled the same way.
- `bin/pin-images.py --check` accepted three references of the form
  `python:3.11-slim@sha256:A@sha256:A`: its digest regex was anchored at the end
  of the string, so any trailing digest counted as pinned. The gate now requires
  exactly one digest and nothing after it; the three malformed references were
  deduped, and reintroducing one flips the check.
- The compose warning `SENDGRID_API_KEY is not set` is pre-existing and optional,
  noted here so it is not mistaken for fallout.

**Residual, stated rather than papered over.** Prometheus evaluates the rules and
exposes them (`/api/v1/rules`, `/api/v1/alerts`, the `ALERTS` metric), so the
detection is real and testable — but **nothing pages a human**: there is no
Alertmanager and no receiver, which is a deployment decision (where alerts go)
rather than code. The .NET exporter also carries no client-address label, so the
401 and 403 rules aggregate per service: enough to notice credential guessing,
not enough to attribute it to a source. Both are recorded in T-70's status line.

## VULN-59 — Uploads were validated by name, never by content (T-40)

**Found** immediately after VULN-48 was closed. That fix checked the extension
and stored `ContentType = file.ContentType`, i.e. the value the caller wrote into
the multipart part. Server-side validation then hung off a string the attacker
controls, and `Preview` — which chooses inline rendering from the stored type —
trusted it too. Nothing ever read the bytes.

Two consequences, both measured before the fix:

```
upload "photo.png" containing "<script>alert(1)</script>"   -> accepted (200)
stored ContentType for that file                            -> whatever the client sent
```

So the allowlist excluded `.html` while accepting a `.png` that *was* HTML, and
the field deciding how it is later served was attacker-chosen.

**Fixed** a name check is not a content check. `FileContentInspector` reads the
header and answers two questions:

- **Does the content match the extension?** PNG `89 50 4E 47…`, JPEG `FF D8 FF`,
  GIF `GIF8`, WebP `RIFF….WEBP`, PDF `%PDF-`, OOXML (`.docx`/`.xlsx`) `PK\x03\x04`,
  and text (no NUL, no control characters) for `.txt`/`.csv` only.
- **What is the true MIME type to store?** `DetectContentType` derives it from
  the bytes and the controller stores *that*, so the value `Preview` consults
  can no longer be chosen by the uploader.

Executable containers (`MZ`, `ELF`, Mach-O 32/64/fat) are refused outright,
whatever the name claims — that is the case an extension allowlist cannot see.

The text cases matter as much as the binary ones: HTML is text, so `.txt`/`.csv`
accept text and are served as `text/plain` with a download name, while every
binary extension rejects it. A `.txt` carrying NUL bytes is refused.

**Verify** `UploadAndCsrfSecurityTests` covers: matching content accepted per
format (PNG/PDF/JPEG/GIF/OOXML/text), text rejected under every binary extension,
executable signatures rejected under image, text, PDF and CSV names, binary
rejected under `.txt`, PNG bytes rejected as `.pdf`/`.docx`, and
`DetectContentType` ignoring a client that claims `text/html` for real PNG bytes.
Scorecard row `VULN-59` requires the inspector to exist, the validator to call
it, the controller to store the sniffed type, and the executable check to be
present; removing any one flips it to OPEN.

**Live**, on the rebuilt image through the portal API:

```
fake.png (HTML payload)          -> 400 "The content of 'fake.png' is plain text
                                        but the extension expects image/png"
real.png (PNG bytes, client says text/html) -> 200
/app/App_Data/Uploads/portal     -> one file, GUID.png, header 89 50 4E 47, no script markup
```

**The serving path, which the fix left behind.** Storing a sniffed type only
helps rows written *after* the change. Rows written before it carry whatever the
uploader claimed, and `Preview` chose inline rendering from that column — so a
pre-fix `photo.png` row with a stored `image/png` was still rendered on the
strength of a value nobody had verified. `Preview` and `Download` now re-derive
the type from the stored file (`DetectContentType(Stream, fileName)`), and an
extension this application does not accept is always a download, whatever the
bytes say.

Two consequences worth stating plainly: HTML content stored under a `.png` is
now served as `text/plain` — visible text, not markup — rather than as the image
the column claimed; and a `.html` attachment is a download even when its content
is plain text.

**What this is not proven against, live.** The serving path is covered by unit
tests and by four mutations (Preview on the column, Download on the column,
extension gate removed, unsanitised download name). It is *not* demonstrated over
HTTP, because no view links attachments at all — reaching `Preview` needs a
document id the UI never exposes — and the upload endpoint now refuses to create
the mismatched row the case is about. Live cover here is the upload path only.

**Correction to my own test first.** The prior accept-case sent the literal text
`data` under every allowed extension and asserted it passed — it asserted that
the defect was present, the same shape as VULN-33 and the old `system-email`
test. It now supplies real signatures per format.

**Residual** no antivirus/malware signature scan (ClamAV or a scanner API):
content-type confusion and executable smuggling are now blocked, a genuinely
malicious *valid* PDF or OOXML document is not. T-40 stays **Partial** for that.

## VULN-60 — The session had an idle timeout, not a lifetime (T-31)

**Found** while reading the cookie configuration for T-31's residual. The setup
looked reasonable and was not:

```csharp
options.ExpireTimeSpan = TimeSpan.FromHours(8);
options.SlidingExpiration = true;
```

With sliding expiration, `ExpireTimeSpan` is an **idle** timeout. Every request
renewed the cookie from now, so a session in continuous use never ended — the
8 hours described abandonment, never a maximum. A stolen cookie replayed twice a
day was therefore valid indefinitely, and the record described it as an "8 h
lifetime", which is what made it invisible.

**Fixed** with an absolute cap carried in the authentication ticket:

- `AbsoluteSessionPolicy.HasExpired(startedAt, now, lifetime)` — a pure
  decision, so the boundaries are testable without HTTP. An absent, unparsable
  or future-dated stamp is **expired**: a ticket with no bound is refused rather
  than granted one silently.
- `options.Events.OnSigningIn` stamps the sign-in instant into
  `Properties.Items`, which survive both sliding renewal and the
  security-stamp refresh — a claim would have been regenerated and reset the
  clock.
- `options.Events.OnValidatePrincipal` refuses anything past the cap and clears
  the cookie with `SignOutAsync`.
- Configurable through `Session:AbsoluteLifetimeMinutes` (default 720 = 12 h,
  surfaced in `appsettings.json`). A malformed value falls back to the default
  rather than throwing at startup or lifting the cap.

**Verify** two suites, because the halves fail differently.
`AbsoluteSessionTests` covers the decision — inside, just past, absent,
unparsable, future-dated, and a malformed configured lifetime.
`AbsoluteSessionWiringTests` reads the options the **application** registered for
`IdentityConstants.ApplicationScheme` and drives the real events, because a
correct function wired to nothing leaves every session unbounded. Live sessions
minted before this change carry no stamp and are refused once, which is the
intended fail-closed behaviour.

Scorecard row `VULN-60` slices the `ConfigureApplicationCookie` block and the
`OnValidatePrincipal` block rather than grepping the file, and pins the bodies of
both refusal branches. Four mutations flip it: unregistering
`OnValidatePrincipal`, computing the cap without enforcing it, and making either
guard return `false`. The first attempt at the row grepped the guard's *name* and
stayed CLOSED with `return false;` inside it — the name-not-property defect, in
the row written to catch it; that is why the bodies are pinned now.

**Residual (T-31 stays Partial)** `SameSite=Lax` is unchanged: `Strict` breaks
the first navigation of the mailed magic link, which is a UX decision, not a
patch. `Secure` is `Always` in Production and `SameAsRequest` elsewhere, so
behind the tunnel the browser-facing hop is HTTPS while the app still sees HTTP
until the proxy is named in `ForwardedHeaders:KnownProxies`.

**A trap worth naming.** While mutation-testing I restored a file with
`git checkout -- <file>`, which reverts to **HEAD** — and the change under test
was uncommitted, so it silently deleted the wiring the tests were measuring. The
baseline then failed and looked like a defect in the new code. Mutations are now
restored from an explicit backup and verified byte-identical, which is the reason
the log below says so.

## VULN-61 — A cookie set `Lax` for a link that belongs to another cookie (T-31)

**Found** while looking for a way to close T-31's last codeable residual. The
record said `SameSite=Strict` was impossible because "a `Strict` cookie is not
sent on the first navigation from a mail client, which breaks the magic link". That
is true of **`portal_session`** — the cookie the mailed link actually sets — and it
was never true of the Identity application cookie, which is issued by a same-site
form POST at `/Identity/Account/Login`.

Two facts settle it, both read from the code rather than assumed:

- the magic link's verify endpoint appends `portal_session`, not the application
  cookie (`PortalsApiController`, `Response.Cookies.Append(SessionCookieName, …)`);
- **no external identity provider is registered** — `AddGoogle`/`AddMicrosoft`/
  `AddOpenIdConnect` appear nowhere, so `GetExternalAuthenticationSchemesAsync()`
  returns an empty list and no cross-site sign-in path exists. The scaffolded
  external-login *pages* are dead code without a provider.

**Fixed** the staff cookie is `SameSite=Strict`. The portal cookie stays `Lax`,
and now says why in the code: the citizen's first request genuinely arrives by
clicking a link in a mail client, and the redirect that follows inherits that
initiator's site, so `Strict` would leave them appearing signed out on arrival.

**The cost, stated rather than discovered later** a deep link to a staff page
followed from an email or another site arrives with no cookie, so the first
request shows the login page and the second works. That is the trade-off this
setting buys, and it is written next to the setting.

**Verify** `SameSiteWiringTests` reads the options the application registered for
`IdentityConstants.ApplicationScheme` and asserts `Strict` plus `HttpOnly`, because
a value in the source that nothing binds is this review's recurring defect.
Scorecard row `VULN-61` asserts the exact values on both cookies, and refuses to
pass if an external provider is registered while the staff cookie is `Strict` —
that combination would be a functional break rather than a trade-off. Three
mutations flip it: staff cookie back to `Lax`, portal cookie tightened to
`Strict`, and a provider registered under a `Strict` cookie.

**Live** the rebuilt container answers the login POST with `302` and

```
Set-Cookie: .AspNetCore.Identity.Application=…; path=/; samesite=strict; httponly
```

and `agent_delegation_e2e.sh` passes **21/21** against it, so no server-side flow
depended on `Lax`. SameSite is enforced by browsers, not servers: curl cannot
demonstrate a cross-site navigation either way, so that half rests on the
reasoning above plus the assertion on the configured value.

## VULN-62 — An empty allow-list that allowed everything (T-71)

**Found** while trying to close T-31's last residual. The question was whether
naming a proxy in `ForwardedHeaders:KnownProxies` produces a `Secure` cookie; the
answer was yes, and the control asked about turned out not to be the one in force.

The code cleared both trust lists and said why:

```csharp
// Trusting every proxy (or the implicit loopback default) would let any caller set
// X-Forwarded-For and pick its own partition …
options.KnownIPNetworks.Clear();
options.KnownProxies.Clear();
```

Measured against the running app, with `X-Forwarded-For: 203.0.113.7` and the
address the application logs for itself:

| Trust list | Address the app saw |
|---|---|
| nothing named | **203.0.113.7** |
| `127.0.0.1` named | 203.0.113.7 |
| `192.0.2.9` named | 127.0.0.1 |

With both lists empty the middleware does not check the peer at all. An empty
list is the *absence* of a restriction, not a restriction to nothing, so the
shipped default trusted every caller. Every partitioned limiter keys on that
address — `login` (5 per 15 min), `write` (30 per 5 min), `ai`, and the global
budget — so the protection against credential stuffing and flooding was evadable
by adding one header.

**Fixed** with a rule rather than a value: no named proxy means
`ForwardedHeaders.None`. A named proxy enables the feature and is the only peer
whose headers are read. An entry that is not an IP address is skipped, which
narrows trust rather than widening it, and does not stop the app from starting.

**Verify** `ForwardedHeaderDisableTests` pins the four states: nothing named
disables the feature, a named proxy enables it and trusts only that address, an
unusable entry leaves it off, and the parser keeps valid entries while dropping
the rest. `../proofs/forwarded_header_trust.sh` measures the three cells above on
the running application. Scorecard row `VULN-62` slices the branch that runs when
the list is empty and requires `ForwardedHeaders.None` inside it; mutating that
away, or making the branch unreachable, flips the row.

**Why an earlier wave said the opposite.** That wave spent a staff member's
`write` budget and concluded a forged `X-Forwarded-For` did not escape it. True
and irrelevant: when the caller is signed in, that limiter partitions by *user
id*, so the address never entered the key. The claim was measured on a limiter
that could not observe the property it was cited for. Section 23 of
`security-review/proofs/RUNTIME.md` records the correction.

**Correction to this finding's own draft** my first scorecard row for it passed
while the permissive default was restored, because I asserted the presence of
`ForwardedHeaders.None` anywhere in the file. It now slices the empty-list branch,
and both mutations fail.

## VULN-63 — An open mail relay on a published port (T-72)

**Found** by reading `mailing-service/src/MailingService/Program.cs` after the template
question, in a service the review had only ever scanned as a container and a dependency
graph. Routes:

```csharp
app.MapPost("/send", async (EmailSendEvent request, EmailService emailService, ...) =>
{
    await emailService.SendEmailAsync(request.ToEmail, request.Subject, request.BodyHtml);
    ...
});
```

No `[Authorize]`, no key, no address validation — and `demo/docker-compose.yml` publishes
`8087:8080` on every interface. Measured against the running stack:

```
anonymous   -> 200 {"status":"sent","to":"victim@elsewhere.example"}
Mailhog     -> To: victim@elsewhere.example  Subject: Your account is locked
```

The recipient, the subject and the HTML are all caller-chosen, and the mail leaves under
this service's configured `SendGrid:FromEmail` — the same verified sender a municipality
uses for real notifications. With a SendGrid key present, which
`integration-tests/docker/docker-compose.test.yml` sets by default, that is an open relay
from a trusted domain: phishing and spam credited to the organisation, and account
suspension from the provider.

### Fixed

- `POST /send` requires `Authorization: Bearer $MAILING_SEND_TOKEN`, compared fixed-time
  against the environment variable. Unset means refuse, never "serve everyone".
- The check sits **inside** the route and **before** the send, so the property is the
  ordering and not the presence of a line.
- The route now logs who asked for what, returns `400` for a rejected message and `502` for
  a failed send, instead of answering `202 queued` after catching an exception.
- `MAILING_SEND_TOKEN` is generated by `make secrets`, required by `:?` in both compose
  files, and presented by the integration test that uses the endpoint.
- The `/metrics` guard was refactored onto the same `SharedToken` helper, which tightened
  it: the scheme is now required, so the token cannot arrive under another scheme.

**Verify** `bin/check-mail-send-auth.py` asserts the guard is inside the route, runs before
the send, and that both compose files make the variable mandatory; it is called by `just sec`
and by scorecard row `VULN-63`. Measured live: anonymous `401`, wrong token `401`, correct
token `200`, and `/metrics` `401`/`200` with the scrape still `up` in Prometheus.
`mailing-service/tests/MailingService.Tests` covers the token helper, including the unset
and empty cases.

## VULN-64 — Email HTML built from unescaped event data (T-73)

**Found** on the same read. `EmailTemplateService` builds all seven templates with string
interpolation, and the values arrive from broker events:

```csharp
description = ticket.Title;                                   // ticket-masala, from citizen input
...
<p><strong>Description:</strong> {description}</p>             // into the HTML body
```

For a portal submission `Ticket.CreateFromPortal` sets the title from the citizen's own
description (first 50 characters), and
`DomainEvents/DomainEventContractMapper` publishes it as `description` on
`ticket.created`. So a description of `<img src=x onerror=alert(1)>` — or a 41-character
`<a href="https://evil.example">ICI</a>` — became markup in a notification sent from the
service's verified sender. The same system's Python composer in `agentic-service` calls
`html.escape` on every field; the C# path never did, which is the asymmetry that makes
this a defect rather than a design choice.

### Fixed

Every string parameter of every builder is HTML-encoded with
`HtmlEncoder.Default.Encode` before it reaches the template. Date, decimal and integer
parameters are untouched.

**Verify** `bin/check-mail-template-escaping.py` parses the file and requires an encoding
binding for each string parameter of each builder — 25 parameters across 7 methods — so a
new template with a raw value fails the check. Measured end to end through the broker: a
`ticket.created` event carrying `<img src=x onerror=alert(1)>` produced a delivered mail
whose body reads `Description: &lt;img src=x onerror=alert(1)&gt;`.

**Also true, and worth stating:** this service had **no test project at all** before this
change. That is why both defects survived ten waves of review: they live in a worker with
no HTTP surface the scanners reached and no suite to fail. `MailingService.Tests` now
exists — 51 tests, and six mutations in `proofs/mutation-vuln-63-64.sh` showing each
guard can fail. One of those mutations found a defect in the tests themselves: they
pushed the payload through only some parameters, so removing the encoding of `priority`
left every test green. Each template is now exercised once per string parameter.

**Residual** — recorded, not closed: `email.send` still carries recipient, subject and body
across the broker with only the broker's shared credentials as the gate, so any publisher
holding them can mail an arbitrary address without touching `POST /send`. Per-service
broker accounts would make that a real boundary; T-72 stays **Partial** for it.

## VULN-65 — One ticket, three invoices (T-74)

**Found** by reading what happens between the deduplication check and the Odoo call, in a
service whose orchestration had no tests (VULN-66).

`TicketResolvedConsumer.OnMessageReceived` starts a task per delivery:

```csharp
var task = ProcessMessageAsync(sender, ea, ct)
    .ContinueWith(_ => _activeTasks.TryRemove(taskId, out var _), ...);
```

and `InvoiceStateMachine` then does:

```csharp
var existing = await _processedTicketStore.FindProcessedTicketAsync(ticket.TicketId);
if (existing?.Success == true) return AlreadyExists;

var result = await _odoo.CreateInvoiceAsync(...);   // searches Odoo by ref, then creates
```

Both steps are check-then-act. Two deliveries of the same ticket can run concurrently —
RabbitMQ redelivers on a nack, a timeout or a connection drop, and the first copy may
still be in flight — and Odoo has no unique constraint on the `ref` field the orphan
recovery searches. Measured with a fake Odoo that separates the lookup from the creation
the way two network calls do:

```
3 concurrent deliveries, no gate  -> 3 invoices
3 concurrent deliveries, gate     -> 1 invoice
```

With `AutoPostInvoices` on (the shipped default) those are posted, numbered entries for
one resolution. Reversing one needs a credit note, and the citizen has already been
mailed each invoice.

### Fixed

`TicketGate` serialises work per ticket id — refcounted so the dictionary does not grow
with every ticket the service has ever seen — and `StartForResolvedTicketAsync` takes it
before the deduplication check. Different tickets still run in parallel (a test measures
that: three tickets with a 200 ms create each finish well under three delays).

**Residual, stated rather than implied:** the gate is per process. Two replicas would
still race; the real boundary is a unique constraint on `ref` in Odoo, or a shared lease.

**Verify** `proofs/mutation-odoo-money-path.sh` M1 (removing the gate gives three
invoices), `bin/check-odoo-money-path.py --id VULN-65` in `just sec`, and
`DuplicateInvoiceRaceTests`. Live evidence: `proofs/odoo-money-path-live.txt`.

## VULN-66 — A test suite that had not compiled since June (T-75)

`FakeInvoiceRepository` implements `IProcessedTicketStore`, `IPendingInvoiceStore` and
`IDeadLetterStore`. In June `IPendingInvoiceStore` gained
`FindPendingInvoiceByTicketIdAsync` and `FindPendingInvoicesByCustomerEmailAsync`
(commit `4eb28e6`) and the fake was never updated, so:

```
error CS0535: 'FakeInvoiceRepository' does not implement interface member
              'IPendingInvoiceStore.FindPendingInvoiceByTicketIdAsync(string)'
```

Confirmed against unmodified `HEAD` in a throwaway worktree, not inferred. Consequences:
`dotnet test` failed at *build* time, so no test in the project has run for six months;
the service's own `.github/workflows/ci.yml` runs that command but the repository's CI is
local (`just ci`), which did not include this project; and nothing constructed
`InvoiceStateMachine`, so the money path had no tests at all. That is why VULN-65 and
VULN-67 survived in a service that documents itself as idempotent.

**Fixed** by implementing the two members, and then by attending to what the newly
running suite said: three `OdooMetadataServiceTests` failed because they predate the
income-account lookup and never set up `account.account`, so Moq answered `null` and the
loader dereferenced it. The tests were fixed (with the missing setup) rather than the
production code being padded to satisfy a mock; `IOdooRpcPort.SearchReadAsync` now states
in its contract that it returns an empty list, never `null`.

**Verify** `bin/check-odoo-tests-build.sh` (in `just sec` and scorecard row `VULN-66`)
compiles and runs the suite, and reports failure — not success — when no SDK is present.
Mutation M6 in `proofs/mutation-odoo-money-path.sh` restores the June breakage and the
gate fails.

**One flake in the gate itself, recorded.** The first scorecard run after wiring the row
reported `VULN-66 OPEN` while nothing was wrong: a concurrent `dotnet` invocation held the
output directory. The gate now fails immediately on a compile error (`error CS`) and
retries once on anything else, because a gate that flaps is one people learn to ignore —
and this gate is the only thing proving the suite still runs. Verified stable across three
consecutive scorecard runs, and still failing on a real compile error.

## VULN-67 — The invoice boundary took whatever money it was told (T-76)

Amounts arrive on a broker message. `CreateInvoiceAsync` built the lines straight from
them and `AutoPostInvoices` defaults to `true`, so the message became a posted, numbered
invoice with no range check anywhere: a negative unit price, a zero total, `vat_rate: 5`
(a percentage where a fraction is expected) or four extra zeroes.

The demo's own seeder publishes `ticket.resolved` with `amount: ticket.billable_amount || 0`,
so every seeded resolution also produced a **€0 posted invoice** — junk in the ledger.

### Fixed

`InvoiceRequestValidation` refuses: empty/oversized/control-character ticket id, missing
description, non-positive quantity, negative unit price, VAT outside `0..1`, non-positive
totals and a total above `Odoo:MaxInvoiceAmount` (default 1,000,000, configurable). It runs
at the top of `CreateInvoiceAsync`, before the orphan lookup, so a refused request never
becomes an RPC.

Zero is treated separately from malformed: `InvoiceWorkflowState.NothingToInvoice` is an
ordinary acknowledgement, while a negative amount falls through to the validator, is
refused, and dead-letters where an operator sees it. A first version used `<= 0` for the
short-circuit, which swallowed negative amounts as "nothing to bill" — one of the new
tests caught it before the change was committed.

**Verify** live on the running stack (`proofs/odoo-money-path-live.txt`): amount `0` →
`nothing to invoice`, `150.00` → `Created Odoo invoice 25 ... status: posted`, `-75.00` →
`Refusing to invoice: unit price -75.0 is negative`, `Added ticket WS-NEG-1 to DLQ`.
Mutations M2–M4 flip scorecard row `VULN-67`.

## VULN-68 — Retryability by matching words (T-77)

```csharp
private static bool IsRetryableError(OdooException ex)
{
    var message = ex.Message.ToLowerInvariant();
    if (message.Contains("timeout") || message.Contains("connection") || ...) return true;
```

`OdooClient` throws `$"Odoo error: {errorMessage} (Code: {errorCode})"` — the message
carries text the remote system writes. So a deterministic rejection whose text mentions a
connection was retried three times, while a transient failure described in other words was
dead-lettered as permanent. The only site that genuinely knows is the circuit breaker,
which wraps a `BrokenCircuitException`.

### Fixed

`OdooException.Retryable` is set by the thrower; the circuit breaker sets it, everything
else defaults to `false` (dead-letter where a person sees it, rather than cycling). The
state machine reads the flag and inspects no text.

**Verify** `RetryClassificationTests` pins both directions: a deterministic rejection
mentioning a connection is **not** retried, and a transient failure worded plainly **is**.
Mutation M5 (restoring the word list) fails three tests and flips row `VULN-68`.

## VULN-69 — The static half of masala-web shipped with no security header (T-78)

The site is an nginx image serving a built Vite bundle, so the reviewable surface is the
server config. `/` answered with `X-Frame-Options`, `nosniff` and `X-XSS-Protection`;
`/assets/main-*.js` answered with **none of them**, measured on the running container:

```
GET /                      -> X-Frame-Options, X-Content-Type-Options, X-XSS-Protection
GET /assets/main-DgZSyuTM.js -> (nothing)
```

The cause is a property of nginx that reads as a detail: a `location` that sets **any**
`add_header` replaces the whole inherited set instead of merging with it. The cache
location existed to add `Cache-Control`, so it silently removed every server-level header
for exactly the responses that carry the site's JavaScript and CSS. The portal hit the same
trap in VULN-23; nobody had looked at this service.

The site also had no CSP, no `Referrer-Policy`, no `Permissions-Policy`, no HSTS, and
published `nginx/1.27.5` in the `Server` header.

### Fixed

Every header is now repeated in the location that declares one of its own, `server_tokens
off` is set, and the full set is present at server level. `location /health` used
`add_header Content-Type text/plain` — the same defect in miniature, found by the new
checker, not by reading — and now uses `default_type`, which sets the type without
affecting inherited headers.

A second, unrelated defect surfaced while editing the same file: `404.html` linked
`/assets/index.css`, which nothing has ever built, so the 404 page shipped unstyled and
requested a stylesheet that 404s. It now links the compiled stylesheet like the other pages.

**Verify** `python3 bin/check-web-headers.py --id VULN-69` — parses the config, requires
the server-level set in every location that declares a header, and fails if the number of
location blocks it parsed differs from the number declared (a checker that reads a subset
must not report CLOSED). Six mutations flip these rows, including removing one
`add_header` from the asset location and restoring the `/health` shadowing.

## VULN-70 — An unpinned compiler and four unpinned scripts on a published page (T-79)

`config-viewer.html` is a build input (`vite.config.js` lists it), so it ships and is
reachable at `/config-viewer.html` on the demo. It loaded:

```
cdn.tailwindcss.com/ajax/libs...            <script src="https://cdn.tailwindcss.com">   (no version, no integrity)
cdnjs .../prism/1.29.0/prism.min.js         version-pinned, no integrity
cdnjs .../prism/1.29.0/components/...js     version-pinned, no integrity
cdnjs .../font-awesome/6.5.1/css/all.css    version-pinned, no integrity
cdnjs .../prism/1.29.0/themes/...css        version-pinned, no integrity
```

`cdn.tailwindcss.com` is not a versioned asset — it is a JIT compiler that runs in the
visitor's browser. Whatever that host serves executes with the page's origin, and the site
had no CSP to constrain where a script may come from. That is the supply-chain shape the
report already argues against elsewhere, on the one service nobody had opened.

The viewer's logic and its single `onclick` were inline, which is what forces
`script-src 'unsafe-inline'`; 11 more inline handlers sat in `src/partials/nav.hbs`.

### Fixed

- Tailwind is compiled at build time (`/src/input.css`, with the `slate.850/900/950` steps
  the inline config used to declare moved into `tailwind.config.js`); the CDN tag is gone.
- Viewer logic moved to `src/config-viewer.js`; the copy button uses `data-copy-json`.
- The 11 nav handlers became `data-set-lang` / `data-set-theme`, handled by one delegated
  listener in `main.js`. The `window.setTheme` / `window.setLang` globals existed only to
  serve inline handlers and are removed.
- Every cdnjs resource carries `integrity="sha384-…"` and `crossorigin="anonymous"`.
  Invariance was tested before pinning them: each file was fetched with a browser
  User-Agent and with `curl`, and each pair was byte-identical — SRI on a resource that
  varies by UA fails closed and would have broken the page.
- The CSP is now `script-src 'self' https://cdnjs.cloudflare.com` with **no**
  `'unsafe-inline'`; `style-src` keeps one, because the pages legitimately use `<style>`
  blocks and `style=` attributes (the same choice the portal's policy documents).

**Verify** `python3 bin/check-web-headers.py --id VULN-70`, plus `npm test` in
`masala-web`: 29 tests, including a structural suite that fails on any inline `<script>`,
any `on*` handler, any Tailwind CDN tag, or any cdnjs resource without SRI. Its first
version matched the *text* `cdn.tailwindcss.com` and failed on the comment explaining the
removal — the check now matches the tag.

## VULN-71 — garamatic-web served no security headers at all (T-80)

The image copies a `nginx.conf` that declared no header of any kind and no
`server_tokens`, so every response carried the nginx version and nothing else. There is no
server-side code in this service (23 files: HTML, CSS, one client script), and the script
writes only to `textContent` and static `innerHTML` strings, so the exposure was the
missing controls rather than an exploitable path.

### Fixed

The full set is applied at server level — no location sets `add_header`, so nothing can
shadow it — with `server_tokens off`, and the 50x page is `internal` rather than served on
request.

**Verify** `python3 bin/check-web-headers.py --id VULN-71`; live, `GET /` and
`GET /script.js` both return the header set and `Server: nginx`. The page's script was run
under the policy in headless Chromium: `#uptime` filled (`UPTIME: 805d 19:55:15`) and no
CSP violation was logged.

## VULN-72 — One broker credential for eleven services (T-72)

The stack had per-service HTTP credentials and a single AMQP account. Every one of
`ticket-masala`, `gatekeeper-api`, `mailing-service`, `odoo-integration`, the three agentic
containers, the seeder and the two heartbeat containers connected as `garamatic`, so the
broker could answer "is this caller authenticated?" and never "is this caller allowed?".

The consequence is not theoretical. `mailing.queue` is bound to `email.send`, so anything
holding the credential could send arbitrary mail under the transactional-mail identity —
the same harm VULN-63 closed at the HTTP route, one layer down. `odoo-bridge` is bound to
`event.invoice.create_requested`, and `AutoPostInvoices` is on, so a forged event becomes a
posted invoice.

### Fixed

`demo/rabbitmq/init-permissions.sh` creates one account per service (fixed username,
generated password from `make secrets`) and grants three things per account:

- `configure` — the exchanges and queues that service declares;
- `write` — the exchanges it publishes to **and its own queues**, because binding a queue
  is a write to that queue (measured: without this, every `QueueBind` failed with
  `ACCESS_REFUSED - write access to queue 'mailing.deadletter'`);
- `read` — its own queues and the exchanges it binds to (binding also needs read on the
  exchange: `ACCESS_REFUSED - read access to exchange 'event_exchange.dlx'`).

`write` alone cannot restrict *which* routing key is published, so the publish authority
comes from topic permissions, pinned per service:
`ticket-masala → ^event\.(ticket|email)\..*$`, `odoo-bridge → ^event\.(invoice|payment)\..*$`,
`agentic → email.send + event\.{ticket,invoice,payment}\.*`,
`mailing → its own keys`, `heartbeat → heartbeat` only, `gatekeeper → ^event\.(ticket|invoice|payment)\..*$`.
The seeder, which only prints the management URL, gets the `monitoring` tag and deny-all.

Measured live (`proofs/broker_grants_live.sh`, 8/8):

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

and the flows still run: an ingestion POST through the gatekeeper (`202`) produced mail in
Mailhog and was consumed by `mailing.queue`, `ticketmasala.ticket.created`, `odoo-bridge`
and `agentic_consumer`.

### Residual, stated rather than hidden

The gatekeeper is an ingestion relay: it maps an arbitrary `eventType` from its request
body onto `event.{type}`, so it legitimately publishes the three namespaces it validates
(`ticket`, `invoice`, `payment`). It was therefore still able to forge any of those, which is
a property of the ingestion API rather than of the credential. **That residual is VULN-74**,
closed in the following wave: the API now accepts a declared set of event types instead of
"anything", and the broker pattern above was narrowed to exactly that set.

**Verify** `python3 bin/check-broker-grants.py` (offline: no service may hold the operator
account, every publishing account must have a topic permission, the seeder's applied
call must be deny-all, and the broker must actually execute the grant script) plus
`security-review/proofs/broker_grants_live.sh`. Four mutations flip the checker; two of
them initially *did not* — it read the seeder's deny-all from the table rather than the
call that applies it, and it accepted a comment mentioning the script as proof the broker
runs it.

## VULN-73 — The portal published a machine credential (T-81)

`portal/nginx.conf` carried a catch-all `location /api/` that proxied to the gatekeeper and
set the credential for the caller:

```nginx
location /api/ {
    set $gatekeeper http://gatekeeper-api:8080;
    proxy_pass $gatekeeper;
    proxy_set_header X-Api-Key "${GATEKEEPER_API_KEY}";
}
```

It was written "to avoid CORS", and it made a citizen-facing web server an authentication
elevator: the gatekeeper accepted the request because nginx had authenticated *itself*, and
the caller never supplied anything. Measured on the running stack:

```text
POST http://localhost:8093/api/ingest   (anonymous)  -> 202
POST http://localhost:8086/api/ingest   (anonymous)  -> 401
```

and four seconds later Mailhog held two messages for the address in the payload —
`Payment Received - Invoice #INV-PROBE-1` from mailing-service and a second from the Python
composer. That is VULN-63's harm (an open mail relay) reached through a second door, this
one needing no credential at all, for any caller who could reach the published port. The
SPA never used the route: it calls `/api/portal/*` only.

### Fixed

The proxy is gone, the key is no longer in the container's environment, `NGINX_ENVSUBST_FILTER`
names only `PORTAL_SECRET`, and `portal/05-validate-env.sh` requires only that. `location ^~
/api/` now answers **404** rather than letting the SPA fallback return `index.html` with a
`200` — a caller can tell "not here" from "the app served a page". Machine ingestion is
reached on the gatekeeper's own port with its own key, which is what `demo/docs/DEMO-FLOW.md`
now documents.

Measured after: anonymous `/api/ingest` `404`, `/` `200`, `/api/portal/tickets` `401` (the
session control, unchanged), and no payment mail to the probe address.

**Verify** `python3 bin/check-ingestion-boundary.py --id VULN-73` and
`security-review/proofs/ingestion_boundary.sh`.

## VULN-74 — The ingestion endpoint accepted any event type (T-82)

`GatekeeperApi` read `event_type` from the caller, formatted `event.{event_type}` and
published it. Unknown types were deliberately passed through "for forward-compatibility", so
the endpoint was a generic relay into a money path: a holder of the machine key could assert
`payment.received` or `invoice.created` — facts only the ERP and the payment provider can
know — with any recipient, amount or invoice id, and mailing-service would deliver them under
the transactional identity.

### Fixed

`Gatekeeper:AllowedEventTypes` declares the accepted set, and anything else is refused:

```json
{"error":"event_type 'payment.refunded' is not accepted by this ingestion endpoint",
 "accepted":["email.send","invoice.create_requested","invoice.created","invoice.overdue",
             "payment.received","ticket.assigned","ticket.created","ticket.resolved","user.created"]}
```

Three properties beyond "there is a list":

- **Absent configuration means the intake contract** — `ticket.created`, `ticket.resolved` —
  not "everything"; measured by running the same image with no override, where
  `payment.received` → `400` and `ticket.created` → `202`.
- **Absent and empty are distinguished.** A present-but-empty setting refuses everything
  instead of silently falling back to the default, so a typo in a deployment fails closed.
  The first version of the checker asserted only that the literal `configuredEventTypes is
  null` appeared, which stays true when the assignment is coalesced with `?? ""`; it now
  asserts the value reaches the ternary uncoalesced.
- **The legacy `template`+`data` shape is bound too.** It always publishes `ticket.created`,
  so it is refused when that type is not accepted — otherwise the contract had a side door.

The demo and integration profiles **widen the list explicitly** (the demo has no payment
provider or ERP producing events, so the seeder stands in for them), and the broker's topic
permission for the gatekeeper is now the exact alternation of that list instead of
`^event\.(ticket|invoice|payment)\..*$`. `bin/check-broker-grants.py` compares the two and
fails if either drifts, so the API contract and the publish authority cannot disagree.

**Verify** `python3 bin/check-ingestion-boundary.py --id VULN-74`,
`python3 bin/check-broker-grants.py`, and `security-review/proofs/ingestion_boundary.sh`.

## VULN-75 — The integration harness could not start (T-83)

`make test` has been printing this, and it reads like infrastructure rather than like a broken
gate:

```text
Container garamatic_odoo_test Error dependency odoo failed to start
Container garamatic_integration_runner not started: condition "service_healthy" of service "odoo" not met
make: *** [test] Error 1
```

The healthcheck was `["CMD", "wget", "-qO-", "http://localhost:8069/"]` and the `odoo:17`
image has no `wget`:

```text
$ docker exec garamatic_odoo_test sh -c 'command -v wget; command -v curl; command -v python3'
/usr/bin/curl
/usr/bin/python3
```

So the probe could never succeed, `integration_runner` was never started, and **no test in
that suite has executed** — while the summary line looked like a dependency problem. Underneath
it sat a second defect: `ticket-masala` and `gatekeeper-api` were given `RabbitMQ__HostName`
and no credentials, so the connector fell back to `guest`, which RabbitMQ refuses from another
container. Even with the healthcheck fixed, nothing could publish:

```text
RabbitMQ.Client.Exceptions.BrokerUnreachableException ... guest
✗ should accept invoice.create_requested event
```

Both are visible in the compose file, which is what `bin/check-integration-harness.py` reads:
a healthcheck may not call a binary its image does not have, and a service told *where* the
broker is must be told *who* it is. Two mutations flip it (restore `wget`; drop the
gatekeeper's credentials).

## VULN-76 — The suite's assertions drifted from the hardened services (T-84)

With the harness fixed, the suite ran for the first time in this review:
**112 passed, 13 failed, 6 of 10 suites green.** Every failure is a premise that a security
fix changed, not a regression from this wave:

| Failing assertion(s) | Cause |
|---|---|
| `should retrieve created ticket` (HTTP 401) | the shared API key no longer reads tickets — VULN-50 made a key-only caller a `Service` principal with one projection endpoint |
| `should create a ticket / list tickets / send email via agentic API`, `should retrieve customer context`, `should list tickets for customer` (503) | agentic's tool calls need a delegated subject; the harness supplies none |
| `Step 3: Support agent can view and update ticket` (400) | the update path now requires an antiforgery token (VULN-49) |
| `should return API information or 404`, `should have API endpoints accessible`, `should handle unknown endpoints gracefully` | assert HTML/404 shapes that the SPA fallback changed |

None of these is about event-type acceptance: **every ingestion assertion now passes**, including
`payment.received`, `invoice.*` and `user.created` through the gatekeeper, which is what
VULN-74's contract change touched. The suite itself is the finding: it encodes behaviour that
security work intentionally removed, and nobody saw it drift because it could not run. It stays
**open** — closing it means updating the harness to mint a delegated identity and to send the
tokens the hardened routes require, not editing assertions until they pass.

## Cold-broker addendum to VULN-72 (T-85)

This carried the heading `## VULN-77` while having no summary row — a phantom finding id that the
register checker could not see, because it verifies that every *row* has a detail section and not
that every section has a row. The content belongs to VULN-72's grant table, so it is titled as an
addendum and VULN-77 is free for a real finding.

After the harness work, `make up` from a clean broker left `odoo-integration` exiting:

```text
ACCESS_REFUSED - write access to exchange 'event_exchange.dlx' in vhost '/' refused for user 'odoo-bridge'
QueueDeclareAsync ... TicketResolvedConsumer.ExecuteAsync
The HostOptions.BackgroundServiceExceptionBehavior is configured to StopHost
```

Declaring a queue whose `x-dead-letter-exchange` is `event_exchange.dlx` needs **write on that
exchange**, and the `odoo-bridge` grant listed only `event_exchange` — so the worker died
declaring its own queue, `make up` failed on the health condition, and `odoo-bridge` was never
present in the queue list (`odoo-bridge.dlq` existed; `odoo-bridge` did not).

VULN-72's live proof could not see this: it ran against a **warm** broker where the queues had
already been declared, so every consumer connected and every denial held. The defect only exists
at first boot. The grant now includes `event_exchange\.dlx` and `event_exchange\.retry.*`, and
`make up` from a recreated broker brings `odoo-bridge` up healthy with the queue present.

The lesson generalises past this row: an authorisation proof run against warm state tests the
authorisation, not the bootstrap. Recorded so the next cold-start verification is not skipped.

## VULN-77 — The agent's REST routes shed the caller's identity (T-86)

AI-03 taught the agent to speak *for* a staff member: `AgentProxyController` mints
a short-lived token, the agent forwards it, and `ApiKeyAuthenticationHandler` reads
the subject out of it. It bound that token on the chat, thread and approval
handlers — and nowhere else. Every other route that reaches ticket-masala
forwarded nothing, so the ticket API answered as a bare `Service` principal, which
`[Authorize(Roles = "Admin,Employee")]` refuses:

```text
GET /api/v1/work-items/93dee414-…          403   ApiKey was forbidden
GET /customers/agentic-wf@example.com/context   502
```

So `/tickets`, `/tickets/{id}`, `/tickets/{id}/resolve` and
`/customers/{email}/context` were dead for the staff member they exist to serve.
The unit suite could not see it — it stubs the ticket client, so no HTTP hop ever
happened — and the integration suite could not see it either, because it
authenticated with the pre-AI-03 model (that is VULN-76, and the two masked each
other).

The first fix bound the token handler by handler and missed `api_create_invoice`,
which reaches the ticket API through `get_ticket` and answered 502 for the same
reason. Enumerating the callers was the mistake; the binding moved to a
request-scoped middleware, which a new route inherits and nobody has to remember.
It forwards the token and nothing else: this service cannot read it.

Measured on the rebuilt container, `/tickets` and `/customers/{email}/context`
answer **200** with a delegated identity and **502** key-only — the fail-closed
direction, since the event consumer has no person behind it.

## VULN-78 — A domain refusal was reported as a server fault (T-87)

Resolving a ticket in `Pending` threw, and the caller saw:

```text
POST /api/v1/work-items/{id}/resolve   500   INTERNAL_ERROR
DomainException: Cannot transition ticket from Pending to Completed.
```

Three things were wrong, and only the first was visible:

- `DomainException` — what the aggregate actually throws — had **no arm** in the
  error mapping. `DomainRuleException` did, which is a *different* class.
- The mapping itself was **dead**. `AddExceptionHandler<GlobalExceptionHandler>()`
  registers an `IExceptionHandler`, but the pipeline calls
  `UseExceptionHandler("/Home/Error")`, which re-executes a Razor page. That page
  knew three exception types and always returned **HTML** — an API caller got an
  HTML body with a 500.
- Both paths logged the refusal at **Error**, so a client's mistake paged somebody
  and buried the faults that mattered.

There is now one table (`ApiErrorMapping`) that both the registered handler and
the page read, and the page answers JSON to an API request and the HTML view to a
browser. `DomainException` → **409 Conflict**, `DomainRuleException` → 422,
unmapped exceptions keep 500 and never carry their message or type. Client errors
log at Warning.

## VULN-79 — Two error branches, one of them never fixed (T-88)

The gateway mapper had two translation paths. The `UpstreamError` branch used
`_gateway_status_for` (400/404/409/422 mirrored). The raw `httpx.HTTPStatusError`
branch answered **502 for every upstream status**. `queue_invoice` reaches the
ticket API through the second one, so:

```text
POST /invoices/{unknown-ticket}   502   upstream_status=404
```

A caller — and, in production, a retry policy — treats 502 as worth retrying, so
"this ticket does not exist" would be retried indefinitely. Both branches now go
through the same mapper. The lesson is the same one as VULN-78: a correction
applied at one of two call sites is not a correction.

## VULN-80 — A fixture that seeded nothing and said so to nobody

`WorkContainersApiFunctionalTests` and `WorkItemsApiFunctionalTests` run as
`WebApplicationFactory<Program>` in the `Testing` environment, which pins
`UseInMemoryDatabase("MasalaInMemoryDb")` — one store for every one of them, for the life
of the test process. Every other test in the project isolates itself with
`Guid.NewGuid()`; only these two share.

The fixture then seeded through a second container:

```csharp
services.ConfigureTestServices(services => {
    var sp = services.BuildServiceProvider();     // a second provider, mid-configuration
    ...
    if (!db.Projects.Any())                       // seed only if the *whole table* is empty
        db.Projects.Add(new Project { Name = "Seeded Project" });
});
```

Two things followed, and neither was visible:

- **The seed was conditional on being first.** Another test writing to that shared store
  first made `Any()` true, so the row was never inserted. `Get_All_WorkContainers_Returns_Success_And_Json`
  still passed, because it only asserts a `200` and a deserialisable body — its own comment
  says "even empty list is Success". A fixture whose setup can silently not happen is a
  fixture that proves less than it claims.
- **The second provider is load-bearing for a reason nothing states.** It works — measured,
  one project in the seeding provider and one in the request provider — because EF's
  internal service provider is cached by its options, so both external providers resolve
  the same `InMemoryDatabaseRoot`. That is a dependency on EF internals; if the name or the
  provider changed on one side, the fixture would seed an empty database and every test
  here would still pass.

The seed is now name-scoped (`!db.Projects.Any(p => p.Name == "Seeded Project")`) and a
guard test asserts the row is visible through the API. Mutation-tested both ways: restoring
the old `Any()` condition fails **only** the guard, in a full 523-test run; pointing the
seeding provider at a different in-memory database also fails **only** the guard. The six
sibling tests pass in both cases, which is the measurement that this was invisible.
`bin/check-test-fixtures.py --id VULN-80` keeps the condition, the guard and the coverage
in place, and fails if it did not find the fixtures it claims to have read.

Residual, recorded rather than fixed: those two fixtures still share one database
process-wide, so data accumulates between them. Fixing that properly means a unique
database per fixture — the shape every other test already uses — which is a refactor of
two files and their assertions rather than a one-line change.

## VULN-81 — Signed in was treated as authorised on tickets (T-89)

**CVSS** `CVSS:3.1/AV:N/AC:L/PR:L/UI:N/S:U/C:H/I:H/A:N` → **8.1**

**Found** on 2026-12-24 while looking for gaps in this review. VULN-46 fixed the same
class on attachments and projects; the ticket endpoints themselves were never tested with
two customers. `TicketsApiController`, `TicketWorkflowController` and
`TicketCommentsController` relied on a bare `[Authorize]`, and `TicketLifecycle` checks no
caller by design.

**Reproduced** over HTTP before the fix, as customer A against customer B's ticket
(12 of 15 cases failed; the other three are staff controls):

| Request | Result before |
|---|---|
| `GET /api/tickets`, `/api/tickets/{id}` (and the `v1/tickets`, `v1/workitems` aliases) | B's ticket returned |
| `POST /api/tickets/{id}/resolve` with `BillableAmount: 9999` | stored; this is the amount the invoice flow reads |
| `POST /api/tickets/create` with B's `CustomerId` | ticket created in B's name |
| `TicketWorkflow/SubmitReview`, `AssignToRecommended` | review approved; ticket reassigned |
| `AddComment`, `RequestReview` on both MVC controllers | accepted |
| `Ticket/Detail` as the ticket's own customer | internal staff notes shown |

No invoice was created in Odoo during the test; the proof stops at the stored amount.

**Fixed** in `ticket-masala`: the authenticated API actions, `SubmitReview` and
`AssignToRecommended` are staff-only, matching `/api/v1/work-items`. `AddComment` and
`RequestReview` stay open to customers but require `Ticket.CanBeViewedBy`, through
`Security/TicketAccess.cs`. A customer's `isInternal` flag is ignored, and internal notes
are removed in `TicketDetailService`, which also feeds the AI summary. The same service now
keeps internal attachment names and the recommended-agent card (staff workload) from
customers. `Notification/Read` and `TicketSearch/LoadFilter` took an id without an owner
check and now require the owner. The forms on the ticket page posted to `/Ticket/...`
actions that do not exist; they now reach the guarded controllers.

**Verify** `TicketObjectAuthorizationTests` (19 cases, asserting on the stored row) and
`bin/check-ticket-access.py`.

**Residual**
- Before this fix the hole needed no existing account, because registration signed strangers
  in. That is VULN-16, reopened and closed the same day.
- Staff access through the API is by role only, while the pages also limit an employee to
  their own and unassigned tickets.

## VULN-82 — The server trusted fields the customer's page hides (T-90)

**CVSS** `CVSS:3.1/AV:N/AC:L/PR:L/UI:N/S:U/C:L/I:L/A:N` → **5.4**

**Found** on 2026-12-24 by listing every route with the access it really has and reading each
one a customer or an anonymous visitor can reach.

**Reproduced** over HTTP before the fix:
- `POST /Ticket/Edit` by the ticket's customer accepted a status, an owner and a project. With
  only the fields the page sends, it set the owner to an empty string. The test database is
  in-memory and has no foreign keys; on SQLite the same save may be refused instead.
- `POST /Ticket/Create` and `/Portal/CreateTicket` filed a ticket in another customer's
  project; the first also let the customer choose the assignee.
- `GET /Ticket/Create` listed every customer's project names, and staff names.

**Found by reading, fixed without a prior exploit:**
- The CSV export wrote ticket text unescaped. Anonymous intake can write that text and staff
  open the export in a spreadsheet, so a leading `=` would run as a formula.
- `POST /api/Ingestion` queued work for any signed-in account. Nothing calls it.
- `/runtime-metrics` answered anonymous callers with uptime and memory. Nothing calls it.
- `Projects/NewProject` loaded the full customer list when it re-displayed a customer's form
  after an error.

**Fixed** in `ticket-masala`: a customer's edit changes the description and custom fields only;
create actions offer and accept only the customer's own projects and ignore an assignee;
`CsvCell` quotes values and neutralises formulas; the two unused endpoints are admin-only.
`ConfirmEmail`, `LoginWithRecoveryCode` and `AccessDenied` required a login and could not
work; they are now reachable signed out.

**Kept from coming back** `access-matrix.tsv` declares who may call each of 164 actions.
`AccessMatrixTests` compares it with the running application's endpoints and policies, and
requires a written reason wherever a customer or an anonymous visitor is let in. The reasons
are reviewed, not proven. Swagger and tenant plug-ins are not covered.

**Residual** A customer creating a project may still choose its manager and stakeholders from
the staff list. That looks intended, so it was left for the owner to decide.

## VULN-83 — Tool arguments could sidestep the approval gate (T-91)

**CVSS** `CVSS:3.1/AV:N/AC:L/PR:L/UI:N/S:U/C:L/I:H/A:N` → **7.1**

**Found** on 2026-12-24 by reading what the agent's tools do with the arguments a language
model gives them. The model reads customer text, so those arguments are untrusted. AI-02
gated the right tools; it did not check that a tool could only do what its name says.

**Reproduced** with the real tools, service, approval store and HTTP clients, replacing only
the network and the broker:

| Call | Result before |
|---|---|
| `post_invoice("55")` | refused, needs approval (control) |
| `register_payment("55/post?", 1)` | sent `POST /api/invoices/55/post?/payment`, no approval. An ASP.NET app with the bridge's two route templates answers it as *post invoice 55* |
| `get_ticket_status("../projects/{id}")` | requested the projects API instead |
| approve an email "Receipt", then send "Pay now" with other text on the same grant | sent |
| `create_invoice(amount="nan")` | queued without approval; every comparison with NaN is false |

It was not run against a live Odoo or with a live model choosing the arguments.

**Also:** the approver could only see `send_email:<recipient>`, not the message, and had no
route to read a request. `GET /invoices/by-ticket/{id}` answered the shared service key with
no staff identity, because the bridge cannot tell who is asking.

**Fixed** in `agentic-service`: identifiers must match `[A-Za-z0-9_-]{1,64}` and amounts must
be finite, both checked before the approval step; an email grant is bound to a hash of
recipient, subject, body and sender name; the full text is stored and readable at
`GET /approvals/{id}`; a description written by the model is labelled as unverified; the
invoice lookup requires a staff identity.

**Verify** `tests/test_tool_boundaries.py` (72 cases, 69 failing before the fix).

**Residual, for the owner to decide**
- **Splitting:** the threshold is per call. Three payments of €500 on one invoice pass where
  one of €1,500 needs approval. Measured. Requiring approval for every payment closes it.
- **Four eyes:** any employee may approve, including the one who asked. The requester is not
  recorded.
- **No approval screen:** approving is an API call. No page in ticket-masala offers it.
- **MCP:** its callers present the shared key and no person, so `get_invoice_pdf` returns any
  invoice to a key holder. Write tools there are off by default.
- Approved email text is now kept in the approvals database, with no expiry.

## VULN-84 — External intake could declare a ticket resolved, and the bridge billed it (T-92)

**CVSS** `CVSS:3.1/AV:N/AC:L/PR:L/UI:N/S:U/C:N/I:H/A:N` → **6.5**

**Found** on 2026-12-24 while auditing the remaining services. Gatekeeper's default event
contract was `ticket.created, ticket.resolved`. `ValidateEventPayload` requires only
`ticket_id` for `ticket.resolved`, the payload is republished unchanged, and the Odoo bridge
consumes it, reads `amount` from the message, and creates **and posts** the invoice
(`AutoPostInvoices` is true). The approval threshold lives only in agentic-service, so this
path has none.

**Reproduced** against the real handler with the broker replaced: by default
`POST /api/ingest` with `ticket.resolved` answered 202 and published `event.ticket.resolved`;
`invoice.created`, `email.send` and `payment.received` were already refused. The bridge's
handling of the event is read from source, not run against Odoo.

**Who could:** anyone holding `GATEKEEPER_API_KEY`, the machine key for external ticket
intake (partner sites, webhooks). Resolution events are published by ticket-masala itself and
never needed to come through intake.

**Fixed** in `ticket-masala`: the default contract is `ticket.created` only. A deployment that
wants more says so explicitly. `GatekeeperApi.Tests` drives the handler; the boundary and
broker-grant checks now expect the narrower default.

**Residual, recorded**
- The demo and integration stacks explicitly allow a much wider list (`email.send`,
  `invoice.created`, `payment.received`, …) for seeding and tests. On a publicly reachable
  demo, a key holder could forge those. Keep those configurations off any host the public
  can reach, or give the seeder its own credential.
- With `ticket.resolved` still plausible for an intake partner that resolves tickets, the
  bridge has no per-event approval or amount cap of its own. An owner decision, not a patch.
