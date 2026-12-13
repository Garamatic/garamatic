# ZAP active (attack) scan — 2026-12-13

The scans in `results/zap-live-*` are **baseline** (spider + passive rules). This
directory holds the first **active** scans, which send real attack payloads
(SQL injection, XSS, command injection, SSTI, path traversal, XXE, and the rest of
the ZAP active rule set).

## How it was run

`zap-full-scan.py` was tried first and is unusable on this host: it reaches its
`pre_exit` hook and exits **without writing a report** — reproducibly, with the
active scan still in progress, and with no summary line. Two other routes informed
that conclusion:

* report paths are prefixed with `/zap/wrk` by the scripts themselves, so an
  absolute `-r /zap/wrk/x.html` becomes `/zap/wrk/zap/wrk/x.html` and the report job
  fails with `NoSuchFileException`;
* `zap-baseline.py` writes reports fine with a **relative** name, which isolates the
  failure to the full-scan driver rather than the mount or the permissions.

The working route is the Automation Framework with an explicit `activeScan` job and
`report` jobs (`zap-active-tm.yaml`, `zap-active-portal.yaml`):

```bash
just dast-active          # ticket-masala
just dast-active-portal   # portal
```

## Results — unauthenticated surface

### portal:8080 — 5 URLs reached

| Risk | Rule | Alert | Instances |
|---|---|---|---|
| Medium | 10055 | CSP: style-src unsafe-inline | 3 |
| Medium | 90003 | Sub Resource Integrity Attribute Missing | 3 |

**0 High-risk alerts.** Every Medium is one the baseline already reported and this review already triaged (CSP `unsafe-inline`/`unsafe-eval`, SRI, cross-domain JS).

### ticket-masala:8080 — 10 URLs reached

| Risk | Rule | Alert | Instances |
|---|---|---|---|
| Medium | 10055 | CSP: Wildcard Directive | 5 |
| Medium | 10055 | CSP: script-src unsafe-eval | 5 |
| Medium | 10055 | CSP: script-src unsafe-inline | 5 |
| Medium | 10055 | CSP: style-src unsafe-inline | 5 |
| Medium | 90003 | Sub Resource Integrity Attribute Missing | 5 |
| Low | 10017 | Cross-Domain JavaScript Source File Inclusion | 5 |

**0 High-risk alerts.** Every Medium is one the baseline already reported and this review already triaged (CSP `unsafe-inline`/`unsafe-eval`, SRI, cross-domain JS).

## What the active scan adds

The passive baselines could not answer the question this review cares most about:
*does the application actually resist injection?* It does, on the surface the
attack rules could reach:

* **No SQL injection** — including the parameterised FTS5 query in
  `EfCoreKnowledgeSnippetRepository`, which the scanner probed on the routes it
  could reach without a session;
* **No reflected or DOM XSS**, no command injection, no SSTI, no path traversal,
  no XXE, no open redirect;
* the earlier finding that alert 10031 (*User Controllable HTML Element
  Attribute*) is a false positive holds under attack payloads, not just under the
  one hand-written probe.

That is a negative result, and it is worth stating as one: it is the difference
between "we found no injection issues" and "we tried and did not find them".

## What it does **not** cover — and why

The authenticated staff surface was **not** actively scanned. Two attempts, both
documented rather than silently dropped:

1. **Cookie injection via a `replacer` job.** A real session cookie was obtained
   (form login with the seeded admin account, antiforgery token included). ZAP's
   replacer only *replaces* a header that is already present; the spider never sends
   a `Cookie` header, so the rule never fired and the scan stayed on the login wall.
2. **Form-based authentication in the context.** Configured with
   `loginPageUrl`/`loginRequestUrl`/`loginRequestBody` and an antiforgery placeholder
   (`{%token%}`), plus response verification. The spider still reached only 10
   unauthenticated URLs, so the placeholder is not the substitution syntax this ZAP
   build expects.

