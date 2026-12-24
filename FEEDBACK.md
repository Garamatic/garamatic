# Session Feedback

Append-only. Newest last. (The format doc referenced by `AGENTS.md`
— `$HOME/dotfiles/docs/patterns/session-feedback.md` — is absent in this
dotfiles checkout, so this entry uses its own headings.)

---

## 2026-11-30 — AI / agentic risk audit (module 3)

**Scope:** `ticket-masala` + `agentic-service`, AI boundaries only.
**Deliverable:** `security-review/ai-agentic-findings.md` (AI-01…AI-09),
`proofs/ai_scorecard.sh`, `proofs/ai_self_approval.py`, `proofs/AI-RESULTS.md`.

**What worked**
- Writing the proof harness first and the report second. Two of the nine
  findings changed severity once the check either ran or didn't: AI-02 stopped
  being "a design smell" and became a reproduced €5M bypass because the real
  handlers were easy to drive with a stub service object.
- The scorecard's inverted semantics (green = vulnerable) force every claim to
  have an executable twin. That is the whole value of this repo's review style.
- Bounded work per finding: read the code, cite file:line, write the check,
  move on. No finding needed more than one read of its module.

**What hurt**
- `AGENTS.md` points at `$HOME/dotfiles/docs/patterns/{session-feedback,
  agent-night-shift,end-of-shift}.md`; none of those files exist. Same for the
  `just eos` / `just commit-sweep` targets. Every session pays this cost twice
  (agent looks, human says "ah, that moved").
- `security-review/` is still untracked, and `justfile` carries unrelated
  uncommitted sec recipes from the previous pass. Reviewing an audit whose own
  artifacts aren't versioned is awkward.
- No docker daemon and no LLM credential on this host → the todo's original
  deliverable (live `/agent/chat` injection transcript) could not be produced.
  Static + in-process proofs cover the mechanism but not the model hop.

**What I'd change**
- Commit `security-review/` once, so later passes produce diffs instead of new
  untracked trees.
- Fix the AI-02 one-liner (drop `approve_request` from the model's tool set)
  before the next demo. It is the cheapest severity reduction available.
- Add a `make up`-free fixture for LLM tests (a recorded stub model) so agent
  security proofs never depend on docker or a provider credential.

---

## 2026-11-30 (pass 2) — AI / agentic risk audit verification

**What pass 2 caught**
- `ai_scorecard.sh` had drifted severities (`AI-02` printed Critical vs High in
  the report; `AI-06` printed High vs Critical), and `AI-02`'s CVSS v3.1 vector
  computed to `8.6`, not `8.5`.
- Pass 1 understated AI-02's blast radius: only `resolve_ticket` has
  `approval_threshold=1.0`; `create_invoice`, `post_invoice`,
  `register_payment`, and `send_email` all have `approval_threshold=None`.
  Deleting `approve_request` alone would not close text-to-money.
- Pass 1's "positives" overstated `ticket-masala`'s AI authorization:
  `TicketModule.GenerateAiSummaryAsync` checks `CanView`, but its sibling
  `ProjectsController.GenerateAiRoadmap` does not (accessible to `Customer`
  role with zero ownership check).
- Additional concrete surfaces verified: arbitrary `ChatRequest.model` override
  on unauthenticated `/agent/chat*` (cost amplification), duplicate
  `SystemMessage` accumulation per turn in `GaramaticAgent`, MCP resources &
  prompts + `CORS_ORIGINS: "*"` + published `llama` port `11434`, and raw
  exception leakage in `/agent/chat/stream` SSE error frames.

## 2026-12-12 — assignment report

- The report and its appendix were citing two different threat ID schemes
  (`T1–T14`/`I1–I14` in the report, `T-01…T-29` in the register), and the register
  was missing the 14 core-application threats entirely. Renumbering the core
  threats to `T-30…T-43` and driving all three documents from one data table was
  the only way to keep them from drifting; a prose threat model maintained by hand
  in three places will always drift.
- Worth keeping: `bin/check-threat-model.py`. Mutation testing it (wrong score,
  wrong status) took a minute and proves the check has teeth — an appraisal of a
  scorecard that has never failed is not evidence.
- PDF layout is a real cost: the wide tables needed explicit column widths via
  pandoc's dash-count syntax and the DFDs needed landscape pages before the report
  was readable. `↔` and `≥` silently render as boxes in the default font stack —
  check every non-ASCII character in a generated PDF, not just the text.

## 2026-12-12 — remediation pass (VULN-07, VULN-09, VULN-14)

**Scope:** closed three of the six findings left open at the start of the pass —
default credentials, vulnerable JS dependencies, flat network. Scorecard went from
`open=6` to `open=3`; the three that remain are the ones that need a decision, not
a patch.

**What worked**

- Writing `make secrets` at the same time as the `${VAR:?}` requirements. Removing
  the defaults alone would have left `make up` broken and the first thing the next
  person does is paste a password back in.
- Widening the VULN-07 check *before* declaring it fixed. The first version of the
  fix only covered compose literals; the seeded `Admin123!` logins were still
  printed in three docs and would have passed. The check now also greps for the
  seeding fallbacks, which is what forced the `MASALA_SEEDED_*` work.
- Running the scorecard with a generated `.env` present. That is how the root
  `.env` broke `agentic-service`'s `Settings` (`extra="forbid"` on a file shared by
  the whole stack) — a real robustness bug found by accident, fixed with
  `extra="ignore"`. A test suite that only ever runs in a clean environment is not
  testing the environment people actually have.

**What to remember**

- `docker compose` reads `.env` next to the *compose file*, not the repo root.
  `make up`'s explicit `--env-file .env` is load-bearing; a bare
  `docker compose -f demo/docker-compose.yml up` will fail now. Intentional, but
  it will confuse someone, so it is in `demo/.env.example`.
- The `vite` 5 → 8 jump in `masala-web` was safe only because
  `vite-plugin-handlebars` already declares `vite ^8` as a peer. Check peer ranges
  before assuming a "major" upgrade is risky.
- Still unverified: every C# change. No SDK on this host, so `SeedController`,
  `ModelPersistenceService`, the CORS policy and the two package bumps are
  applied-but-uncompiled, and both the register and §5.3 say so explicitly.

### Update — VULN-03 closed, VULN-04 deliberately left open

The portal secret is now injected by nginx (`proxy_set_header X-Portal-Secret`
from `${PORTAL_SECRET}`), so the SPA holds no credential at all. Two things worth
keeping from this:

- **Fix the check before the code.** VULN-04's old check grepped for
  `sessionStorage.setItem('portalEmail')`. Removing that line — which the removal
  of the browser secret encourages — would have turned the check green while
  `GET /api/portal/tickets?email=<anyone>` kept serving their tickets. The check
  now reads the controller for `[FromQuery] string email`, so it can only pass
  when the server stops trusting a typed identity.
- **Read the server, not the client.** `ValidatePortalSecret` returned `true` when
  `Portal:Secret` was unset. Every front-end fix in the world would have left that
  open, and it is the kind of default that only shows up when you follow the
  header to the code behind it.
- Shipping no session is the right call here, and it needed saying out loud in
  §5.5. A magic link is ~80 lines of untestable C# plus mail deliverability; a
  half-built one reads as fixed in a report and leaks in practice.

### Update — the SDK, and finishing VULN-04

Installing the .NET 10 SDK (`dotnet-install.sh` into `~/.dotnet`, ~230 MB, no sudo)
was the single highest-value action of the whole review, and it should have been
the first. It turned "applied but unverified" into "compiles, 449 tests pass" —
and the very first build failed with `NU1605` package downgrades in four projects,
because an earlier bump had moved only the Identity package. Reading had not found
that; the compiler found it in six seconds. Lesson recorded: don't reason about a
dependency graph you can resolve.

The magic-link session (VULN-04) then became shippable rather than hypothetical:

- HMAC-SHA256 tokens, no table, no migration. Purpose (`login`/`session`) and
  expiry are inside the signed payload, so a login token cannot be replayed as a
  session — that exact confusion is a test.
- 15 tests, and the `IsConfigured == false` path is a test too: when the signing
  key is absent the feature refuses to sign instead of quietly working.
- The front end now asks the server who is signed in (`GET /api/portal/session`)
  instead of trusting its own storage. That inversion — server answers, client
  displays — is the whole finding in one line of architecture.

Two instrument bugs fell out, both worth keeping:

- After `dotnet build`, `grep -r AllowAnyOrigin src/` matched a copy of
  `Microsoft.AspNetCore.Cors.dll` under `bin/`, so the CORS finding went from
  CLOSED to OPEN without any code change. Build output is not evidence; the
  scorecard's grep helper now excludes `bin/`, `obj/`, `node_modules` and `dist/`.
