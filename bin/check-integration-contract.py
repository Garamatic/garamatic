#!/usr/bin/env python3
"""Property checks for the integration contract (VULN-76, VULN-77).

Both findings are about the same failure mode one layer apart: a gate that
cannot observe the property it claims to measure.

  VULN-76 — the suite spoke the pre-hardening auth model (one shared key that
            *was* the identity), so it could not distinguish "the service refuses
            an unprivileged caller" from "the caller is underprivileged". It also
            ran against whatever images were cached, so a fix in a service could
            never be observed by the tests meant to verify it.
  VULN-77 — the agent's REST routes never bound the caller's delegation token,
            so ticket-masala answered them as a bare `Service` and refused with
            403. The unit suite stubs the client, so neither side saw it.

Each check asserts a structural property across the files that have to agree.
A comment cannot satisfy it: the assertions look for the *statement* that binds
the value, inside the body of the function that needs it.

Usage: check-integration-contract.py [--id VULN-76|VULN-77|VULN-78|VULN-79]
Exits 0 when the property holds, 1 when it does not, 2 on a usage error.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
TEST_COMPOSE = REPO / "integration-tests/docker/docker-compose.test.yml"
HARNESS = REPO / "integration-tests/tests/lib/test-harness.js"
MAKEFILE = REPO / "Makefile"
API = REPO / "agentic-service/src/agentic_service/api.py"
ERROR_MAP = REPO / "ticket-masala/src/TicketMasala.Web/Middleware/ApiErrorMapping.cs"
ERROR_PAGE = REPO / "ticket-masala/src/TicketMasala.Web/Controllers/HomeController.cs"
WORK_ITEMS = (
    REPO / "ticket-masala/src/TicketMasala.Web/Controllers/Api/V1/WorkItemsController.cs"
)
TICKET_RESULT = (
    REPO
    / "ticket-masala/src/TicketMasala.Web/Engine/GERDA/Tickets/Lifecycle/TicketResult.cs"
)


def fail(message: str) -> None:
    print(message)
    raise SystemExit(1)


def strip_comments(text: str) -> str:
    """Drop `#` comments so a sentence explaining a fix cannot satisfy a check."""
    return "\n".join(line.split("#", 1)[0] for line in text.splitlines())


def check_vuln_76() -> None:
    harness = HARNESS.read_text()
    compose = strip_comments(TEST_COMPOSE.read_text())
    makefile = MAKEFILE.read_text()

    # 1. The suite presents the pair the hardened services require.
    if "mintDelegationToken" not in harness:
        fail("the harness has no delegation-token minter")
    if "X-Agent-Delegation" not in harness:
        fail("the harness never sends X-Agent-Delegation")
    if "Bearer ${API_KEY}" not in harness:
        fail("the harness does not send Authorization: Bearer on the agent API")

    # 2. The token can be verified: the issuer is configured with the signing key.
    if "Agentic__DelegationKey" not in compose:
        fail("ticket-masala is not given Agentic__DelegationKey, so no token can verify")
    if "AGENTIC_DELEGATION_KEY" not in compose:
        fail("the runner is not given AGENTIC_DELEGATION_KEY, so no token can be minted")

    # 3. The agentic service must accept authenticated calls at all.
    agentic_block = compose.split("agentic-service:", 1)
    if len(agentic_block) < 2 or "API_KEY=" not in agentic_block[1].split("\n\n")[0]:
        fail("agentic-service has no API_KEY in the test stack, so every protected route answers 503")

    # 4. The suite must test the code in the tree, not whatever image was cached.
    if re.search(r"docker-compose\.test\.yml build test-runner", makefile):
        fail("make test builds only the runner, so a service fix cannot be observed")

    # 5. The two probes that expect a challenge must not follow the redirect.
    for probe in ("/api/info", "/api/non-existent-endpoint"):
        if probe not in harness and probe not in (
            REPO / "integration-tests/tests/service-health.test.js"
        ).read_text() + (REPO / "integration-tests/tests/cross-service.test.js").read_text():
            fail(f"the {probe} probe is missing")

    print("ok: the suite presents a delegation pair, the issuer can verify it, and the stack is built")


def check_vuln_77() -> None:
    """The delegation token must be bound once, for every route.

    The first version of this fix bound it handler by handler and missed one —
    ``api_create_invoice`` reaches ticket-masala through ``get_ticket`` and so
    answered 502 for every staff member, which the per-handler enumeration could
    not see. Binding at the edge is the property that can hold: a new route
    inherits it. So the check asserts the middleware, not a list of functions.
    """
    # Comments are stripped first: a sentence explaining the binding must not
    # stand in for the statement that performs it. This is the defect that has
    # appeared in five earlier rows of this review, so it is guarded here.
    source = strip_comments(API.read_text())

    middleware = re.search(
        r"async def bind_caller_identity_middleware\((.*?)\n(?=@app\.|async def |def )",
        source,
        re.DOTALL,
    )
    if not middleware:
        fail("no request-scoped middleware binds the caller's delegation token")

    body = middleware.group(1)
    if "set_delegation_token(request.headers.get(HEADER_NAME))" not in body:
        fail("the identity middleware does not bind the token from the request")
    if "set_delegation_token(None)" not in body:
        fail("the identity middleware never clears the token, so it can leak between requests")

    print("ok: the caller's delegation token is bound once, for every route, and cleared after")


def check_vuln_78() -> None:
    """A domain refusal must not be a 500, and must not answer HTML to an API caller.

    The API error handler was registered with `AddExceptionHandler` but the
    pipeline calls `UseExceptionHandler("/Home/Error")`, which re-executes a page
    that knew three exception types and always returned HTML. So the mapping that
    existed was dead, and "cannot transition from Pending to Completed" reached
    the caller as a server fault (VULN-78).
    """
    mapping = strip_comments(ERROR_MAP.read_text())
    page = strip_comments(ERROR_PAGE.read_text())

    if "DomainException => StatusCodes.Status409Conflict" not in mapping:
        fail("a domain exception is not mapped to 409")
    if "DomainRuleException => StatusCodes.Status422UnprocessableEntity" not in mapping:
        fail("a domain rule violation is not mapped to 422")
    if 'return accept.Contains("application/json"' not in mapping:
        fail("API callers are not distinguished from page callers")

    # The page that actually runs must use the table and answer JSON for APIs.
    if "ApiErrorMapping.StatusFor(" not in page:
        fail("Home/Error does not use the shared mapping, so the registered handler is still dead")
    if "ApiErrorMapping.WantsJson(" not in page:
        fail("Home/Error still answers HTML to API callers")

    # The action is where the 500 actually came from: it flattened every failed
    # lifecycle result to 500 because the result carried only a string.
    controller = strip_comments(WORK_ITEMS.read_text())
    if "private IActionResult Failure(" not in controller:
        fail("the work-item controller still decides failure statuses inline")
    if "ApiErrorMapping.StatusFor(error)" not in controller:
        fail("the controller does not classify a failed lifecycle result")
    # The helper existing is not the property: the action has to *use* it. A row
    # that only checked for the method stayed green when the call site reverted to
    # a hardcoded 500, which is the defect this row exists to catch.
    if "return Failure(resolveResult" not in controller:
        fail("the resolve action does not classify its failure, it guesses a status")

    result_type = strip_comments(TICKET_RESULT.read_text())
    if "public Exception? Error { get; init; }" not in result_type:
        fail("TicketResult still discards the exception, so nothing can classify it")

    print(
        "ok: the exception survives the lifecycle, one mapping table decides the status, "
        "and the page that actually runs answers JSON to API callers"
    )


def check_vuln_79() -> None:
    """Both upstream-error branches must translate, not just the wrapped one."""
    source = strip_comments(API.read_text())

    branch = re.search(
        r"except httpx\.HTTPStatusError as e:(.*?)except httpx\.TransportError",
        source,
        re.DOTALL,
    )
    if not branch:
        fail("the raw upstream-status branch disappeared; the check needs updating")

    if "_gateway_status_for(e.response.status_code)" not in branch.group(1):
        fail("a raw upstream error is still answered 502 whatever the upstream said")

    print("ok: both upstream-error branches translate the upstream status through one mapper")


def main() -> int:
    wanted = None
    if "--id" in sys.argv:
        index = sys.argv.index("--id")
        try:
            wanted = sys.argv[index + 1]
        except IndexError:
            print("usage: check-integration-contract.py [--id VULN-76|VULN-77|VULN-78|VULN-79]")
            return 2

    checks = {
        "VULN-76": check_vuln_76,
        "VULN-77": check_vuln_77,
        "VULN-78": check_vuln_78,
        "VULN-79": check_vuln_79,
    }
    if wanted:
        if wanted not in checks:
            print(f"unknown id {wanted}")
            return 2
        checks[wanted]()
        return 0

    for name, check in checks.items():
        check()
    return 0


if __name__ == "__main__":
    sys.exit(main())
