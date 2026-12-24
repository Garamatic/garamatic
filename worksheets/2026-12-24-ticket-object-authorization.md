# Worksheet: ticket object authorization (VULN-81)

## Session
date: 2026-12-24
branch: main (meta-repo), security-hardening (ticket-masala)
services: ticket-masala, meta-repo review documents

## Done
- Reproduced over HTTP: any customer could read, resolve with an amount, review, reassign
  and comment on another customer's ticket (12 of 15 cases failed before the fix).
- Fixed in `TicketsApiController`, `TicketWorkflowController`, `TicketCommentsController`
  and `TicketDetailService`; shared rule in `Security/TicketAccess.cs`.
- Tests: `TicketObjectAuthorizationTests`. Gate: `bin/check-ticket-access.py`, in `just sec`.
- Recorded as VULN-81 / T-89 in the register, matrix, threat model and report.

- VULN-16 was recorded closed but was not: registration signed unconfirmed accounts in.
  Registration is now off by default, confirmation is enforced when it is on, and the
  scorecard row checks that. Tests: `SelfRegistrationTests`.
- Owner checks on `Notification/Read` and `TicketSearch/LoadFilter`; customers no longer see
  internal attachment names or staff workload; ticket-page forms point at real actions.

## Decisions
- The authenticated legacy API is staff-only, matching `/api/v1/work-items`.
- Commenting and requesting a review stay open to a ticket's own customer.
- `Registration:Enabled` defaults to false until an `IEmailSender` is registered.

## Next
- To reopen registration: register a real `IEmailSender`, then set `Registration__Enabled=true`.
- VULN-01: revoke the OpenAI key.
- Committed locally, not pushed or deployed; `report.pdf` was not rebuilt; the Docker-based
  integration suite and alert-rule check were not run.
