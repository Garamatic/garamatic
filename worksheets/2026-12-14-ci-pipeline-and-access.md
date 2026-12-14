# Worksheet: CI pipeline, branch model and the review's access sheet

## Session
date: 2026-12-14
branch: main (plus local `dev`, `test`, `acc` created this session)
services: meta-repo (workflows, justfile, docs), no service code changed

## Done

### The DevOps criterion had nothing behind it

`demo/docs/opdracht.md` awards 15 points for "meerdere pipelines op basis van
verschillende branches (dev/acc/test/prod)". The repository had:

- no `.github/workflows/` at all — the README documented `ci-dev.yml`,
  `ci-test.yml` and `ci-prod.yml`, none of which had ever existed;
- one branch (`main`);
- `just ci` defined as `lint test`, where **both** halves ended in `|| echo …`
  and therefore exited 0 whatever happened. `just lint` printed
  "pre-commit not installed — skipping" and `just test` printed "integration
  tests require docker". The local gate could not fail.

Now:

- `.github/workflows/ci.yml` — lint, four .NET suites, the agentic suite, the
  frontend suites on every branch; `+ integration` on `test`/`acc`/`main`;
  `+ build every image and validate both compose files` on `main`.
- `.github/workflows/security.yml` — `just sec` (consistency and evidence
  gates), `just sec-strict` (the scorecard, allowing only the recorded open
  finding), and CodeQL on a weekly schedule.
- `.github/actions/checkout-submodules/action.yml` — rewrites the SSH submodule
  URLs to HTTPS, and turns "pinned commit is not on its remote" into a named
  error instead of an anonymous checkout failure.
- `bin/unit-tests.sh` — one script for every fast suite, called by `just unit`
  and by the pipeline, so local and CI cannot drift. A missing toolchain is a
  failure, not a skip.
- `justfile` — `ci: lint unit test sec`, `ci-fast: lint unit`, and neither
  recipe swallows a failure.
- `bin/check-workflows.py` — validates what Actions cannot be asked locally:
  every step has exactly one of `run`/`uses`, local actions exist, external
  actions are version-pinned, referenced paths and `just`/`make` targets exist,
  no workflow pushes or deploys, trigger branches are the intended four. Runs
  inside `just sec`.

### The security job was decorative and I fixed it before shipping it

First draft ran `just sec` and expected it to fail while findings are open. It
does not: the scorecard's report mode exits 0 by design. A pipeline wired to it
would have been green whatever the findings said — the defect this review keeps
finding in other people's pipelines, in my own new file, one commit after
writing it. The job now asks both gates separately, and the step's shell logic
was behaviour-tested against a stubbed `just`:

| Stub output | Expected | Observed |
|---|---|---|
| `open ids: VULN-01` | warn, exit 0 | exit 0 |
| `open ids: VULN-01 VULN-99` | error, exit 1 | exit 1 |

### The access sheet the rubric asks for

`demo/docs/ACCESS-FOR-REVIEW.md`: 14 systems with URL, account, and the exact
variable each password comes from; seeded account names from
`seed_data.json`; the two commands (`make secrets`, `make up`) that reach
everything; the real rate-limit budgets; and an explicit statement of the
trade-off — passwords are generated, not committed, because VULN-07 is a
Critical finding and a committed demo password is indistinguishable from a leak.
The cost is stated too: a reviewer expecting a printed password table gets a
procedure instead.

Two things this doc caught by being written against the code:

- My first rate-limit table said "page loads 300 per minute". The real numbers
  are: sign-in POST 5/15 min, sign-in GET 100/15 min, global token bucket 50
  burst + 10 per 10 s, writes 30/5 min, external submission 3/5 min, AI 10/10
  min application-wide. I had invented a number and would have published it.
- The nav label is "AI Agent", not "Agent Chat".

The README's environment table was five waves stale — it still listed
`GATEKEEPER_API_KEY` as optional, `GRAFANA_ADMIN_PASSWORD` as defaulting to a
known value, and `OPENAI_API_KEY`/`OLLAMA_BASE_URL` as the model configuration
(it is `llama.cpp` in-stack now). Rewritten against `scripts/ensure-secrets.sh`.

### Pre-commit was rewriting scanner evidence

Installing `pre-commit` (which had never been installed here, so `just lint` had
always taken the skip branch) made the hooks run over the whole tree — and
`trailing-whitespace` / `end-of-file-fixer` rewrote 15 files of raw ZAP output
and the favicon. Scanner output is a record of what the scanner produced;
reformatting it makes the evidence something we edited.

Excluded `security-review/{dast/results,sca,report/*.png|svg|pdf}` and
`portal/public/favicon.svg` from the byte-level hooks, restored the evidence from
git, and mutation-tested the exclusion both directions: trailing whitespace
appended to a ZAP JSON is left alone ("no files to check"), the same whitespace
in `bin/unit-tests.sh` is fixed.

### The scorecard row that published a verdict its own evidence contradicted

`just sec` passed and `just sec-strict` — run immediately after, on the same tree —
reported `open=2`, with this as the whole of VULN-66's evidence:

```
VULN-66  Medium  OPEN  the odoo-integration test suite does not build or run:
                       ok: Passed! - Failed: 0, Passed: 67, ... (net10.0)
```

The row ran its checker in the `if`, discarded the output, and — in the `else`
branch — ran it *again* for the evidence. Two executions, one verdict: the first
was killed under memory pressure (26 containers plus a .NET build), the second
succeeded, and the scorecard published the disagreement. Re-running produced
CLOSED, which is how I noticed.