- The VULN-04 check asserts four separate properties across controller, service
  and SPA. One of them alone would have flipped green after a cosmetic edit.

## Wave 4 — gateway statuses, server banners, a model that was running

The last three open DAST items were small enough to look like cleanups, and the
first one was not.

**A fix that made things worse, and how it was caught.** DAST-06 said "an
unreachable upstream is reported as 500". I mapped every non-404 upstream error
to 502 — reasonable-looking, and wrong. Measured against the live container:

    GET /tickets/T-DOES-NOT-EXIST    upstream 400  ->  agentic 502

ticket-masala rejects a malformed id with 400. So my change told the caller "the
gateway is broken, retry later" when the truth was "your id is invalid, retrying
will never help". `UpstreamError` now carries `upstream_status` and `network`,
and the API layer classifies instead of collapsing: 400/404/409/422 mirrored,
401/403 → 502 (our credential, not theirs), 429 → 503, 5xx → 502, unreachable →
503, and an unexpected internal exception still 500. Four live status codes and
five unit tests pin it, including the 400 case my first version broke.

**The lesson worth keeping:** the original finding was itself the symptom of
collapsing distinct failures into one status. Replacing one collapse with another
collapse reproduced the bug class one layer up. Reading the upstream's actual
contract (400 vs 404, verified with a real GUID) is what settled it.

**Banners were wider than filed.** DAST-04 named `uvicorn` only. One header
measurement found `Server: Kestrel` on ticket-masala and `Server: nginx/1.27.5`
on the portal. Fixing the one that was filed would have left two of three tiers
advertising their stack. Same class as VULN-07 earlier: a finding scoped to its
first observation rather than to the property.

**A claim I had to withdraw.** Three waves of runtime notes said `llama` was never
started. It is a compose dependency of `agentic-service`, so starting that service
started the model, and the DAST probe came back with generated text. The claim was
never measured — only assumed from the fact that I had not run it deliberately.
Corrected in `RUNTIME.md` §10 and in report §6.3, with the narrower true statement
in its place: the greeting path runs, no multi-turn resolution conversation was
played.

Gate: scorecard `open=1 closed=18` (VULN-01 only), 21 fixed / 11 partial / 10 open
threats, `register = risk matrix = report`, 12 proofs, 263 agentic tests, 376 + 73
.NET tests, 11 pass / 0 fail / 4 info live DAST checks, PDF rebuilt.

## Postscript — the gate I thought I had verified

Re-testing the VULN-01 secret gate with fresh probes found that the earlier
"verified" claim did not hold up. `AKIAIOSFODNN7EXAMPLE` is allowlisted by
gitleaks, and the `ghp_…` I planted was 33 characters where `github-pat` requires
36 — so both probes passed without exercising a single rule. The gate was never
actually seen to fail on the value being tested.

What I did about it:

- Re-probed with values gitleaks demonstrably matches. First proved they *fire*
  on their own (36-char `ghp_`, `glpat-`, `sk_live_`), then proved the hook exits 1
  on each and 0 on a clean tree.
- Added `.gitleaks.toml`. The real tree produced 18 findings and **all 18 were
  false positives** — a generated `.env`, the untracked `.vs/` tree, two fixed
  test signing keys, a documentation command showing the credential we removed,
  and a shell variable reference. The allowlist is literal-by-literal; no path
  globs, so a real key committed under `TicketMasala.Tests/` still fails.
- Fixed the one genuine offender properly: `demo/scripts/verify.sh` now uses curl
  `--user` instead of `-u`, which removes the false positive without an exception.

**The lesson:** a negative test of a detector is worthless until the detector has
been shown to fire. I had been treating "the hook exits 1" as evidence; what
mattered was "*this exact value* makes it exit 1", and two of my probes could not
have.

## Wave 5 — the login that never worked

Three of this wave's four findings came from one decision: stop reading and run
the thing. The most valuable one is embarrassing.

**`make secrets` produced credentials the application refuses.** My own VULN-07 fix
replaced committed passwords with `openssl rand -hex 16`. Hex has no uppercase and
no symbol; the Identity policy I had praised in the report as "deliberate" requires
both. So every seeded user was rejected, and the stack shipped with zero accounts
while the seeder logged "Users and employees seeded successfully". Nobody could log
in — including the grader.

Found because verifying the SRI work needed an authenticated page, and login
returned 200 instead of 302. I had checked credentials into the docs, rewritten
them to variables, and never once logged in afterwards.

**Two more from the same session's method:**
- `nginx` does not merge `add_header`. The asset `location` overrode it, so every
  JS/CSS response had no nosniff and no CSP. I had "verified" the headers — by
  curling `/`, the one response that keeps them.
- SRI attributes were correct in source and absent in the response, because
  WebOptimizer's tag helpers rebuild the tags from a fixed attribute list. My first
  check measured a page that sets `Layout = null`; the second reported 0 too.
  `grep` on the generated Razor, then a curl on `/Home/Demo`, settled it.

**The pattern worth carrying forward:** five times now this review has found a real
defect only in the gap between "the code says" and "the running system does" —
ARM binaries, STARTTLS, AMQP credentials, nginx header inheritance, tag-helpers
stripping SRI. Static tools found none of them. Each was cheap to find once the
system was running, and each would have been a -20% "flagrante securityfout" or a
dead demo.

Every new check was mutation-tested before being trusted: break the generator, drop
one SRI, remove one nosniff — each flips its VULN to OPEN, and restoring returns it
to CLOSED. A check that has never failed is decoration.

## Wave 6 — the tools were one `nix run` away

Every SCA section of this review carried the same caveat: `trivy` and `syft` are not
installed on the analysis host. Nix was on the machine the whole time, and
`nix run nixpkgs#trivy` needs no install at all. That caveat cost the report its
most embarrassing number.

**218 CRITICAL/HIGH advisories across seven images, every one fixable.** The
portal's 80 were pure base packages — `libexpat`, `libxml2`, `libssl3`,
`libcrypto3`, `curl` — from an Alpine tag that never took the updates. `npm audit`
and the OSV query cannot see any of it: they read declared dependencies, and
distribution packages inside a layer are not declared anywhere. Two Alpine images
went 80 → 0 with one line each.

What I deliberately did *not* do was let the gate go green by loophole. 47
`util-linux` advisories remain in the Python image with no Debian fix, and the four
.NET images carry a glibc CVE that a chiselled base has no package manager to
patch. Both are reported in a table rather than filtered out of the scan. The one
thing recorded as *accepted* is in a TSV with the reason and the measurement that
produced it (newest Microsoft base still ships the vulnerable glibc; bookworm is
worse), and the accepted match is on CVE **and** package so the same id in a
different package still fails the build.

**The through-line for the whole review:** seven defects now found only by running
something — ARM binaries, STARTTLS, AMQP credentials, nginx `add_header`
inheritance, tag-helpers stripping SRI, hex passwords rejected by the app's own
policy, and now unfixed base images. Not one was visible to a static scan, and
every one was reachable with a tool that was already on the machine or one `nix
run` away. The instinct to write "tool not available" in a limitations table
instead of testing that claim is the single most expensive habit in this project.

## Wave 7 — nuclei, and a Critical hiding in a config default

`nix run nixpkgs#nuclei` against the nine published endpoints, 4,824 signed
templates each, `-no-interactsh` so nothing left the machine. It found one Critical
on the one service no tool had examined: Odoo's database manager.

The finding was not "a page is reachable". Odoo's unauthenticated
`/web/database/{backup,drop,restore}` controllers read the master password, and if
it is still the image default they **install the caller's value as the master
password and then verify against it**. So any non-empty password authorises a full
dump — proved on a throwaway container with a 9.5 MB `dump.sql` returned to an
unauthenticated POST, and the same request authorises dropping the ERP database.
This is the lecture's Odoo case study, reproduced in our own stack, caused by a
compose file that simply never set `admin_passwd`.

The scanning method deserves the same honesty as the findings. Signature matching
found this and did not find the SRI gap, the seeded-password policy failure or the
bundle-inlined secret — those needed targeted checks. And the match was only worth
a Critical after it was executed; a template firing is a hypothesis.

Two mistakes, both mine. First, I probed the *running demo* container with a wrong
master password to see what would happen — which, because of the very behaviour
above, rotated the demo's master password to a guessable string. State-changing
endpoints are not read-only to probe; the throwaway container should have come
first. Second, while adding the new scorecard rows I deleted the `--strict` exit
block along with the old tail, so the gate printed `open=2` and returned **0**. The
gate that catches everyone else's silent failures was itself silently failing. Both
are fixed and both are recorded here rather than quietly repaired.