Evidence for both: in `zap-active-auth.json` the URL set contains only
`/Identity/Account/{Login,Register,ForgotPassword}`, `/Culture/SetCulture` and
`/Identity/Domain/SetDomain` — no ticket, project or admin route.

Consequence: the routes that handle ticket text, comments, attachments and the AI
endpoints were never attacked with payloads. Those remain covered by code review and
by the unit tests, not by an active scan. Reported as a gap in §10 of the report.

## Notes on two alerts the active rules re-raised

| Alert | Verdict | Evidence |
|---|---|---|
| 40038 *Bypassing 403* — `GET /assets%20/` returns 200 | **False positive**, tested | `/assets/` is a genuine 403 (nginx autoindex denied). `/assets%20/` does not reach the directory: it falls through `try_files` to the SPA shell, and so does any unknown path (`/nonexistent-path/` → 200 `index.html`). No file contents are exposed |
| 90028 *Insecure HTTP Method — DELETE* | **False positive**, read from source | `DELETE /api/portal/session` is the citizen logout (`PortalsController.DeleteSession`): it deletes the session cookie and returns 204. DELETE is the correct verb, and an unauthenticated caller has no cookie to clear |

## Environment note

The concurrent scans (ZAP uses ~2 GB for its JVM, on a 7.7 GB VM) OOM-killed the
`llama` container: `docker ps` showed `Exited (137)`. That is an artefact of
scanning a full stack on a laptop, not a finding about the stack — but it is the
kind of thing that is only visible if the environment is watched while testing, so
it is recorded and the container was restarted (`healthy`) afterwards.

## Limitation of scope, stated plainly

ZAP reaches the targets over the compose networks (`garamatic_edge`, `garamatic_app`),
so these scans see the containers, not the Cloudflare tunnel, and they ran against the
demo dataset. Active scanning of a production system needs authorisation and a
restorable snapshot; this was a local demo with synthetic data.

---

# Authenticated active scan of the staff surface — 2026-12-13

Everything above scanned the *login wall*. This is the scan behind it.

## Why a proxy, and not ZAP authentication

Both ZAP mechanisms had already failed against this app: a `replacer` job only replaces
a header that is already present (the spider never sends `Cookie`), and the
form-authentication job needs the antiforgery field substituted from the login page.
Attempting a third configuration would have tested ZAP, not the application.

Instead the session is injected **on the wire**: `auth-proxy.py` runs on
`garamatic_app` next to `ticket-masala`, adds the `.AspNetCore.Identity.Application`
cookie to every upstream request, and publishes no port. ZAP scans the proxy, sees a
site that always looks signed in, and never has to model the login flow. The cookie is
read from a file under `~/.cache` (never the repo), is never logged, and never appears
in a response. Reproduce with `just dast-active-staff`.

The proxy's own authentication was verified before the scan, because a scan of a proxy
that is not injecting anything would look identical to a clean result:

```
direct, no cookie                401
proxy /api/v1/work-containers    200   3966 bytes  [{"id":"0b71ca5f…
proxy /                          200  27963 bytes  <!DOCTYPE html>
proxy /Ticket                    200  99370 bytes  <!DOCTYPE html>
```

## Reach

```
spider: 1,375 URLs found from the authenticated seed, max depth 6
active: 12-minute cap, 2 minutes per rule
```

For comparison, the unauthenticated passes reached 5–10 URLs. The difference is the
whole staff surface: ticket lists and detail pages, search, the batch export, the
knowledge base, projects and the admin screens.

## Result — 0 real findings, 2 Highs tested and rejected

| Risk | Rule | Alert | Instances | Verdict |
|---|---|---|---|---|
| High | 40014 | Cross Site Scripting (Persistent) | 1 | **False positive** — see below |
| High | 6 | Path Traversal | 16 | **False positive** — see below |
| Medium | 10055 | CSP: wildcard / `unsafe-eval` / `unsafe-inline` (script, style) | 20 | Known, T-38; already recorded |
| Medium | 90003 | Sub Resource Integrity missing | 5 | Known, VULN-24; already fixed on the static pages |
| Low | 10017 | Cross-domain JavaScript inclusion | — | Known (CDN scripts) |

