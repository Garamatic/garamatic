# Worksheet: a forged sender, and an inbox that never worked

## Session
date: 2026-12-14
branch: main
services: ticket-masala

## Done

**VULN-55 (T-05, High 7.0) closed** — the last Open threat that was under our
control. Three defects were stacked on the inbound-email path:

- **No sender authentication.** `EmailIngestionService` logged the `From:` and
  otherwise ignored it, so anyone who could deliver to the ticket address put text
  in the staff queue. New `Infrastructure/Email/SenderAuthentication.cs` evaluates
  the receiver's `Authentication-Results` (aligned `dmarc=pass`, or `spf=pass` +
  `dkim=pass`), enforces `EmailSettings:AllowedSenderDomains`, and fails closed on
  the forged case (no header at all). `RequireSenderAuthentication` defaults true.
- **Ingestion never worked.** Every ticket was created with the literal customer id
  `system-email`, which no account has, so `TicketLifecycle` answered
  `Customer not found` for every message — which then stayed unread and retried
  every five minutes. The processor now finds or creates the customer for the
  sender's address and files the ticket under that account.
- **An invented actor underneath.** `new TicketContext("system")` writes an audit
  row whose `UserId` is a foreign key, so the insert rolled back as a whole
  (`SQLITE_CONSTRAINT_FOREIGNKEY`). The audit actor is now the sender. The same
  shape in `DispatchController.AssignTicket` now uses the signed-in administrator.

Also fixed while there: `EmailIngestionHealthCheck` read `EmailIngestion:ImapServer`
(a key nothing writes) and was registered nowhere — it now reads `EmailSettings`
and is registered; ingestion is off unless `EmailSettings:Enabled` is true, which
removes ~862 error lines per 30 minutes from the placeholder-host connect loop.

**Files changed**
- `Infrastructure/Email/SenderAuthentication.cs` (new), `Configuration/EmailSettings.cs`,
  `Engine/Ingestion/EmailIngestionService.cs`, `Engine/Ingestion/EmailTicketProcessor.cs`,
  `Health/HealthChecks.cs`, `Extensions/WebApplicationBuilderExtensions.cs`,
  `Controllers/DispatchController.cs`, `appsettings.json`
- `TicketMasala.Tests/Security/EmailSenderAuthenticationTests.cs` (17, new),
  `TicketMasala.Tests/IntegrationTests/EmailIngestionAttributionTests.cs` (3, new),
  `TicketMasala.Tests/UnitTests/Ingestion/EmailTicketProcessorTests.cs` (rewritten)
- `security-review/proofs/email_ingestion_e2e.sh` (new), `scorecard.sh` (VULN-55),
  register, threat model, risk matrix, report §3/§4/§5/§6.15, RUNTIME §23, README,
  `justfile` (`sec-email-e2e`)

## Decisions

- **The control is the receiver's verdict, not our own opinion.** An IMAP consumer
  cannot run SPF/DKIM/DMARC; pretending otherwise would be a check that cannot
  fail. The evaluator reads `Authentication-Results`, and the setting that would
  accept unauthenticated mail is explicit and off by default.
- **Refused messages are marked seen.** Leaving them unread retries the same
  refused message forever and scrolls the explaining log line away.
- **A customer is created on first contact, without a usable password.** Mail alone
  must not be enough to sign in; the address still has to prove itself through the
  portal's single-use link (VULN-04) before it sees its ticket.
- **Ingestion is off by default.** There is no mailbox in this stack; the honest
  default is to poll nothing and say so once.

## Next

- **VULN-01** — owner: revoke the OpenAI key, then `just sec-rewrite-plan`.
- **T-22** (ticket text leaves for a third-party model) needs the controller's
  decision; it is a design choice, not a defect we can code away.
- **T-40 residual** — malware scanning needs a scanner deployed.
- **`ForwardedHeaders:KnownProxies`** — naming the tunnel proxy is an operator
  decision; until then the global budget partitions by proxy address.