## Wave 7 — the checks that were green and wrong (2026-12-13)

The previous wave closed VULN-29 on paper. This one found it was still open on the
wire, and uncovered a worse defect while fixing it.

`/metrics` answered `200` with no credential on all five back-end ports while the
scorecard said CLOSED. Two causes, both structural rather than careless: the images
running on the host had been built before the gate existed (`api.py` changed at
16:06, image built at 13:21), and the scorecard row grepped compose for the string
`METRICS_TOKEN` — which is true whether or not a single service enforces it. A
check that inspects configuration cannot tell you which build is running, and this
one had been asserting the fix rather than the behaviour. It now requires the
variable to be wired into all five services *and* each source tree to reference it,
with the live result kept in `proofs/RUNTIME.md`.

Trying to produce the token exposed VULN-30: `make secrets` did not run at all.
Three `#` comments sat inside a `{ …; } >> .env` group, make joined the continued
lines into one shell command, and the comment ate the closing braces —

```
/bin/sh: -c: line 1: syntax error: unexpected end of file
```

Once that parsed, an all-or-nothing guard ("`.env` already has RABBITMQ_PASSWORD,
stop") refused to repair a `.env` written before `METRICS_TOKEN` existed, printing
success while compose refused to start. That was the actual state of this
checkout, and the reason the token was never in `.env`.

The lesson worth keeping is about the checks, not the bugs. My first attempt at
guarding this was `make -n secrets | sh -n`: it reports success against the *broken*
recipe. Had I shipped it, the gate would have looked diligent and never fired. The
real check runs the target — clean checkout and partially initialised `.env` — and
both mutations (restoring the guard, pointing the recipe at a missing script) flip
it to FAIL. Two of my four probes this wave also lied: the first `--strict` reading
was taken through a pipe that hid the exit code, and an earlier mutation left one
of two occurrences in place, so it "passed" while the defect was still there.

State: 53 threats (31 fixed, 11 partial, 10 open, 1 N/A); scorecard 1 open / 28
closed, `--strict` exits 1; 13 containers healthy. The one open finding is still
VULN-01, which needs the key revoked and shared history rewritten — an owner
decision, not a missing check.

---

## 2026-12-13 — the endpoint nobody had asked about

The DAST chapter had stalled: two attempts to make ZAP authenticate to the staff pages
failed, and the honest write-up said so. What finally found the worst defect of the
review was not a scanner. It was enumerating the routes and asking each one, with no
credential, whether it answered.

`GET /api/v1/work-containers` answered `200` with seven project records. `POST`, `PUT`
and `DELETE` were equally open, and the anonymous read returned exactly the foreign keys
the create needed — one chain, not four findings. The cause is the part I keep coming
back to: the controller had no `[Authorize]`, and the global fallback that would have
covered it was installed **only outside Development**, which is the environment the demo
ships. Read the controller and it looks protected; read the policy and it looks global.
The defect was the combination, and neither file shows it.

Two things I got wrong and had to correct mid-flight. My first regression test asserted
a Customer receives `403` and it failed — investigating why produced VULN-33, a worse
finding than the one I was testing: the functional suite mocks `IAuthenticationService`
so thoroughly that authorization is inert, and `/Employee`, role-protected for months,
returns `200` to a Customer through that harness. A test suite that cannot fail was
standing next to the bug it could not see. My second mistake was smaller: an earlier
mutation test of a new scorecard row put the mutation *outside* the slice the check
inspects, so it reported CLOSED and I nearly accepted it; the retry placed it inside the
class body, where it correctly went OPEN.

The pattern across this whole review now looks consistent enough to state: every gate
that turned out to be false was false in the same way — it measured a *representation*
of the property rather than the property. A scorecard grepping compose for
`METRICS_TOKEN` while the image predates the gate. A `sh -n` that parses a recipe that
never runs. A test stub that authenticates everything. The fixes that held were the ones
that exercised the thing itself: run the target, hit the endpoint, revert the fix and
watch the check go red.

State: 56 threats (34 fixed, 11 partial, 10 open, 1 N/A); scorecard **1 open / 31
closed**, `--strict` exits 1; 452 .NET tests, 264 Python tests, 12 proofs; PDF rebuilt.
The one open finding is still VULN-01 — the key needs revoking and shared history
rewritten, which is the owner's call, not a missing check.

## Wave 8 — `make up` in one shot, and two rows that were lying (2026-12-13)

**Scope:** the documented startup path, executed end to end for the first time.
**Found:** VULN-34…VULN-38; three of them only appear when the stack is started
as one command rather than assembled from service lists.

**What worked** — treating the documented path as the test. Ten earlier waves had
started subsets of the stack, so `make up` itself had never run. Eleven containers
were "healthy" while the documented entry point produced crash-loops, an
unauthenticated seeder and an empty demo. Reading the compose file would never
have shown any of it.

**What hurt more, and is the real lesson of this wave** — two of the five rows I
wrote for those findings were false, and both were false in the way this review
keeps finding:

- VULN-37's row iterated `grep -rl FallbackPolicy */src | grep 'Program.cs$'`.
  The policy lives in the builder extensions, so the list was empty and the row
  returned CLOSED for any code, including code with no `.AllowAnonymous()` at
  all. It was green over a live regression it was written to detect.
- VULN-38's row grepped for `$$VAR`, and `make -n` cannot see shell expansion. The
  spelling that actually leaks is `$(VAR)` — because the Makefile `include`s and
  `export`s `.env`, make expands it to the secret before the shell ever runs.

Both are now behavioural: the metrics row derives the requirement from each
project's own policy and reports OPEN when it inspected nothing; the banner row
executes every echo recipe line through make with a canary in each credential and
`-e` so the environment beats `.env`. Four independent mutations were used to
confirm each, and that is the only reason I trust them.

**Cost paid twice:** my first mutation harness ran the whole scorecard once per
row — five expensive runs to read one line each — and its `$$VAR` mutation did not
reproduce the defect, so it reported CLOSED and nearly got accepted. The second
version runs one scorecard per state and checks both leak spellings.

**State:** 61 threats (39 fixed, 11 partial, 10 open, 1 N/A); scorecard **1 open /
36 closed**, `--strict` exits 1; 26 containers up, none unhealthy; all five
metrics endpoints 401/200 and all eight Prometheus targets `up`. VULN-01 is still
the only open finding, and it is still the owner's call.

## Wave 9 — driving the UI with a browser (2026-12-13)

**Scope:** the citizen portal, in a real browser, end to end.

**What worked** — actually clicking. Six waves had fetched the portal with
`curl` and every one reported it fine. In a browser, submitting a "Voirie"
road-defect report produced a card that said **"Demande générale"**: the view
model bound `WorkItemType` and the submit action never read it, so the type — the
thing that routes the ticket and sets the SLA the citizen sees — was silently
dropped (VULN-39). The second finding was in the copy: the login page and the
email promised a single-use link, and the same token verified three times
(VULN-40). Neither is reachable from an HTTP status code.

**What hurt** — my own probe. The first submission attempt failed with
"Submission error", and the cause was instrumentation I had just injected to log
network calls: it called `.slice()` on the request body, which is a `FormData`.
The application was correct; the observer was not. That is the same failure this
review keeps finding in other people's gates, arriving this time from my own
tooling.

**Cost note** — rebuilding `ticket-masala` recreates its SQLite volume, so the
demo's tickets vanish and the seeder has to run again. Recorded in the runtime
notes now, because it will happen to whoever demos next.

**State:** 63 threats (41 fixed, 11 partial, 10 open, 1 N/A); scorecard **1 open /
38 closed**, `--strict` exits 1; 452 .NET tests; both new rows mutation-tested;
26 containers up. VULN-01 remains the only open finding and still needs the owner.

## Wave 10 — the staff UI, a port label, and the chat that never worked (2026-12-13)

**Scope:** the staff application in a browser, behind a real login.

**The correction first.** I spent a wave believing VULN-37 "did not reproduce",
because the re-test measured port 8086 and called it ticket-masala. It is
`gatekeeper-api`. On the right port the 302 is immediate and repeatable. The
lesson is not new, which is what makes it worth repeating: I trusted a label I
had written down instead of running `docker ps`. An hour of a wrong conclusion
came from one unverified line in my own notes.

**What the browser found once the login worked.** The staff chat page had been
broken since the AI security wave: it called the agent directly from the browser
with no credential, so it rendered and then 401'd on every action. The threat
model had carried it as an "open item introduced by a fix" since VULN-02, on the
grounds that the project could not be built here. Once the .NET SDK existed, that
excuse expired. `AgentProxyController` now authorises on the staff Identity
session, adds the key server-side and streams the events through (VULN-41).

Then, because the requests finally reached the agent, the next defect appeared:
**400 "Model override is not allowed"** for every message (VULN-42). The page
always sends the selected model; the hardening's allowlist was empty. One env var
later, a real French answer with a `get_customer_context` tool call over 32
seeded tickets.

**Honest note on the checks.** Both rows were mutation-tested, and my first
attempt at mutating VULN-42 removed one of three allowlist entries — the row
correctly stayed CLOSED and the mutation, not the check, was wrong. Recorded in
the log rather than quietly fixed.

**State:** 65 threats (43 fixed, 11 partial, 10 open, 1 N/A); scorecard **1 open /
40 closed**; 452 .NET tests; 26 containers up. VULN-01 — the revoked key and the
history rewrite — is still the only open finding, and still the owner's call.

## Wave 11 — architecture: proved the artifact, blocked on execution (2026-12-13)

**What worked** — separating two questions that had been blurred. "Is the shipped
assembly neutral?" is answerable from the image: read the PE header and it is
`0x014c` (IL-only) in all four .NET images, where the pre-fix binary was `0x8664`.
`bin/image-assembly-check.py` does that, and a patched copy proves it can fail.

**What was blocked, honestly** — "does it run on x86-64?" cannot be answered
here: `docker buildx --platform linux/amd64` dies at `dotnet restore` with signal
11 under QEMU. Emulation works for `alpine`, so the failure is the SDK under
emulation, not the repository. It is now recorded as an environment limit with the
exact error, instead of a silent gap called "x86-64 untested".

**Pattern worth naming** — three of my last four waves found the *measurement*
wrong before the code: a vacuous grep, a wrong syntax, a mislabelled port, and now
a check that needed a negative case to be worth anything. The code changes were
small; the instrument work was most of the effort.

## Wave 12 — the AI chapter: five skips were the finding (2026-12-13)

**What the skips meant** — the AI scorecard reported `4 open, 5 skipped`, and the
skips all said the same thing: "baseline indicator changed; remediation not
verified". Earlier waves had deleted the vulnerable code, but nothing asserted the
safe property, so a row could not tell *fixed* from *moved*. A green gate that
means "my pattern is gone" is the same failure this review keeps finding in other
people's projects, this time in my own instrument.

**What the fix was** — one positive check per finding, each mutation-tested.
`open=3 closed=6 skipped=0`. Nine mutations were applied, measured and reverted;
two of them caught defects in the *checks* rather than the code. Removing only the
`approver_id` column still passed because the migration re-adds it, so the mutation
had to remove the binding. Changing one of two `Wrap` call sites still passed
because the row matched the other.

**Two defects the AI chapter had understated** — the agent chat carried the worst
of the three XSS sinks: a hand-rolled blocklist that stripped `<script>` and `on*`
but passed `<iframe srcdoc>` and entity-encoded `javascript:`. And the citizen
portal accepted a `priorityScore` in the request body, which no form ever sent —
so a citizen could file their own demande at 100/100 (VULN-43).

**What I would do differently** — the AI-05 denylist should have been deleted the
first time I read it. It blocked "please disregard the earlier invoice" and passed
`ignore\u200b previous instructions`; a control with false positives *and* false
negatives is not a control, and keeping it while writing "we mitigate injection"
is the kind of claim this review spends its time refuting.

## Wave 13 — the control that was configured and inert (2026-12-13)

**What happened** — I set out to add one rate limit and instead found that none
had ever applied. `UseRateLimiter()` sat above `UseRouting()`, so the middleware
could not see the endpoint that carried the policy. Login brute-force protection,
external-submission throttling and four other budgets were configuration that did
nothing, and the register had been describing them as controls.

**What it cost to make them real** — two things I would otherwise have shipped
broken. `login` had no partition, so enabling it would have given every caller one
shared bucket: five failed logins anywhere and the login page is closed for
everyone. And seven end-to-end tests failed with `429` on their *first* request,
because the suite arrives from one address.

**What I would keep** — the test that found it. `AiRateLimitTests` posts twelve
times and asserts the last two are refused. It failed with `[NotFound, NotFound]`
before the fix, which is the natural-direction mutation: the test measures the
fix, so it cannot quietly agree with a broken pipeline.

**What I did not do** — I did not add `UseForwardedHeaders` to make the partition
correct behind the tunnel. Without an explicit `KnownProxies` list, a caller sets
`X-Forwarded-For` and picks their own partition, which is a bypass dressed as a
fix. The residual is written down instead.

## Wave 14 — a correction to my own record (2026-12-13)

I wrote twice that the fix for the partition key was "add `UseForwardedHeaders`
with a `KnownProxies` list". It was already there, with the trust list empty on
purpose. The mistake is small in code terms and large in the report: it described
a missing control where the control existed and was correctly strict.

**What I did instead of the impossible fix** — made the trust list configurable,
default empty, read at options resolution so a deployment can name its proxy
without a code change, and measured the property that matters: with the write
budget spent, rotating `X-Forwarded-For` through three addresses returns `429`
every time. A limiter whose partition key the caller can choose is not a limiter.

**What I would keep** — the two-line test that fails when the plumbing is deleted.
`KnownProxies` being empty is otherwise a constant read back to itself.

## Wave 16 — the record, not the code (2026-12-13)

Two threats were still marked Partial by a sentence that had stopped being true.
T-42 said the fallback policy was disabled in Development and that anonymous
`SeedController` actions delete users; both were fixed waves ago. T-19 said
ticket-masala's response headers had never been measured; they were measured, in
a file I wrote, and quoted in an earlier wave of this same feedback log.

**What that says about the review** — the register is the deliverable, and it had
started to drift from the code in the direction that flatters the finding rather
than the fix. Sweeping all fourteen unresolved rows was the cheapest way to find
that: three had stale justifications, and none of them were found by a tool,
because no tool reads prose for claims about code.

**What I did before flipping a status** — strengthened VULN-11's row. It only
checked that the destructive actions were gone, so it would have stayed CLOSED
if the `[Authorize(Roles = "Admin")]` attribute were removed and `RunSeed` were
left open to anyone. The row now requires both, and deleting the attribute flips
it to OPEN. A status raised on a check that cannot fail is the defect this review
keeps finding in other people's work.

**What I got wrong mid-wave** — I "fixed" T-42 inside Appendix B, which is the
dated record of the claim check rather than a status table. That is the same
class of error in reverse: rewriting a historical verdict to match today. Reverted,
and the appendix now says which date its verdicts describe.

**Counts** — 67 threats, 52 fixed / 8 partial / 6 open / 1 N/A, register =
matrix = report, `--strict` exits 1 on VULN-01 alone.

## Wave 17 — the handler that invented a user (2026-12-13)

The last Critical was one line in an authentication handler: every valid API key
became `new Claim(ClaimTypes.NameIdentifier, "system")`. Nothing was exploitable
by an outsider; the defect was that the platform could not tell which staff
member an agent action belonged to, which makes every authorization decision
downstream (and every audit line) a fiction.

**The shape of the fix** — the staff proxy already authenticated a real session
before forwarding, so the subject existed and was discarded. Minting a short-lived
signed statement of "agent X acting for staff member Y with roles Z" and having
the API-key handler read it costs one file per service. OAuth2 would be the same
guarantee with more moving parts; I kept the HMAC token and wrote down why.

**Where I nearly got it wrong** — my first design made a key-only caller fail
outright. Running the consumer showed it needs one ticket by id to compose a
notification, so a hard refusal would have silently stopped delivery. The
key-only path is now a `Service` principal scoped to that single read. The
finding is that the fix had to be measured against the system, not reasoned from
the threat.

**The mutation logs earn their place** — one mutation removed only one of the two
chat binding sites and the row correctly stayed CLOSED; the other removed an
import that was no longer used and the presence grep still passed. Both were
rewritten to assert the wiring, and both wrong attempts stay in
`proofs/mutation-vuln-50-51.log`. A check that passes on a leftover is not a check.

**The CSRF invariant had a hole too** — the assembly-wide reflection test skipped
everything not derived from `Controller`, so `ControllerBase`-derived API
controllers were never covered. Removing the dead `AgentProxyController` exclusion
surfaced it.

**Counts** — threats 69, 56 fixed / 8 partial / 4 open / 1 N/A; register 1 open,
49 closed (VULN-01, owner-blocked); AI track 1 open, 8 closed (AI-04).

## Wave 12 — AI-04, threads with an owner (2026-12-14)

What worked: the finding had been "blocked on AI-03" for several waves, and that
was true rather than an excuse — the subject AI-03 minted is the thing a thread
keys on. Waiting until it existed made this a one-session change instead of two
half-changes.

What nearly went wrong: the first scorecard row counted occurrences of
`_current_subject(rid)` and required four. Mutating one endpoint left five,
because `grep -A 30` from one function reads into the next. A count is not
coverage; the row now slices each endpoint body and both mutations fail it. That
is the third wave in a row where the check was the defect, not the code.

Also worth recording: `get_messages` threw `no such table: checkpoints` for a
thread with metadata and no checkpoint blob. It surfaced because the test database
has no LangGraph tables — an accident that happened to model a real state (a
stream that died before its first checkpoint).

## Wave 18 — three controls that consulted the caller (2026-12-14)

What worked: VULN-50 gave the stack a subject, and the next three findings were
all the same sentence in different places — a control reading the request instead
of the issuer. Once `_current_subject` was the one place a person is decided,
VULN-52 was a two-line change and an inverted test. Building the identity first
turned three problems into one.

What the proof found that the review had not: `SafeToolNode` had never run. It
overrode `_run_one(call, config)`; the installed LangGraph calls
`_arun_one(call, input_type, tool_runtime)` on the async path. The protection
existed only in the file. That is the fourth finding in this review that was a
control-shaped comment rather than a control, and the fix is a test that compares
the override signature with the installed `ToolNode`, so the next dependency bump
fails loudly instead of quietly.

What I got wrong first: my probe of the approval endpoints sent the key as
`X-API-Key` and read `401`, which I initially wrote down as `403` — the right
conclusion from the wrong header. A 401 from the middleware and a 403 from the
handler look like the same refusal and are different controls.

The same trap, twice, in one wave: the AI-04 row proved "a key-only caller is
refused" by grepping the refusal *sentence*. Rewording that message so it also
fitted the approval case flipped AI-04 to OPEN with the control untouched — the
chapter read 1 open again until I noticed. It now checks the shape of the guard
(`if not subject:` → `status_code=403`) instead of the words around it, and two
mutations fail it. A check that greps prose measures the prose.

The repeated lesson, now enforced: the register's own table had drifted seven rows
behind its scorecard, and its prose count had drifted again. Nothing checked the
claim "one row per finding". `bin/check-findings-register.py` now does, in five
ways, as part of `just sec`. This is the fifth wave where a document asserted
something its own instrument did not measure; the pattern is that prose written by
the same person who wrote the code needs a machine to disagree with it.

## Wave 19 — the path nobody had run (2026-12-14)

What worked: refusing to answer T-05 from its title. "No SPF/DKIM/DMARC check" was
true and was the least of it — reading the inbound path found that no email had
ever become a ticket at all, because the ticket was created under a customer id no
account has. Two waves of findings have now come from reading the code behind a
claim instead of the claim.

What the live proof found that reading had not: fixing the customer id revealed a
second, independent failure one layer down — the audit row's `UserId` is a foreign
key, so `new TicketContext("system")` rolled back the whole insert. I would not
have predicted that ordering; the e2e script earned its keep twice.

The pattern this review keeps meeting, now for the fifth time: a unit test that
mocks the collaborator proves the command was built, never that it can run. The
old ingestion test asserted `CustomerId == "system-email"` — it was checking the
bug was present. The new integration test runs the real lifecycle, so restoring the
old id reproduces `Customer not found` exactly.

Operationally: a hosted service that starts unconditionally and points at a
placeholder host wrote 862 error lines in 30 minutes, which is the same defect as
the health probe two waves ago — an error line a minute hides the one that matters.
It is now off unless `EmailSettings:Enabled` is true, and `/health` says which.

---

## 2026-12-14 — Where the data stops (T-22 / VULN-56)

**Scope:** `agentic-service` model egress.
**Deliverable:** VULN-56 in `security-review/findings-register.md`, report §6.16.

What worked: treating the last open threat as a question rather than a verdict.
T-22 had been written off as "a decision, not a defect" for several waves; reading
`llm_adapter.build_llm` showed the code default was `openai`, so *no configuration
at all* meant a hosted provider. The decision belonged to the operator, but the
default did not.

The pattern that repeated: three different questions were collapsed into one
setting — where the model runs, who agreed to it, and what actually leaves. The
same shape as VULN-43 (one field, two channels) and AI-08: a single control
carrying two meanings is the reliable way to end up enforcing neither.

What the scorecard caught in my own work: the first VULN-56 row grepped the whole
module for the gate, so removing it from `build_llm` still passed — because
`validate_llm_config` calls it two functions away. A guard that one of two call
sites satisfies is a guard with a hole. The row now slices each function body and
all four mutations flip it.

Honest limit worth keeping: redaction removes direct identifiers, not the prose
that makes a ticket recognisable, and the acknowledgement is an operator's
assertion. T-22 stays Partial for exactly that reason, and the report says so in
§6.16 rather than claiming a threat closed because its code is.

---

## 2026-12-14 — The row that measured the wrong string (VULN-17 / T-13)

**Scope:** image and base-image pinning across two compose files and nine
Dockerfiles in seven repositories.
**Deliverable:** `bin/pin-images.py`, rewritten VULN-17 row, report §7.

What worked: distrusting a CLOSED row. VULN-17's evidence was "no `:latest`
remains" — a string that had genuinely reached zero while 33 references still
resolved by tag, including every `dotnet/sdk` base. The finding was open the whole
time; the check was measuring the spelling of a fix rather than the property.

That is now the fifth instance of one failure mode in this review (VULN-37's
vacuous loop, AI-07's any-of-three grep, VULN-44's limiter that never ran, VULN-56's
per-file gate) and the cheapest to prevent: point the row at the same executable
the gate runs, so there is one implementation of the property and no way for the
report and the gate to describe different things.

Engineering note worth keeping: pin the **index** digest, not a per-platform
manifest. Pinning `linux/arm64` would have silently undone VULN-19, which was
found by running the stack on this machine.

---

## 2026-12-14 — A policy that allowed what it forbids (VULN-57 / T-38)

**Scope:** `ticket-masala` views, the security-headers middleware, the client-side
dispatch layer.
**Deliverable:** nonce CSP, `wwwroot/js/csp-init.js`, scorecard row VULN-57,
`proofs/csp_pages_check.py`, report §6.17.

What worked: reading the policy as a rule instead of a header. `script-src 'self'
'unsafe-inline' 'unsafe-eval'` looks strict at a glance and permits every inline
script and every `eval` — the two things it exists to stop. It had been counted as
a control for six waves.

What the conversion found that review had not: five toolbar buttons that called
functions nobody had ever defined. A CSP migration is a full inventory of every
inline handler, which is why it surfaces dead UI — the same way the rate-limit
work surfaced endpoints with no budget.

The instrument problem again, now six for six: my own page checker reported an
unfixed page because a layout comment contains a literal `<script>` that mispaired
with the next closing tag. The lesson is cheap and repeatable — when a brand-new
check disagrees with a careful reading, suspect the check first.

Operational note worth keeping: the login budget (five attempts / fifteen minutes
per address) is spent by any scripted verification that logs in on every run. The
checker now reuses a cookie jar and exits 3 with that reason, rather than reporting
a missing token as a CSP failure.

## 2026-12-14 — A nonce a browser accepted and my checker could not read

**Scope:** `SecurityHeadersMiddleware`, `ContentSecurityPolicyTests`,
`proofs/csp_pages_check.py`.
**Deliverable:** a base64url nonce alphabet pinned by a test, a checker that
reuses its session and refuses to measure a login page, RUNTIME §24, register and
report corrections, two scorecard mutations.

What worked: treating intermittency as information. A check that passes and then
fails on the same input is usually a check that is luckily right half the time.
Three consecutive fetches of one page, printed side by side, ended the guessing:
run 3's attribute read `&#x2B;4FPr…` while its header read `+4FPr…`.

What the fix was: nothing about the policy. Standard base64 emits `+`, Razor
HTML-encodes attribute values, and a browser entity-decodes before comparing — so
the control had been enforced correctly for six waves while every textual check of
it, mine included, failed roughly one response in three. Switching to base64url
made the text agree with the browser; the test asserts the alphabet over 200
responses, and 40 consecutive renders now show 0 mismatches.

The instrument problem, now seven for seven, and this one had two layers: the
checker first misread a layout comment as a `<script>` block, then kept measuring
a login page — which answers 200 — after its session had expired. A dead session
now fails the run instead of being reported as that page's verdict.

Also found by needing it: my scripted logins were spending the app's own
five-attempt budget every run, because the checker posted the form regardless of
the saved session. It now probes a protected page first.

### Addendum — the gate that was green because nothing ran it

`just sec` printed "1 open / 55 closed" every wave while a full-history secret scan
of the meta-repo reported four hits. The scan existed in proofs and in my shell
history; the build only had the pre-commit hook. `bin/secret-scan.sh` now runs in
`just sec` with two scopes: `range` (did this work introduce a secret) and
`history` (is there anything in history other than the two literals VULN-01 is
already open about). The second scope is the useful one — it fails on a secret it
does not recognise, which is exactly the case an allowlist would have hidden.

My first selftest canary was 48 copies of the letter `a`. The scan correctly
ignored it, so the "selftest" reported failure and I nearly read it as the scan
being broken. It was the canary being worthless: entropy rules exist to reject
that key. A synthetic value is only a test once you have watched it fail on its own.

### Wave 15 — the detection chapter was a paragraph

The report had recommended five alerts since the first pass and its own
"known weaknesses" table admitted nobody was told when something happened. The
truth was worse than the admission: `monitoring/prometheus/prometheus.yml` had no
`rule_files` directive, so Prometheus had never evaluated one rule. Seven rules and
a `promtool` unit test now cover it, and a real 401 burst fired an alert on the
running stack. Details in §6.18.

The mistake worth keeping is the mutation run. My first attempt reported all five
mutations "caught" and spent no thought on it — until the output showed the same
`path '/p/alerts.yml' does not exist` five times. Colima does not share `/tmp`, so
the container saw an empty directory; every mutation had "failed" because the rules
were invisible, not because the threshold moved. Rerun from `$HOME`, seven of seven
fail on the assertion. It is the same defect this review keeps finding in other
people's gates, committed by the gate I wrote to find them, and the fix is a message
that says which of the two happened.

Second one: `bin/pin-images.py --check` had been green since T-13 while three
compose references read `python:3.11-slim@sha256:A@sha256:A`. The digest regex was
anchored at the end, so any trailing digest counted as pinned. Requiring exactly one
digest caught them immediately.

Both are recorded in the register under VULN-58 rather than quietly repaired,
because "the gate I added last wave accepted malformed input" is the more useful
sentence.

## Wave 17 — an allowlist that checked a spelling, and a test decided by a coin

VULN-48 closed the upload gap by checking the extension. Reading it again the
next wave, the check was on a string and the stored `Content-Type` was whatever
the caller wrote into the multipart part — and that stored value is exactly what
`Preview` consults when choosing to render inline. So the uploader decided how
their own file would be served, and `<script>alert(1)</script>` named
`photo.png` was accepted. The bytes were never read by anything.

Content inspection now answers both questions: does the content match the
extension, and what is the true type to store. Executable containers are refused
whatever the name says, because that is the case an extension allowlist
structurally cannot see.

The more useful defect came from an unrelated run. `Middleware_emits_a_per_
response_nonce` still asserted the standard-base64 alphabet after the nonce moved
to base64url, so it passed only when the random nonce contained neither `-` nor
`_` — roughly half the time. It went green through several waves by luck, and it
went red here for a reason that had nothing to do with what I was changing.

That is the sixth time in this review that the test was wrong rather than the
code. It is worth naming: a suite that passes half the time is not a weak signal,
it is a different one, and it is the signal that teaches people to re-run until
green.

## Wave 18 — the fix's own blind spot

Storing a sniffed MIME type fixes uploads from now on and does nothing for the
rows already in the database, which carry what the uploader sent. `Preview` was
still choosing inline rendering from that column, so the wave that closed the
upload hole had left its weakest link exactly where it started. The serving path
now re-derives the type from the file.

Worth keeping: three of my own checks were wrong before the code was. One
scorecard condition grepped for the identifier `extensionAccepted`, which
`var extensionAccepted = true;` satisfies; my Download test seeded a stored type
that already matched the content, so it could not detect Download trusting the
column; and my first "make Preview trust the column" mutation landed in `Download`
because both functions contain the same line. Each was caught only by mutating,
and each mutation had to be rewritten once to be a real mutation.

## Wave 19 — an idle timeout that everyone read as a lifetime

`ExpireTimeSpan = 8h` with `SlidingExpiration = true` is an idle timeout. Every
request renewed it, so a session in continuous use never ended — the number
described abandonment, never a maximum. Six waves of records called it "8 h
sliding lifetime", and the phrase is why nobody looked again: it sounds like a
bound.

Worth keeping, in order of how much it cost:

- **`git checkout -- <file>` restores HEAD.** I used it to undo mutation 1, and
  the change under test was uncommitted, so it deleted the wiring the tests were
  measuring. The baseline then failed and looked like a defect in the new code.
  Mutations are restored from a backup and verified byte-identical now.
- **The row grepped the guard's name.** Mutation 4 replaced `return true;` with
  `return false;` inside the missing-stamp guard and the row stayed CLOSED,
  because the condition was still present. The name-not-property defect, in the
  row written to catch it, for the third time in this review.
- **`GetValue<int?>` throws on a typo.** My first `LifetimeFrom` used it, so a
  malformed setting crashed startup instead of falling back. The test caught it
  before the code shipped — the one place this wave where a test failed first.
## Wave 20 — the justification was true, of a different object

For several waves the record said `SameSite=Strict` was impossible on the staff
cookie because "a `Strict` cookie is not sent on the first navigation from a mail
client, which breaks the magic link". The sentence is correct about
`portal_session` — the cookie that link actually sets — and was never about the
Identity cookie, which a same-site form POST issues. A true statement attached to
the wrong object, and the object it was attached to was the one left weak.

Worth keeping: two facts settled it in a minute, and both were in the code the
whole time. The verify endpoint appends `portal_session`. And no external identity
provider is registered, so `GetExternalAuthenticationSchemesAsync()` returns
nothing — while the scaffolded external-login pages sit there making the
constraint *look* real. Removing that scaffolding would have made the truth
visible sooner.

The honest gap: SameSite is enforced by browsers. curl cannot show a cross-site
navigation behaving either way, so the user-visible half rests on reasoning plus
the assertion on the registered value. Saying that is better than running a check
that cannot fail.
## Wave 21 — the allow-list that allowed everything

Chasing a residual produced a different finding. The question was whether naming a
proxy yields a `Secure` cookie; the answer was yes, and the control in force was
not that one. Both forwarded-header trust lists were cleared, with a comment
explaining that this made `X-Forwarded-For` inert. Measured, an empty list makes
the middleware skip the peer check entirely: one header decided the client address,
and every partitioned rate limiter keys on it.

Three of my own measurements of this were wrong before the fourth was right, and
each looked like a verdict:

- the antiforgery cookie (its `SecurePolicy` is not `SameAsRequest`, so it never
  carries `Secure` — "plain" in every case, including the one that must differ);
- two app instances started concurrently, reporting the wrong one;
- a relative DLL path after `cd`, so the app never started and `http=000` was read
  as a result.

What fixed the diagnosis was printing the raw line instead of the verdict. That is
the same lesson as the mutation studies that "caught" a missing path: a check whose
failure mode is a plausible-looking pass is worse than no check, and the cheap
defence is to look at the evidence rather than at the summary.

Also worth keeping: an earlier wave had "proved" the opposite using the `write`
limiter while signed in — where the partition key is the user id, so the address
could not affect it. A measurement can be accurate and still not observe the
property it is cited for.
## Wave 22 — a service that had never been opened

Eleven waves of review produced 62 findings without reading `mailing-service/src`
once. It was scanned as a container, as a dependency graph and as a build input, and
it appeared in the threat model as a box on a diagram. Reading it took an hour and
produced two findings, because two properties made it invisible: it had **no test
project**, and its only interesting surface was a route no scanner reached.

`POST /send` was an unauthenticated relay — measured, an anonymous request mailed
`victim@elsewhere.example` and Mailhog received it — on a port published to every
interface, from the sender the organisation uses for real notifications. Separately,
the email templates concatenated broker event data into HTML, so a citizen's ticket
title arrived as markup under that same trusted sender.

The lesson is narrower than "read everything". Every technique used in this review
depends on either a scanner-visible surface or a test that can go red. A service
with one route and no suite is a blind spot *by construction*, and no amount of
careful scanning closes it. What closed it was reading, then giving the service the
two things it lacked: a route guard with a checker, and a test project.

Two of my own first attempts were the defect this review keeps naming. The template
test asserted the payload's absence (`DoesNotContain("onerror=")`) when the escaped
text legitimately still contains it — it described the input, not the property. And
the token helper accepted a bare `Authorization: <token>` because it stripped the
scheme only when present, which the unset-variable test had been asserting by
accident. Both now pin the binding rather than a spelling.
## Wave 23 — the money path, and a suite that had not compiled since June

`odoo-integration` turns a resolved ticket into an invoice. Reading it took an afternoon
and produced three defects, all of them downstream of one mechanical fact: the test
project had not compiled since June. An interface gained two members and the fake that
implements it was never updated, so `dotnet test` failed at build time — and nothing had
constructed the invoice state machine anyway, because that is where the money is.

What that hid: concurrent redelivery of one ticket created duplicate *posted* invoices
(the consumer starts a task per delivery and both the dedupe check and the create are
check-then-act); monetary values arriving on a message were posted unvalidated, including
a €0 invoice for every seeded resolution; and retryability was decided by substring
matching an exception message that carries Odoo's own error text.

Two of my own mistakes are worth keeping. The first "nothing to bill" guard used `<= 0`,
which filed a negative amount as an ordinary acknowledgement — the exact confusion the
change existed to remove. And the first negative-amount test asserted against a permissive
fake, so it measured the fake rather than the boundary; it now runs the real state machine
over the real invoice service and asserts that no RPC happens.

The transferable lesson is the one from `mailing-service`: a suite that cannot build is
indistinguishable from a suite that passes, in every report that cites it. Confirming the
build failure against unmodified `HEAD` in a throwaway worktree — rather than inferring it
from a diff — is what made the claim safe to write down.

## 2026-12-14 — the services a scanner had nothing to say about

`masala-web` and `garamatic-web` are nginx images serving built HTML, so SAST, DAST, SCA,
the image scan and the IaC scan all had nothing to report on them. That is not the same as
having nothing wrong: the controls on a service like this live in the server config, and
nobody had read it.

Three findings, all measured by curl against the running containers. `masala-web` answered
`/` with XFO, nosniff and X-XSS-Protection and `/assets/main-*.js` with **none of them** —
nginx replaces inherited `add_header` directives when a location declares its own, and the
cache location existed to add `Cache-Control`. `garamatic-web` declared no header at all.
`config-viewer.html` shipped an unpinned in-browser Tailwind compiler and four SRI-less
CDN resources on a site with no CSP.

The transferable part is what happened to the checker. Its first version reported
`VULN-69` **closed** while inspecting one `location` block out of three: it resumed on a
block's closing brace, which dropped the nesting depth and hid every later block. A second
bug truncated the server scope at a comment containing the word "location". Neither was
findable by reading, and the mutation test that was supposed to catch this had itself been
run against the broken parser, so it "passed". The checker now compares the number of
blocks it parsed against the number the file declares and fails on a mismatch — and that
coverage assertion immediately found a fourth instance of the same defect, in
`location /health`.

Two smaller ones from the same pass: a test that matched the *text* `cdn.tailwindcss.com`
failed on the comment explaining its removal (it now matches the tag), and a `prettier
--write` on `tailwind.config.js` reformatted 119 lines of a file that was not clean at
`HEAD`, which I reverted and reapplied as 16 lines. The habit worth keeping is the same
each time: run the check against the defect, not against a description of it.

## 2026-12-14 — the broker was a transport, not a boundary

Eleven containers authenticated to RabbitMQ with one account. The broker could answer "is
this caller authenticated?" and never "is this caller allowed?", and the consequence was
concrete: `mailing.queue` is bound to `email.send`, and `odoo-bridge` to
`event.invoice.create_requested` with auto-posting on, so one credential could mail anyone or
make the ERP post an invoice.

RabbitMQ's permission model has three parts and the stack exercises all of them in ways the
examples do not make obvious. Binding a queue is a **write** to that queue, and binding also
needs **read** on the exchange — both discovered from `ACCESS_REFUSED` messages against the
running broker, not from reading. Then the part that actually decides authority: `write` on
an exchange permits any routing key, so the publish allow-list has to be a topic permission
(`^event\.(ticket|email)\..*$` and so on), or the account is a shared credential with a
different name.

Two mistakes are worth keeping. The denial probe first printed **ALLOWED for all four**
attempts, including an account whose grants are deny-all: `basic_publish` is fire-and-forget
and the 403 arrives afterwards, so only `confirm_delivery()` makes the assertion mean
anything. And the offline checker passed three mutations it should have caught — it read the
seeder's deny-all from the grant table rather than the `rabbitmqctl` call that applies it, and
it accepted a *comment* mentioning the init script as proof the broker runs it. Both are the
same shape as defects this review has found in other people's gates: the check described the
intent instead of the effect.

## 2026-12-14 — the front door of the event bus, and a harness that had not started

The broker was finally a boundary, and then the boundary turned out to have a front door:
`portal/nginx.conf` proxied `/api/` to the gatekeeper **and injected the machine key**, so an
anonymous `POST :8093/api/ingest` published whatever event the caller named. Four seconds
later Mailhog held a payment receipt for the address in the payload. The SPA never used the
route — it calls `/api/portal/*` — so it had been dead weight with a credential attached.

Underneath, the ingestion endpoint republished any `event_type` it was handed, deliberately,
"for forward-compatibility". That sentence is the whole finding: forward compatibility is worth
something on an input edge, and this was an input edge straight into a money path. The contract
is now declared, absence means the intake types, present-but-empty refuses everything, and the
broker's topic permission is the same list rather than a namespace wildcard.

The expensive part was regression cover. `make test` had been printing a *dependency* failure —
the `odoo` healthcheck called `wget`, which that image does not contain — so no test in that
suite had run, and two services had also been given a broker host and no credentials. Fixed,
the suite ran for the first time in this review: 112 passed, 13 failed. Every failure is a
premise a security fix changed, which is recorded as an open finding rather than papered over
by relaxing assertions.

Then the cold start caught us. `make up` from a recreated broker left `odoo-bridge` dead on
`ACCESS_REFUSED - write access to exchange 'event_exchange.dlx'`: declaring a queue whose
dead-letter exchange is that exchange needs write on it, and the grant listed only
`event_exchange`. VULN-72's proof could not see it because it ran against a **warm** broker.
That is the lesson I would keep from this wave: an authorisation proof run against warm state
tests the authorisation, not the bootstrap.

The checker defects were the usual shape, twice in one wave. One row asserted that the literal
`configuredEventTypes is null` appeared in the file, so coalescing the read with `?? ""` left it
green; the other matched the word `wget` inside the comment explaining its removal. Both are
the name-not-property mistake, and both were found by mutating rather than by reading.
`bin/risk-matrix.py` also carried hardcoded expected totals that every new finding broke — it
reads them from the register now, because a gate that must be hand-edited per wave is a
formality.

## Wave: the integration gate, and three defects it was hiding (2026-12-14)

**What was harder than it looked.** The finding said "13 assertions drifted". Closing it meant
first proving that the gate could see anything at all, and it could not: the harness authenticated
with one shared key that *was* the identity, and `make test` built only the runner, so it tested
whatever image was cached. One run exercised a 12:14 build of `agentic-service` while the fix it
was meant to verify was written at 21:01. Two symptoms, eleven assertions and four configuration
defects. Four consecutive runs were needed to get from 13 failures to 0, and each run taught me
something the code could not.

**What surprised me.** The 500 on resolve was not the exception handler doing the wrong thing; it
was the exception handler never running. `AddExceptionHandler<GlobalExceptionHandler>()` registers
an `IExceptionHandler`, the pipeline calls `UseExceptionHandler("/Home/Error")`, and the page that
runs knew three exception types and always answered HTML. The mapping had been dead code for
months, and a layer below that `TicketResult.Fail(Exception)` was discarding the exception type so
nothing downstream could classify it. Three layers, and the visible one was the least important.

**What I got wrong, in order.**

- I fixed VULN-77 by enumerating the handlers that reach the ticket API, and missed
  `api_create_invoice`. The run said 502 for a route I had not read. Binding at the edge is the fix
  that cannot be forgotten; an enumeration is a list someone will fail to extend.
- I wrote the VULN-76 row with the pass count in the description ("9 suites green") before the run
  that would produce it. It was 10. I also wrote "all four staff-scoped REST routes" into the
  VULN-77 row after changing the check to assert a middleware. Both corrected; the habit is what
  mattered — a row that quotes a measurement taken later is a guess with a number in it.
- The VULN-78 check first asserted that the `Failure(...)` helper *existed*, and stayed green when
  the call site reverted to a hardcoded 500. The helper existing is not the property. Third time in
  this review that a row measured a name instead of a binding.
- `bin/risk-matrix.py` carries its own copy of all 88 threat rows. It *does* compare them to the
  register and fails on drift, which is why adding three findings produced six loud failures — but
  the copy is still a copy, and it will be edited in one place and forgotten in the other.

**What went right.** Reading the *response* instead of the status line, three times: the 401 with a
`Location:` header told me the API-key scheme was never consulted; the 502 with
`upstream_status=404` told me one of two mapper branches had been fixed and the other not; the
`409 Conflict` in the log told me the product fix had landed and only the assertion was stale. Each
was one curl away from a wrong conclusion.

**For next time.** A test suite is a gate only if it (a) is built from the tree under test, and
(b) speaks the current contract. Both were false here for months, and the suite's own failures were
the reason nobody looked — the failures looked like the product's fault.

## Wave: one experiment, one retracted explanation (2026-12-14)

I set out to fix the one structural weakness left in the test infrastructure — a fixture whose
authentication I had described twice as "the `IAuthenticationService` stub makes authorisation
inert". I wrote the patch, and then wrote the experiment that would prove the patch mattered: make
the stub answer `NoResult()` when the request carries no credential, and check that a credential-less
client is refused.

It was not refused. Still `200`. So the stub is **not** the mechanism, and the explanation I had
repeated in the register, in the report and in two worksheets was a plausible guess that had never
been tested. I reverted the patch rather than ship a change to a mechanism the measurement had just
excluded, and retracted the explanation in all three places.

That is the wave's only real output, and it is worth more than the patch would have been. The
pattern had been forming for several waves: a story that fits the observations, repeated until it
reads as established. This one took ten minutes to check and would otherwise have gone into a
graded report as fact.

What is established: the fixture sees a `200` where the real pipeline refuses, and the difference is
inside the fixture. What is not: why. The next thing to look at is the `services.BuildServiceProvider()`
call in the middle of `ConfigureTestServices` — which is a smell I had noticed and walked past
twice.

The lesson I want to keep: when a documented explanation names a mechanism, the cheapest possible
experiment is "remove that mechanism and see if the symptom goes". I had run mutations against my
own *checks* fourteen times in this review and never once against an *explanation*.

## Correction to the entry above: the retraction was wrong (2026-12-14)

The entry above records a retraction. The retraction was itself an unverified claim, and it was
wrong.

I replaced the stub's blanket `Success` with `NoResult()`, saw `200`, and concluded the stub was not
the mechanism — from a single run, whose only evidence for its own validity was that it disagreed
with me. Then I probed the same fixture four ways in one run instead: stub present or absent, crossed
with the `Authorization: Test` header present or absent. Result — `200` exactly when the stub is
there, `401` when it is not, and the header irrelevant in both cases, because no scheme named `Test`
is registered on that host. The stub is the mechanism. The original explanation stands, the
retraction is withdrawn, and I have said so in the register, the report and the worksheet rather than
quietly deleting it.

One real thing came out of it: that `Authorization: Test` line was decorative, and I had read it
twice as the thing that authenticated the fixture. It is now removed, with the measurement in a
comment where the next reader will find it.

What I want to keep from this: I had spent the review mutation-testing *checks* — fourteen times —
and never once noticed that a **retraction** is a claim with the same burden of proof as the claim it
replaces. A negative result from one run is weaker evidence than a positive result from one run: the
positive result has output you can inspect, and the negative one has only the absence you think you
just observed. The right response to "my experiment says the documented explanation is wrong" is not
to write a retraction; it is to run the experiment a second way first.

## Wave: a guard test that found a defect nobody could see (2026-12-14)

The smell I left uninvestigated last wave — a fixture calling `services.BuildServiceProvider()`
mid-configuration — turned out to be the least interesting part. I expected the schema setup
to be landing in a different store; measured, it was not, because EF caches its internal
provider by options and both providers therefore share one in-memory root. That is the second
time in two waves that measuring stopped me writing a false finding, which is worth noticing:
the write-up was ready and the experiment took ten minutes.

Writing the guard that pins that sharing then found something real. Asserting "the seeded row
is visible through the API" failed in the full suite and passed in isolation — because the
seed was conditional on the *whole table* being empty, and the fixtures share one in-memory
database for the entire process. Any earlier test writing there made `Any()` true, the seed
never ran, and every existing test still passed, since an empty list is a valid answer. Six
sibling tests passed with the seed disabled and with the seed pointed at the wrong database;
one guard failed in both cases. That ratio is the finding.

Two smaller things fell out. The `secret-scan.sh` range mode printed "no secret in 0
deliverable commits" — a pass over nothing — and while chasing it I found that `origin/main`
already contains this session's commit, put there by a route nobody in this repository runs.
I have stopped saying "nothing pushed" because it is not true, and I said so in the worksheet
rather than quietly dropping the claim.

What I want to keep: a test that asserts the *effect* of setup will find setup that does
nothing, and setup that does nothing is invisible to every test that only asserts a status
code. The guard is four lines. The defect it found had survived since the fixture was written.

## 2026-12-14 — the pipeline, and a check that could not fail

The DevOps criterion is 15 points for "multiple pipelines on different branches".
The repository had zero workflows, one branch, and a `just ci` whose two halves
both ended in `|| echo …` so it exited 0 no matter what. Three separate claims of
CI, none of which had ever run. Writing the workflows was the easy part;
`bin/check-workflows.py` exists because Actions cannot be executed locally, so
nothing here would notice a workflow naming a renamed target or a missing script
— the same "green for a reason unrelated to the claim" defect the review keeps
finding elsewhere.

Then I shipped that defect myself, one commit later. The first security job ran
`just sec` and expected a non-zero exit while findings are open. `just sec` does
not do that — the scorecard's report mode exits 0 by design, so the job would
have been green whatever the findings said. It now asks `just sec-strict`
separately and parses the open-id list, and I tested the step's shell against a
stubbed `just` with two different id lists to watch both branches.

Two smaller things were the same shape. `pre-commit` had never been installed,
so `just lint` had always taken its skip branch — the hook that was supposed to
guard every commit had never guarded one, and the first real run rewrote raw ZAP
output as a side effect. Evidence is now excluded from byte-level hooks and
restored from git, and I mutation-tested the exclusion in both directions.

And writing the access sheet caught me inventing a number: I asserted "page
loads, 300 per minute" and the real budgets are 5 sign-in attempts per 15 min,
100 page loads per 15 min, and a global token bucket of 50 refilling 10 every 10
seconds. A document written from memory instead of from the code is the same
failure as a check written from memory instead of from the property — and this
one would have been handed to a grader.

The blocker outranks all of it: six of seven pinned submodule commits are not on
their remotes, so the published repository cannot be cloned and every new job
would fail at its first step. The pipelines are correct and cannot run yet. That
needs a push, and pushing is not mine to decide.

## 2026-12-15 — CI that runs finds what the checker could not

The pipeline finally executed and found four defects, all invisible to the
static checker: an expired repository token, the integration job calling compose
without generating `.env`, compose loading `.env` from the compose file's
directory rather than the repo root, and a security job missing PyYAML. The
alert-rules check even passed locally under Colima while failing on Linux because
`mktemp -d` is `0700` and the Prometheus image runs as `nobody` — the mount hid
it on macOS. Each is now fixed and the fixes were validated as far as possible
without a runner; the next pipeline run is the real confirmation.

## 2026-12-24 — The endpoints nobody tested as two customers

VULN-46 fixed cross-customer access on attachments and projects, and the tickets
themselves were left open for every signed-in customer. The existing API tests used one
employee, so they could not see it. Asserting on the stored row mattered: the workflow
actions answer with the same redirect whether or not the write happened. The probe also
showed that VULN-16's row checks an option, not the behaviour it is named after.

## 2026-12-24 — The control was there; the argument went around it

Three reviews in one day found the same shape: a check applied to the wrong thing.
VULN-81 trusted "signed in" for ownership; VULN-16 checked an option the code did not
read; VULN-83 gated tools by name while the model chose the URL a name builds; VULN-84
let external intake publish the event the Odoo bridge bills. In each case a test that
asked the question the way a user would (two customers, the register form, a crafted
invoice id, the real gatekeeper handler) turned a suspicion into a failing assertion in
minutes.

What worked: asserting on the stored row rather than the status code; validating
identifiers before the approval step so a malformed argument cannot earn a grant; running
CI by `workflow_dispatch` on stacked PRs, which caught `main`'s own integration failure
(an unset bridge key in the test stack) before it reached a merge.

What did not: a first test fixture that failed 72 of 72 because the tool modules were not
imported — caught only by including a control that should pass. And the first fix script
aborted half-way on a comment it expected verbatim, leaving records and gates out of step
until the checkers said so. Doc anchors are code too.
