#!/usr/bin/env python3
"""VULN-81: ticket actions must check a role or the ticket's owner, not just a login.

Structural and offline. For the three controllers that act on a ticket by id, every
public action must carry one of:

  * [AllowAnonymous]            (public intake, declared on purpose)
  * [Authorize(Roles = ...)]    (staff only)
  * a call to User.CanViewTicket in its own body, before the lifecycle runs

so a new action with a bare [Authorize] fails here. Behaviour is proven by
TicketObjectAuthorizationTests, which this also requires to exist.

Usage: python3 bin/check-ticket-access.py
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

WEB = Path(__file__).resolve().parent.parent / "ticket-masala/src/TicketMasala.Web"
TESTS = WEB.parent / "TicketMasala.Tests/Security/TicketObjectAuthorizationTests.cs"
CONTROLLERS = {
    "Controllers/Api/TicketsApiController.cs": 6,
    "Controllers/TicketWorkflowController.cs": 4,
    "Controllers/TicketCommentsController.cs": 3,
}
ACTION = re.compile(
    r"((?:^    \[.*\]\n)+)^    public async Task<[^\n]*?> (\w+)\(", re.M
)


def main() -> int:
    problems: list[str] = []
    seen = 0
    for name, expected in CONTROLLERS.items():
        text = re.sub(r"^\s*//.*\n", "", (WEB / name).read_text(), flags=re.M)
        actions = list(ACTION.finditer(text))
        seen += len(actions)
        if len(actions) < expected:
            problems.append(f"{name}: read {len(actions)} actions, expected at least {expected}")
        for match in actions:
            attributes, action = match.groups()
            if "[AllowAnonymous]" in attributes or "[Authorize(Roles" in attributes:
                continue
            body = text[match.end():].split("\n    }\n", 1)[0]
            guard = body.find("User.CanViewTicket(")
            call = body.find("_ticketLifecycle.ExecuteAsync(")
            if guard < 0 or (0 <= call < guard):
                problems.append(f"{name}: {action} acts on a ticket with only a login")
        if "new AddCommentCommand(" in text and "isInternal && User.IsStaff()" not in text:
            problems.append(f"{name}: a customer can write an internal note")

    detail = (WEB / "Engine/GERDA/Tickets/TicketDetailService.cs").read_text()
    if "Comments.Where(c => !c.IsInternal)" not in detail:
        problems.append("TicketDetailService: customers are sent internal notes")
    # Forms must name the guarded controllers: "Ticket" has no such actions.
    for view in ("Ticket/Detail.cshtml", "Shared/_QualityReviewPartial.cshtml"):
        markup = (WEB / "Views" / view).read_text()
        if re.search(r'Url\.Action\("(AddComment|RequestReview|SubmitReview)", "Ticket"\)', markup):
            problems.append(f"{view}: a form posts to an action that does not exist")
    if not TESTS.is_file():
        problems.append("TicketObjectAuthorizationTests is gone")

    if problems:
        print("\n".join(f"FAIL {p}" for p in problems))
        return 1
    print(f"ok: {seen} ticket actions check a role or the ticket's owner")
    return 0


if __name__ == "__main__":
    sys.exit(main())
