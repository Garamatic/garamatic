# Worksheet: record drift — three statuses that outlived their code

## Session
date: 2026-12-13
branch: main
services: none (meta-repo only: scorecard, threat model, risk matrix, report)

## Done

After closing T-37, T-30, T-40 and T-34, I swept the eight remaining *Partial*
and six *Open* threats for justifications that no longer matched the code. Three
did not.

- **T-42 → Fixed.** The row still read "the authenticated-user fallback is
  disabled in Development, and anonymous `SeedController` actions delete all
  users". Both halves were closed waves ago — the fallback policy is
  unconditional (VULN-31) and `SeedController` carries
  `[Authorize(Roles = "Admin")]` with the destructive actions removed
  (VULN-11) — but the status was never raised.
- **T-19 → Fixed.** The residual said "ticket-masala response headers (not
  measured live)". They were measured on 2026-12-13
  (`dast/results/response-headers-live.txt`): all six present, no product
  banner. `/docs` requires the key (DAST-06), `/metrics` requires the scrape
  token (VULN-29). The only thing left is port reachability, which needs a
  network policy and is now recorded as an accepted residual rather than an
  open control gap.
- **T-18 residual rewritten.** The roadmap half is fixed by VULN-46
  (`CanAccessProject`); what remains is the agent tool identity, not the
  endpoint.
- **T-13 residual rewritten.** The row claimed a "branch-tracking submodule".
  `.gitmodules` declares no `branch` for any of the seven; all pin a commit.
  The real remaining gap is digest pinning plus four base tags that float a
  patch or minor.

Two stale count blocks were also wrong in the report: §3 still said "50 threats"
and 9 fixed / 10 partial / 23 open from the first draft, and the Figure 4 caption
said 50. Both now read 67 and 52 / 8 / 6 / 1.

**Scorecard hardened first.** T-42's flip rests on VULN-11, whose row only
grepped for the absence of `DeleteAllUsers`/`ResetDatabase` — it would have
stayed CLOSED if the `[Authorize]` attribute were removed and `RunSeed` alone
were reachable. The row now requires both the removed actions and the class-level
Admin attribute, and I mutated it: deleting the attribute flips VULN-11 to OPEN.

Files changed: `security-review/proofs/scorecard.sh`,
`security-review/threat-model/README.md`, `security-review/report/report.md`,
`bin/risk-matrix.py`, `security-review/risk-matrix.md`,
`security-review/report/risk-matrix.{dot,png,svg}`, `report.pdf`.

## Decisions

- **Appendix B stays historical.** I first "fixed" T-42 in the claim-check
  verdict table, which is wrong in kind: that table records what the check found
  on 2026-12-12. Reverted, and the appendix now states that its verdicts are as
  of that date, with current status in §3.
- **No status is raised on a read.** Each flip cites a scorecard row or a live
  artefact; where the row could not have failed, I strengthened the row first.
- **T-19's residual is accepted, not ignored.** Token-gating `/metrics` closes
  the disclosure; the port stays open because closing it is a network policy.

## Next

- VULN-01 still needs the owner: revoke the OpenAI key, then the rehearsed
  rewrite (`proofs/vuln_01_rewrite_plan.sh`).
- AI-03 (agent tool identity) is the only Critical left and needs a delegation
  model; AI-04 falls out of it.
- The tunnel proxy address still has to be named in
  `ForwardedHeaders:KnownProxies` for per-citizen partitions.
