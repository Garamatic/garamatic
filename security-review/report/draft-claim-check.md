# Draft check — `SoftwareSecurity.docx` sections 1–4 against the code

Checked 2026-12-12 against `ticket-masala/src/TicketMasala.Web` in this
repository. Purpose: the rubric grades **technical accuracy**, and the draft's
threat table states mitigations in the present tense ("We turn on…", "Every
query checks…"). A grader reading the code would treat those as claims of
implementation. Each claim below is marked:

- **Accurate** — the code does this.
- **Partial** — some of it exists; the rest is missing or different.
- **Inaccurate** — the code does not do this (or does the opposite).
- **N/A** — the claim does not fit this system.

Recommendation for the report: keep every threat, but split the mitigation
column into **"In place (evidence)"** and **"Recommended"**, and set "rating
after mitigation" only from what is actually in place.

## Summary

| Threat | Verdict | One-line reason |
|---|---|---|
| T1 Brute force / credential stuffing | **Partial** | Strong password policy and login rate limit exist; lockout is configured but **switched off at login** |
| T2 Session hijacking | **Partial** | HttpOnly + HSTS yes; cookie is `SameSite=Lax`, **8 h sliding**, `Secure` only in Production |
| T3 Password reset abuse | **Accurate** | Identity token providers; reset page rate-limited |
| T4 SQL injection | **Accurate** | EF Core; the one raw query is parameterised |
| T5 CSRF | **Partial** | No global filter; 33 of 41 POST actions have tokens; `SameSite=Lax` helps |
| T6 Over-posting | **Accurate** (heuristic) | No controller action binds an entity type directly |
| T7 Repudiation | **Accurate** | `AuditService` records user, action, property, old/new value, time |
| T8 IDOR | **Partial** | `CanView` on ticket detail; **missing** on attachment download and AI roadmap |
| T9 Stored XSS | **Inaccurate** | 40 `innerHTML` assignments incl. unsanitised AI output; CSP allows `'unsafe-inline'` and `'unsafe-eval'` |
| T10 Error details | **Accurate** | Developer page only in Development |
| T11 Harmful uploads | **Inaccurate** | No type/size check, no malware scan; anonymous portal upload saved under `wwwroot` |
| T12 Denial of service | **Partial** | Rate limiter exists but only on login/register/reset and two API routes |
| T13 Missing role checks | **Partial** | Global authenticated-user fallback (not in Development); anonymous destructive `SeedController` |
| T14 Over-privileged DB user | **N/A** | Production uses a SQLite file — there are no DB users |

Also in sections 1–2: the architecture lists **SQL Server** as the database;
`appsettings.Production.json` configures SQLite (`/app/data/masala.db`). SQL
Server is supported by code (`DatabaseServiceCollectionExtensions.cs`) but not
configured. "MCV" should be "MVC".

## Detail and evidence

### T1 — Partial
- Password policy: 8 chars, digit, upper, lower, non-alphanumeric, 2 unique
  chars — `Extensions/WebApplicationBuilderExtensions.cs:59-64`. ✔
- Lockout configured: 5 attempts, **5 minutes** (draft says 15) — `:65-67`.
- **Lockout never triggers**: `PasswordSignInAsync(..., lockoutOnFailure: false)` —
  `Areas/Identity/Pages/Account/Login.cshtml.cs:135` and `:169`. ✘
- Login rate limiting: sliding-window policy `login` on Login, Register,
  ForgotPassword — `Login.cshtml.cs:24`, `Register.cshtml.cs:27`,
  `ForgotPassword.cshtml.cs:22`, policy at `WebApplicationBuilderExtensions.cs:266`. ✔
- 2FA: Identity scaffolding supports it (`result.RequiresTwoFactor`, `:175`); it
  is **not required** for admins or project managers. ✘
- Fix: `lockoutOnFailure: true` (one-line change ×2).

### T2 — Partial
- `HttpOnly = true` ✔; `SameSite = Lax` (draft: Strict) ✘;
  `SecurePolicy` = Always only `IsProduction()` ✔/✘; `ExpireTimeSpan = 8 h`,
  `SlidingExpiration = true` (draft: 30 min) ✘ —
  `WebApplicationBuilderExtensions.cs:94-102`.
- `UseHsts()` and `UseHttpsRedirection()` outside Development ✔ —
  `Extensions/WebApplicationExtensions.cs:56`, `:75`.

### T3 — Accurate
- Identity default token providers (`.AddDefaultTokenProviders()`), scaffolded
  ForgotPassword/ResetPassword pages, rate-limited.
- Related weakness for the report: `RequireConfirmedEmail = false` —
  `WebApplicationBuilderExtensions.cs:69` (register finding VULN-16).

### T4 — Accurate
- One raw query: `FromSqlRaw(sql, searchTerm)` with a `{0}` placeholder, which EF
  Core sends as a parameter — `Repositories/EfCoreKnowledgeSnippetRepository.cs:49`.
  Wording fix: "we never build SQL strings ourselves; the single raw FTS5 query
  is parameterised".

### T5 — Partial
- No `AutoValidateAntiforgeryTokenAttribute` global filter (searched
  `Extensions/*.cs`, `Program.cs`). ✘
- `[ValidateAntiForgeryToken]` on 33 of 41 `[HttpPost]` actions. Without it:
  `TicketController.GenerateAiSummary`, `ProjectsController.GenerateAiRoadmap`,
  `ProjectTemplateController.AddTicket` / `DeleteTicket`,
  `ImportController.ExecuteImport`, `NotificationController.MarkAllRead`,
  `DomainController.SetDomain`, and the anonymous `PortalsApiController.Submit`.
- `SameSite=Lax` blocks cross-site POSTs carrying the cookie in current
  browsers, which reduces real exploitability.

### T6 — Accurate (heuristic)
- No `[HttpPost]` action takes `Ticket`, `Project` or `ApplicationUser` as a bound
  parameter; actions use view models. Checked by pattern, not by reading every
  action.

### T7 — Accurate
- `AuditLogEntry` stores `TicketId, Action, PropertyName, OldValue, NewValue,
  UserId, Timestamp`; `AuditService` is called from 10 places.

### T8 — Partial
- `TicketAuthorizationService.CanView` is enforced for ticket detail and AI
  summary — `Modules/Tickets/TicketModule.cs`. ✔
- **Attachment download has no ticket-access check**: `Download(Guid id)` loads
  the document by id and returns it; the class only requires login —
  `Controllers/TicketAttachmentsController.cs:12`, `:74-83`. Any customer with a
  document id gets the file (ids are GUIDs, so not guessable, but leaked ids work). ✘
- `ProjectsController.GenerateAiRoadmap` loads any project by id for the Customer
  role, no ownership check — `Controllers/ProjectsController.cs:352-375` (AI-03). ✘
- Portal tickets are keyed on an unverified email (VULN-04). ✘

### T9 — Inaccurate
- Razor encodes by default ✔. `Html.Raw` appears 13×, all feeding chart data
  (`Json.Serialize(...)` or `ViewBag` strings) — `Views/Dashboard/TeamDashboard.cshtml`,
  `Views/Manager/CapacityForecast.cshtml`, `Views/Dispatch/DispatchBacklog.cshtml`.
  Not user prose, but `ViewBag` strings are unencoded.
- **40 `innerHTML` assignments** in views/JS. The AI summary and roadmap are
  rendered with `marked.parse(...)` into `innerHTML`; the `sanitize` option was
  removed from marked in v5 and the bundled v15 passes `<img onerror>` through —
  proven by execution (`proofs/AI-RESULTS.md` §3, finding AI-01). ✘
- CSP: `script-src 'self' 'unsafe-inline' 'unsafe-eval' …` —
  `Middleware/SecurityHeadersMiddleware.cs:26`. It does **not** block inline
  scripts. ✘

### T10 — Accurate
- `UseDeveloperExceptionPage()` only `if (env.IsDevelopment())`, otherwise
  `UseExceptionHandler("/Home/Error")` — `Extensions/WebApplicationExtensions.cs:38-55`.

### T11 — Inaccurate
- A `SafeFileUploadAttribute` (size + extension allowlist) exists in
  `Utilities/SecurityValidationAttributes.cs` but is **applied nowhere**. ✘
- Staff attachments: `TicketAttachmentsController.Upload` checks only
  `file.Length == 0`; stored with a random GUID name in `App_Data/Uploads`
  (outside `wwwroot`) ✔ — `Engine/Core/DiskFileStorageService.cs:21,33`.
- **Anonymous portal upload** (`PortalsApiController` is `[AllowAnonymous]`,
  `Submit` at `:77`) writes to `wwwroot/uploads/portal`, i.e. a publicly served
  folder, as `"{Guid}_{client file name}"`, with no type or size check —
  `Controllers/PortalsApiController.cs:132-143`. ✘
- No malware scanning anywhere. ✘

### T12 — Partial
- `AddRateLimiter` with `api`, `login`, `ExternalSubmission` policies —
  `WebApplicationBuilderExtensions.cs:254-285`; applied only to the three Identity
  pages and two `TicketsApiController` routes. No per-user limit on ticket
  creation or uploads; AI routes unlimited (AI-07). ✘

### T13 — Partial
- `FallbackPolicy = RequireAuthenticatedUser()` — but **only when not Development
  or Testing** — `WebApplicationBuilderExtensions.cs:84-90`. ✔/✘
- Controllers without class-level `[Authorize]`: `TicketsApiController`,
  `CultureController`, `DomainController`, `HomeController`, `PortalsApiController`,
  `SeedController`. `SeedController` exposes `DeleteAllUsers` / `ResetDatabase`
  (register VULN-11). ✘

### T14 — N/A as written
- Production: `"DefaultConnection": "Data Source=/app/data/masala.db"` —
  `appsettings.Production.json:4`. SQLite has no database users or grants, so
  "a database user that can only read and write its own tables" cannot apply.
- Equivalent control for SQLite: run the container as a non-root user, restrict
  the data directory's file permissions, keep the DB file off any web-served path.
