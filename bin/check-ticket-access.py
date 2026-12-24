#!/usr/bin/env python3
"""VULN-81: ticket actions must check a role or the ticket's owner, not just a login.

Structural and offline. For the five controllers that act on a ticket by id, every
public action, with or without attributes, must carry one of:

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
    # controller: (expected public actions, call that must be present when the
    # action is not staff-only or anonymous)
    "Controllers/Api/TicketsApiController.cs": (6, ("User.CanViewTicket(",)),
    "Controllers/TicketWorkflowController.cs": (4, ("User.CanViewTicket(",)),
    "Controllers/TicketCommentsController.cs": (3, ("User.CanViewTicket(",)),
    # These authorise inside the ticket module / attachment helper rather than inline.
    "Controllers/TicketController.cs": (7, (
        "_ticketModule.GetDetailPageAsync(",
        "_ticketModule.GetEditContextAsync(",
        "_ticketModule.UpdateAsync(",
        "_ticketModule.GenerateAiSummaryAsync(",
        "_ticketModule.GetCreateContextAsync(",
        "_ticketModule.SearchForUiAsync(",
        "CreateInternal(",
    )),
    "Controllers/TicketAttachmentsController.cs": (3, ("CanAccessTicket(", "CanAccessDocumentAsync(")),
}

# Every public action, whether or not it carries an attribute. The previous
# expression required one attribute before the signature, so an action with none
# (still class-level [Authorize]) was invisible to this check.
METHOD = re.compile(r"^    public (?:async )?Task<[^\n]*?> (\w+)\(", re.M)

def main() -> int:
    problems: list[str] = []
    seen = 0
    for name, (expected, safe_calls) in CONTROLLERS.items():
        text = re.sub(r"^\s*//.*\n", "", (WEB / name).read_text(), flags=re.M)
        lines = text.split("\n")
        methods = list(METHOD.finditer(text))
        seen += len(methods)
        if len(methods) < expected:
            problems.append(f"{name}: read {len(methods)} actions, expected at least {expected}")
        for match in methods:
            action = match.group(1)
            line = text.count("\n", 0, match.start())
            attrs: list[str] = []
            k = line - 1
            while k >= 0 and lines[k].strip():
                if lines[k].lstrip().startswith("["):
                    attrs.append(lines[k])
                    k -= 1
                else:
                    break
            attributes = "\n".join(attrs)
            if "[AllowAnonymous]" in attributes or "[Authorize(Roles" in attributes:
                continue
            body = text[match.end():].split("\n    }\n", 1)[0]
            if not any(call in body for call in safe_calls):
                problems.append(f"{name}: {action} acts on a ticket with only a login")
            if "User.CanViewTicket(" in safe_calls:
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
