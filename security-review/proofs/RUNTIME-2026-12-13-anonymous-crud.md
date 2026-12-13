# Runtime evidence — anonymous CRUD on the project API (2026-12-13)

Verbatim record of how VULN-31 and VULN-32 were found and closed. Every line was
produced by a command run against the live demo stack on this host; nothing here is
inferred from reading code alone.

Environment at the time of discovery: `demo/docker-compose.yml`, container
`garamatic_demo_ticket_masala`, `ASPNETCORE_ENVIRONMENT=Development`, demo dataset
(7 projects, synthetic).

## 1. VULN-31 — anonymous full CRUD on `/api/v1/work-containers`

### Why the code review missed it

`WorkContainersController` carried no `[Authorize]` attribute. The only thing that
protected it was the global fallback policy, and that policy was installed *inside an
environment check*:

```csharp
if (!builder.Environment.IsDevelopment() && !builder.Environment.IsEnvironment("Testing"))
{
    options.FallbackPolicy = new AuthorizationPolicyBuilder()
        .RequireAuthenticatedUser()
        .Build();
}
```

The demo deployment runs `ASPNETCORE_ENVIRONMENT=Development`, so the fallback did not
exist and the endpoint had no authorization at all. A static scan reading the
controller alone sees "protected by the global default"; the default was gone.

### Proof (unauthenticated, no cookie, no key)

```
1. anonymous GET        -> 200, 7 projects
   harvested managerId=e00e0ac0… customerId=fb03d26c…
2. anonymous POST       -> 201
   created id=d88699d2… name='SECURITY-REVIEW throwaway (delete me)'
3. anonymous PUT        -> 204
4. anonymous DELETE     -> 204
5. projects after       -> 7 (was 7)
   throwaway still present: False
```

The read leaks `managerId` and `customerId`, which are exactly the foreign keys the
create requires — so the endpoints chain. The throwaway record was removed by the same
anonymous DELETE, leaving the dataset as found.

Non-destructive probes that isolate the authorization question without writing:

```
DELETE random guid -> 404   (404 = the action ran; authorization allowed it)
PUT    random guid -> 404
GET    random guid -> 404
```

`405` would have meant "method not routed"; `401`/`403` would have meant "refused".
`404` means the request reached the action and the record simply did not exist.

### Fix

Two changes, both in `ticket-masala`:

1. the fallback policy is installed unconditionally, so secure-by-default no longer
   depends on the environment name;
2. `[Authorize(Roles = "Admin,Employee")]` on `WorkContainersController`, so the
   endpoint does not rely on a global default at all.

Endpoints that are genuinely public already declared it: `PortalsApiController` and
`CultureController` both carry `[AllowAnonymous]`.

### Verification after the fix (live containers)

```
GET /api/v1/work-containers (with staff cookie)     200
GET /api/v1/work-containers (anonymous)             401
GET /Employee                                       302
GET /Identity/Account/Login                         200
GET /Culture/SetCulture?culture=fr                  302
GET /api/portal/tickets (no session)                401
```

No collateral damage: the public surfaces still answer, the staff surface still works.

### Regression test, and proof that it can fail

`WorkContainersApiAnonymousAccessTests` (no authentication mock; Development
environment) asserts the anonymous requests are refused. Mutation-tested by reverting
both halves of the fix:

```
anonymous GET /api/v1/work-containers returned 200; it returned 200 before VULN-31 was fixed
anonymous GET /api/v1/work-containers/{guid} returned 404; …
anonymous POST returned 500; it returned 201 before VULN-31 was fixed
Failed!  - Failed: 3, Passed: 0, Total: 3
```

Full suite with the fix restored: **379 + 73 = 452 passed**.

## 2. VULN-32 — stack traces returned to unauthenticated callers

The same request that proved the authorization gap also surfaced the error body. In
Development, an unfiltered exception is rendered by the developer exception page:

```json
{"type":"https://tools.ietf.org/html/rfc9110#section-15.6.1",
 "title":"System.ArgumentException","status":500,
 "detail":"Invalid user ID (Parameter 'userId')",
 "traceId":"00-f11ae08f2e10b3cb97e48a092dcd383c-…",
 "exception":{"details":"System.ArgumentException: Invalid user ID (Parameter 'userId')\n
   at TicketMasala.Web.Engine.Projects.ProjectWorkflowService.CreateProjectAsync(NewProject viewModel, String userId)\n
   at TicketMasala.Web.Controllers.Api.V1.WorkContainersController.Create(WorkContainerDto container)\n
   at Microsoft.AspNetCore.Mvc.Infrastructure.ActionMethodExecutor…"}}
```

Internal type names, method names, call order and class layout, returned to a caller who
presented no credentials. `demo/docker-compose.tunnel.yml` publishes this same stack
(`tickets.$(CLOUDFLARE_DOMAIN)`), so the disclosure path is not hypothetical — the demo
is designed to be reachable from the internet.

### Fix

`ASPNETCORE_ENVIRONMENT` is now overridable (`${ASPNETCORE_ENVIRONMENT:-Development}`),
and `scripts/tunnel-preflight.sh` refuses to publish a stack that runs in Development.
`make tunnel-up` calls it before starting the tunnel.

The script was verified in all three states:

```
running stack (Development)  -> exit 1, refusal message
throwaway container (Staging)-> exit 0, "safe to expose"
absent container             -> exit 2, "bring the stack up first"
```

### Verification after the fix (stack restarted in Staging)

```
login (POST)                               302
work-containers (staff cookie)             200
work-containers (anonymous)                401
login page                                 200
portal tickets (no session)                401

POST /api/v1/work-containers  ->  400
{"error":"VALIDATION_ERROR","message":"Invalid user ID (Parameter 'userId')",
 "correlationId":"7eebc31a-…","details":null}
leaks internals: no
```

Same failing request, no stack trace, no type or method names, and the status is the
more accurate 400 rather than 500.

The message still echoes the parameter name (`Parameter 'userId'`) from the framework
exception text. That is an internal detail, not a stack trace, and it is recorded rather
than hidden.

## 3. VULN-33 — the functional test suite could not have caught VULN-31

While adding the regression test, the pre-existing `WorkContainersApiFunctionalTests`
also failed — it authenticates as a **Customer**, and the fixed endpoint requires staff.
Changing the mocked role to `Employee` made it pass, but that exposed the underlying
problem: the suite replaces `IAuthenticationService` with a stub whose
`AuthenticateAsync` returns success for *every* scheme, which makes authorization inert
for the whole host.

Proof: `/Employee` carries `[Authorize(Roles = "Employee,Admin")]` and has for months.
Through this harness, a Customer principal gets **200**:

```
[InlineData("/Employee")]  ->  Expected: Forbidden  Actual: OK
```

So the functional suite could not have detected VULN-31, and cannot detect any future
authorization regression. That is a defect in the assurance story, not in the
application — recorded as VULN-33.

## 4. What this evidence does not show

* Only the demo dataset was exercised; no real citizen data was involved.
* The `PUT` and `DELETE` proofs ran against a record this review had just created, and
  that record was deleted afterwards. No pre-existing project was modified or removed.
* The stack-trace comparison covers one exception path
  (`ProjectWorkflowService.CreateProjectAsync`), not every error handler in the service.
* The tunnel itself was not started — no Cloudflare credentials on this host — so the
  preflight gate is verified by running the script, not by publishing anything.