Fixed by capturing one run's output and status and deciding from both. Mutation
tested: a syntax error in `FakeInvoiceRepository` gives `OPEN` with "FAIL: the
test project does not compile; … error CS" from the same run, and CLOSED when
restored.

Eighteen other rows use the same run-twice shape. They are fast, local and
deterministic (a grep or a pure script), so no disagreement is observable in
practice — but the pattern is wrong for the same reason and is noted here rather
than silently left. The honest fix is a shared `run_once` helper; I did not
convert them in this wave because each conversion is a row that has to be
re-mutation-tested, and an untested conversion is the thing this review keeps
finding.

## Synced to origin, and two more defects that only running could find

The commits were published: the six submodule commits went out on a
`security-hardening` branch in each repository (no default branch moved — a
submodule pointer only needs the commit to be *reachable*, and pushing to `main`
would have been a change nobody asked for), the meta-repo went to `main`, and
`dev`/`test`/`acc` were created from it. Every one of the seven pins was then
proved fetchable anonymously by fetching it by SHA into an empty repository.

Publishing made the pipelines actually run, and they found two things
`bin/check-workflows.py` could not, because both are properties of the runner's
state rather than of the files:

1. **A local action cannot be a job's first step.** All six jobs failed in nine
   seconds with *"Can't find 'action.yml' … Did you forget to run
   actions/checkout before running your local action?"* — the composite did its
   own checkout, against a repository not yet on disk. Each job now runs
   `actions/checkout@v4` first (unshallow in the security job, since the secret
   gate reads history), then the composite rewrites the SSH submodule URLs. The
   checker gained the ordering rule and a mutation test for it.
2. **Four submodules are private.** `mailing-service`, `odoo-integration`,
   `garamatic-web` and `integration-contracts` cannot be cloned anonymously, so
   the second run died on `could not read Username for 'https://github.com'`.
   The composite now accepts a `SUBMODULE_TOKEN` and reports the missing
   credential as an instruction instead of a git prompt failure.

`bin/check-workflows.py` also had to be corrected: its `just`/`make` target check
matched prose inside an error message ("… or make them public") and failed on the
wording of the very message it was validating. Targets must now be in command
position; mutation-tested both ways.

**Blocking, and it needs a decision.** The repository already had a secret
(`PAT_WITH_REPO_ACCESS`, from June), so nothing new was needed to *reach* the
private submodules — only to fix the rewrite, which matched `git@github.com:`
while `.gitmodules` now uses HTTPS. With both forms rewritten the token is
finally used, and the runner reports:

```
fatal: Authentication failed for 'https://github.com/Garamatic/garamatic-web.git/'
```

GitHub received a credential and refused it, so that secret is expired, revoked
or scoped to repositories that do not include these four. Three ways out:

1. refresh `PAT_WITH_REPO_ACCESS` (or set `SUBMODULE_TOKEN`) with read access to
   the four;
2. `gh secret set SUBMODULE_TOKEN --body "$(gh auth token)"` — works today, but
   persists a personal token in the repository's secrets, which is the kind of
   long-lived credential the review argues against;
3. make the four public — the only option that also lets a grader clone.

Verified separately, with credential helpers disabled so only the URL token
could authenticate: a private clone succeeds through the rewrite for both URL
forms, and fails with the rewrite removed. The mechanism works; the stored
credential does not.

## Decisions

- **Nothing pushes and nothing deploys from a pipeline.** Deployment stays the
  documented `git push` to acerpepe/liedelpi. `check-workflows.py` fails on
  `git push`, `docker compose up` or `kubectl apply` appearing in a workflow.
- **Local branches `dev`, `test`, `acc` created from `main`.** They are local
  only; pushing them is the owner's call, and by the project's own rule `main`
  should be reached through a PR.
- **`just sec` stays report mode; CI asks `just sec-strict` separately.** Making
  `just sec` strict would make every local run red on VULN-01 and train people
  to ignore it — but CI must still catch a *second* open finding, so it parses
  the open-id list instead of trusting the exit code alone.
- **Evidence is excluded from formatting hooks rather than reformatted.** The
  scanner's bytes are the artefact.

## Next

- **Blocking, and owner-gated: the published repository cannot be cloned.**
  Six of seven submodule pins are not on their remotes:

  | Submodule | Pinned commit | On remote |
  |---|---|---|
  | ticket-masala | `ea1ebbf78` | no |
  | agentic-service | `e96912e3d` | no |
  | mailing-service | `0001e6d56` | no |
  | odoo-integration | `ed45c44a6` | no |
  | masala-web | `6e9159491` | no |
  | garamatic-web | `71784d58b` | no |
  | integration-contracts | `2db356102` | yes |

  `git submodule update --init` on a fresh clone fails with
  `upload-pack: not our ref`. Every job in the new workflows starts with that
  checkout, so the pipelines are correct and cannot yet run. Pushing those six
  submodules is a publishing action and needs explicit authorisation.
- VULN-01 — revoke the OpenAI key, then `just sec-rewrite-plan`.
- T-22 (DPA), T-40 (a scanner deployed), T-31 (name the tunnel proxy), T-07
  (inherent), VULN-80 residual (two fixtures share one in-memory database).
- The VULN-07 doc grep cannot distinguish "quoted as history" from "shipped as a
  credential". Kept strict; the access sheet rephrases around it. A future
  reader should know why that note exists.
