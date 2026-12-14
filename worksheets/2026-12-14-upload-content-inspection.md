# Worksheet: upload content inspection, and a test that was a coin flip

## Session
date: 2026-12-14
branch: main
services: ticket-masala (upload validation, one controller, tests)

## Done

The only threat left that was code rather than a decision was **T-40**, whose
residual read "nothing is scanned". Closing VULN-48 had checked the extension and
nothing else, so this wave read the bytes.

- **VULN-59 (High, closed)** — uploads were validated by **name** and stored with
  the multipart `Content-Type` the caller chose. That stored value is what
  `Preview` consults when deciding inline rendering, so the field deciding how a
  file is served was attacker-controlled, and a text payload named `photo.png`
  was accepted.
  - `Utilities/FileContentInspector.cs` compares the header against the
    extension (PNG/JPEG/GIF/WebP/PDF/OOXML/text), refuses executable containers
    (`MZ`, `ELF`, Mach-O 32/64/fat) outright, and refuses binary content under
    `.txt`/`.csv`.
  - `DetectContentType` derives the stored MIME type from the bytes;
    `TicketAttachmentsController` stores that instead of `file.ContentType`.
- **A flaky test fixed** — `Middleware_emits_a_per_response_nonce` still asserted
  the standard-base64 alphabet after VULN-57 moved the nonce to base64url, so it
  passed only when the random nonce contained neither `-` nor `_` (~half the
  time). It surfaced because an unrelated run drew the bad coin.
- Scorecard row `VULN-59` (five conditions, all mutation-tested), register table
  row + detail, threat model T-40, risk matrix, report §3/§4, README counts.

Files changed: `Utilities/FileContentInspector.cs` (new),
`Utilities/SecurityValidationAttributes.cs`, `Controllers/TicketAttachmentsController.cs`,
`Tests/Security/UploadAndCsrfSecurityTests.cs`, `Tests/Security/ContentSecurityPolicyTests.cs`,
`security-review/**`, `bin/risk-matrix.py`.

## Decisions

- **A separate finding, not an extension of VULN-48.** The scorecard's rule is one
  row per finding; folding new conditions into VULN-48's row would have kept its
  description describing less than it checked. VULN-59 has its own five.
- **Text is a first-class case.** HTML is text, so an extension allowlist that
  accepts `.txt` must decide what "text" means and what it is served as. `.txt`
  and `.csv` accept text and are served `text/plain` with a download name; every
  binary extension rejects it. A `.txt` containing NUL is refused.
- **No antivirus integration.** A signature scanner is a deployed service, not
  code in this repo, and a stub would be decorative. T-40 stays Partial and says
  so.

## Addendum — the serving path, and a stale record

Storing a sniffed type only helps new rows. Rows written before the change carry
whatever the uploader claimed, and `Preview` decided inline rendering from that
column — so the fix had left its own weakest link in place. `Preview` and
`Download` now re-derive the type from the stored file, and an extension this
application does not accept is always a download.

Two behaviour notes: HTML stored under a `.png` is now served as `text/plain`
(visible text, not markup), and a `.html` attachment is a download even when its
content is text.

**T-31's record was stale** and is corrected: `SecurePolicy` is `Always` in
Production and `SameAsRequest` otherwise, not "only in Production". The honest
residual is that behind the tunnel the app sees HTTP until the proxy is named in
`ForwardedHeaders:KnownProxies`, so `SameAsRequest` emits no `Secure`.

**Two more of my own checks were wrong first**: one scorecard condition grepped
for the identifier `extensionAccepted`, which `= true` also satisfies, and my
first Download test used a stored type that already matched the content, so it
could not have detected Download trusting the column. Both pinned, both now
mutation-proven.

## Next

- **VULN-01** — revoke the OpenAI key, then `just sec-rewrite-plan`. Owner-gated.
- **T-22** — a DPA is the data controller's signature; the code half is done.
- **T-31** — `SameSite=Strict` would break the mailed magic link's first
  navigation. A UX trade-off, not a patch.
- **T-07** — prompt injection cannot be shown impossible.
- **T-40 residual** — deploy a scanner (ClamAV or a API) and the last upload gap
  closes.
- **`ForwardedHeaders:KnownProxies`** — until the tunnel proxy is named, the
  global budget partitions by proxy address.