### 40014 “Persistent XSS” — rejected by measuring the response

ZAP's evidence was a `<script>` payload echoed at
`GET /TicketBatch/ExportTickets`. The question that decides it is what the response
*is*, so I fetched it and read the headers:

```
content-type:        text/csv
content-disposition: attachment; filename=tickets-export-20261213.csv
x-content-type-options: nosniff
contains payload verbatim: False
```

A CSV download with `attachment` and `nosniff` is not rendered as HTML, and the payload
is not in the body at all. This is the export behaving correctly; the alert is an
artefact of the rule seeing a parameter name it recognises (`Description`) being echoed
into a file.

### 6 “Path Traversal” — rejected by attacking the route

All sixteen instances were `POST /KnowledgeBase/Edit/{id}` with the `Id` parameter set
to its own GUID and **empty evidence**. Sending traversal payloads to the same route:

```
/KnowledgeBase/Edit/..%2f..%2f..%2fetc%2fpasswd   404
/KnowledgeBase/Edit/%2e%2e%2f%2e%2e%2fapp.db      404
/KnowledgeBase/Edit/not-a-guid                    404
```

The route binds `{id}` to a `Guid`, so anything that is not a GUID matches no route.
No file content, no error detail, no traversal.

## What the authenticated scan adds

**No injection reaching the staff-facing inputs.** With a real session and 1,375 URLs —
ticket prose, comments, search terms, knowledge-base bodies, project fields — the active
rule set found no SQL injection, no reflected or DOM XSS, no command injection, no SSTI,
no XXE, no open redirect. That is a negative result on the surface that holds the data,
which is the claim the earlier scans could not make.

Two caveats stated plainly:

* the seeded dataset is small (22 work items, 7 projects), so input coverage is broad but
  data variety is not;
* it does not cover the authenticated **agentic** routes, which have their own scan in
  `../dast/README.md`.

## This scan writes — and that is itself evidence

An active scan sends `POST`/`PUT`/`DELETE`, and against this application it must: the
demo has no read-only mode. A full run **created 812 work items and deleted the 7 seeded
projects**. The database was restored by recreating the container (the SQLite file lives
in the container layer, so startup seeding rebuilds it), verified back at 22 work items
and 7 projects.

That is an operational warning for anyone re-running it — and, read the other way, it is
the impact statement for **VULN-31**: those same four verbs were reachable with *no*
credentials before that finding was fixed. The scan needed a session to destroy the
dataset; an anonymous caller did not.

## Reproduced by the recipe, not just by hand

The first run was assembled from commands typed into a shell. `run-staff-scan.sh` was
then executed on its own, end to end (`just dast-active-staff`, 2026-12-13 17:15–17:30),
to check that the artifact and the claim agree:

```
→ obtaining a staff session
→ starting the cookie-injecting proxy
→ running the active scan against the proxy (~10 min)
spider found 1,357 URLs
→ triage
alert types: 14 | {'High': 2, 'Medium': 5, 'Low': 1, 'Informational': 6}
  High    Cross Site Scripting (Persistent)   x1
  High    Path Traversal                     x17
  Medium  CSP: Wildcard Directive             x5
  ...
```

Same result as the hand-built run: the two Highs are the same two false positives, the
Mediums are the known CSP/SRI alerts. The script's cleanup trap was verified too — both
containers removed, `session.cookie` deleted — and the data was re-seeded afterwards.

One defect in the script was found by running it: the files were created `600`, so the
first invocation failed with `PermissionError`. They are `755` now. A recipe that was
only syntax-checked would have looked correct in the report and failed for the next
person who tried it.
