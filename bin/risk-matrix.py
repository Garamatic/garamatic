#!/usr/bin/env python3
"""Generate the likelihood x impact risk matrix for the security review.

Single source of truth: the THREATS table below. It writes

  security-review/risk-matrix.md          (full table, sorted by current score)
  security-review/report/risk-matrix.dot  (grid, rendered to risk-matrix.png)

and asserts that the register in security-review/threat-model/README.md has the
same set of IDs with the same status counts, so the two cannot drift silently.

Method (OWASP Risk Rating Methodology, simplified to four levels because the
assignment asks for four): risk = likelihood x impact, each 1-4.
Bands: 1-3 Low, 4-6 Medium, 8-9 High, 12-16 Critical.

Usage: python3 bin/risk-matrix.py [--check]
"""

from __future__ import annotations

import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
REGISTER = ROOT / "security-review/threat-model/README.md"
OUT_MD = ROOT / "security-review/risk-matrix.md"
OUT_DOT = ROOT / "security-review/report/risk-matrix.dot"
OUT_PNG = ROOT / "security-review/report/risk-matrix.png"

# id, STRIDE, short name, finding, status, (L,I) inherent, current, target
THREATS = [
    ("T-01", "S", "Citizen identity is any typed email", "VULN-04", "Fixed", (4, 3), (1, 3), (1, 3)),
    ("T-02", "S", "Static gatekeeper key in public nginx image", "VULN-05", "Fixed", (4, 3), (1, 3), (1, 3)),
    ("T-03", "S,E", "Confused deputy: one shared agent key, no user identity", "AI-03, VULN-50", "Fixed", (3, 4), (1, 4), (1, 4)),
    ("T-04", "S,E", "Default admin credentials on Grafana/RabbitMQ/Odoo", "VULN-07", "Fixed", (3, 4), (1, 4), (1, 4)),
    ("T-05", "S,R", "Forged email From: creates a ticket as someone else", "new, VULN-55", "Fixed", (3, 2), (1, 2), (1, 2)),
    ("T-06", "S", "Approver identity from client-supplied header", "DAST D-15, VULN-52", "Fixed", (2, 3), (1, 3), (1, 3)),
    ("T-07", "T", "Prompt injection into AI output rendered as HTML", "AI-01, AI-05", "Partial", (3, 3), (2, 3), (2, 2)),
    ("T-08", "T,E", "Agent approves its own payments; grants unbounded", "AI-02", "Fixed", (3, 4), (1, 4), (1, 4)),
    ("T-09", "T", "Client-chosen threads replayed into later prompts", "AI-04", "Fixed", (3, 3), (1, 3), (1, 3)),
    ("T-10", "T", "Keywords in ticket prose auto-raise priority and dispatch", "AI-08, VULN-43", "Fixed", (3, 2), (1, 1), (1, 1)),
    ("T-11", "S,T,E", "RabbitMQ guest:guest on a flat network: forged events", "VULN-07, VULN-14", "Fixed", (2, 4), (1, 4), (1, 4)),
    ("T-12", "T", "domainId concatenated into a file path", "VULN-12", "Fixed", (2, 4), (1, 4), (1, 4)),
    ("T-13", "T", "Floating base tags; no digest pinning", "VULN-17", "Fixed", (2, 4), (1, 4), (1, 4)),
    ("T-14", "R", "No structured record of successful agent tool calls", "AI-09, VULN-53", "Fixed", (2, 3), (1, 3), (1, 3)),
    ("T-15", "R,T", "X-Request-ID echoed into logs unvalidated", "DAST-05", "Fixed", (2, 2), (1, 2), (1, 2)),
    ("T-16", "I", "OpenAI key in git history", "VULN-01", "Open", (3, 3), (3, 3), (1, 3)),
    ("T-17", "I", "Portal secret compiled into the browser bundle", "VULN-03", "Fixed", (4, 3), (1, 3), (1, 3)),
    ("T-18", "I", "Cross-tenant read via agent tools and the AI roadmap", "AI-03, VULN-46, VULN-50", "Fixed", (3, 3), (1, 3), (1, 3)),
    ("T-19", "I", "Wildcard CORS; public /metrics and /docs; no headers", "VULN-08, VULN-15, VULN-29, DAST-01..06", "Fixed", (3, 2), (1, 2), (1, 2)),
    ("T-20", "I", "Raw exception text in streaming errors", "AI-09", "Fixed", (3, 1), (1, 1), (1, 1)),
    ("T-21", "I", "Committed .vs/ artifacts with session keys", "VULN-13", "Fixed", (3, 2), (1, 2), (1, 2)),
    ("T-22", "I", "Ticket data sent to a third-party LLM provider", "new, VULN-56", "Partial", (2, 3), (1, 2), (1, 2)),
    ("T-23", "D", "Unbounded LLM use: no limit, caller-chosen model", "AI-07, VULN-44", "Fixed", (3, 2), (1, 2), (1, 2)),
    ("T-24", "D", "HtmlSanitizer 9.0.892 CSS-removal DoS", "VULN-10", "Fixed", (3, 2), (1, 2), (1, 2)),
    ("T-25", "D,E", "Anonymous SeedController deletes users / resets DB", "VULN-11", "Fixed", (3, 4), (1, 4), (1, 4)),
    ("T-26", "E", "/agent/* unauthenticated; empty key disabled auth", "VULN-02, VULN-06", "Fixed", (4, 4), (1, 4), (1, 4)),
    ("T-27", "E", "MCP server: default key, fail-open, all write tools", "AI-06", "Fixed", (3, 4), (1, 4), (1, 4)),
    ("T-28", "E", "One flat network: any container reaches every store", "VULN-14", "Fixed", (3, 4), (2, 4), (1, 4)),
    ("T-29", "S", "Email confirmation not required for accounts", "VULN-16", "Fixed", (3, 2), (1, 2), (1, 2)),
    ("T-30", "S", "Brute force: lockout configured but switched off at login", "claim check T1, VULN-47", "Fixed", (3, 4), (1, 4), (1, 4)),
    ("T-31", "S", "Session cookie: SameSite=Lax, 8 h sliding lifetime", "claim check T2", "Partial", (2, 4), (1, 4), (1, 4)),
    ("T-32", "S", "Password-reset abuse", "claim check T3", "Fixed", (2, 4), (1, 4), (1, 4)),
    ("T-33", "T", "SQL injection through search and filters", "claim check T4", "Fixed", (2, 4), (1, 4), (1, 4)),
    ("T-34", "T", "CSRF: no global anti-forgery filter", "claim check T5, VULN-49", "Fixed", (2, 3), (1, 3), (1, 3)),
    ("T-35", "T", "Over-posting through bound models", "claim check T6", "Fixed", (3, 3), (1, 3), (1, 3)),
    ("T-36", "R", "User disputes a ticket change", "claim check T7", "Fixed", (2, 2), (1, 2), (1, 2)),
    ("T-37", "I", "IDOR: attachment download and AI roadmap without access checks", "claim check T8, VULN-46", "Fixed", (4, 3), (1, 3), (1, 3)),
    ("T-38", "I,T", "Stored XSS: CSP allowed unsafe-inline and unsafe-eval", "AI-01, VULN-57", "Fixed", (3, 3), (1, 3), (1, 3)),
    ("T-39", "I", "Stack traces in error responses", "claim check T10", "Fixed", (3, 2), (1, 2), (1, 2)),
    ("T-40", "T,I", "Unvalidated uploads, anonymous portal upload into wwwroot", "claim check T11, VULN-48, VULN-59", "Partial", (3, 4), (1, 4), (1, 4)),
    ("T-41", "D", "Flooding of ticket, upload and AI routes", "claim check T12, VULN-44, VULN-54", "Fixed", (2, 2), (1, 2), (1, 2)),
    ("T-42", "E", "Missing role checks; anonymous SeedController", "claim check T13, VULN-11, VULN-31", "Fixed", (3, 4), (1, 4), (1, 4)),
    ("T-43", "E", "Over-privileged database account", "claim check T14", "N/A", (0, 0), (0, 0), (0, 0)),
    ("T-54", "S,E", "Anonymous full CRUD on /api/v1/work-containers", "VULN-31", "Fixed", (4, 4), (1, 4), (1, 4)),
    ("T-55", "I", "Stack traces returned to unauthenticated callers", "VULN-32", "Fixed", (3, 2), (1, 2), (1, 2)),
    ("T-56", "R", "Functional test harness makes authorization inert", "VULN-33", "Fixed", (2, 2), (1, 2), (1, 2)),
    ("T-44", "D,E", "Generated demo credentials fail the app's own password policy", "VULN-21", "Fixed", (3, 2), (1, 2), (1, 2)),
    ("T-45", "S", "Culture cookie issued without HttpOnly/SameSite", "VULN-22", "Fixed", (2, 2), (1, 2), (1, 2)),
    ("T-46", "I", "Static assets served without nosniff or CSP", "VULN-23", "Fixed", (3, 2), (1, 2), (1, 2)),
    ("T-47", "T,E", "CDN scripts loaded without Subresource Integrity", "VULN-24", "Fixed", (3, 3), (1, 3), (1, 3)),
    ("T-48", "T,E", "Container base images ship fixable advisories", "VULN-25", "Fixed", (3, 3), (1, 3), (1, 3)),
    ("T-49", "T,E", "Python lockfile carried 97 advisories, never audited", "VULN-26", "Fixed", (3, 3), (1, 3), (1, 3)),
    ("T-50", "E", "Dockerfiles ran as root / floated on :latest", "VULN-27", "Fixed", (2, 2), (1, 2), (1, 2)),
    ("T-51", "S,I", "Odoo master password at image default: unauthenticated dump", "VULN-28", "Fixed", (4, 4), (1, 4), (1, 4)),
    ("T-52", "I", "/metrics unauthenticated on all five back-end services", "VULN-29", "Fixed", (3, 1), (1, 1), (1, 1)),
    ("T-53", "D", "Documented setup path could not generate credentials", "VULN-30", "Fixed", (3, 2), (1, 2), (1, 2)),
    ("T-57", "D", "Agentic sidecars crash-loop on a root-owned approval store", "VULN-34", "Fixed", (3, 2), (1, 2), (1, 2)),
    ("T-58", "D,E", "Broker consumers left authenticating as the deleted guest account", "VULN-35", "Fixed", (3, 2), (1, 2), (1, 2)),
    ("T-59", "D", "Seeder creates a directory it does not own and fails the run", "VULN-36", "Fixed", (2, 1), (1, 1), (1, 1)),
    ("T-60", "D", "Authorization challenge shadows the metrics token guard", "VULN-37", "Fixed", (3, 2), (1, 2), (1, 2)),
    ("T-61", "I", "A make target prints a credential value", "VULN-38", "Fixed", (2, 1), (1, 1), (1, 1)),
    ("T-62", "T", "Portal submission discards the service type the citizen chose", "VULN-39", "Fixed", (3, 2), (1, 2), (1, 2)),
    ("T-63", "I", "Login copy promises single-use links that are reusable", "VULN-40", "Fixed", (2, 1), (1, 1), (1, 1)),
    ("T-64", "D", "Staff agent chat broke when the agent key was required", "VULN-41", "Fixed", (3, 2), (1, 2), (1, 2)),
    ("T-65", "D", "Agent rejects the model the chat page always sends", "VULN-42", "Fixed", (3, 2), (1, 2), (1, 2)),
    ("T-66", "T", "A citizen submission carries its own priority", "VULN-43", "Fixed", (3, 2), (1, 1), (1, 1)),
    ("T-67", "D", "Rate limiting registered before routing, so no policy applied", "VULN-44", "Fixed", (3, 2), (1, 2), (1, 1)),
    ("T-68", "D", "Sign-in page reloads spent the login-attempt budget", "VULN-51", "Fixed", (3, 2), (1, 2), (1, 2)),
    ("T-69", "D", "Health probe read a refused list as an outage", "VULN-50", "Fixed", (2, 2), (1, 2), (1, 2)),
    ("T-70", "D", "No alert rules: Prometheus loaded none, so nobody was told", "VULN-58", "Fixed", (3, 2), (1, 2), (1, 2)),
    ("T-71", "S,E", "Empty forwarded-header trust list trusted every peer", "VULN-62", "Fixed", (3, 3), (1, 3), (1, 3)),
    ("T-72", "S,E", "Unauthenticated /send relayed mail; one shared broker credential", "VULN-63, VULN-72", "Fixed", (4, 4), (1, 4), (1, 4)),
    ("T-73", "T,I", "Email HTML interpolated broker event data unescaped", "VULN-64", "Fixed", (3, 3), (1, 3), (1, 3)),
    ("T-74", "T,I", "Concurrent redelivery produced duplicate posted invoices", "VULN-65", "Fixed", (4, 4), (1, 4), (1, 4)),
    ("T-75", "D,R", "Invoice test suite had not compiled since June", "VULN-66", "Fixed", (3, 3), (1, 3), (1, 3)),
    ("T-76", "T,I", "Invoice boundary posted unvalidated monetary values", "VULN-67", "Fixed", (4, 3), (1, 3), (1, 3)),
    ("T-77", "R,D", "Retryability decided by matching words in the message", "VULN-68", "Fixed", (3, 2), (1, 2), (1, 2)),
    ("T-78", "T,I", "masala-web assets served with no security header (add_header inheritance)", "VULN-69", "Fixed", (3, 2), (1, 2), (1, 2)),
    ("T-79", "T", "Unpinned in-browser Tailwind compiler and four SRI-less CDN resources on a published page", "VULN-70", "Fixed", (3, 3), (1, 3), (1, 3)),
    ("T-80", "T,I", "garamatic-web served no security headers and published its version", "VULN-71", "Fixed", (2, 2), (1, 2), (1, 2)),
    ("T-81", "S,E", "The portal proxied the ingestion route and injected the machine key", "VULN-73", "Fixed", (4, 2), (1, 2), (1, 2)),
    ("T-82", "T,S", "The ingestion endpoint republished any event type it was handed", "VULN-74", "Fixed", (3, 2), (1, 2), (1, 2)),
    ("T-83", "D,R", "The integration harness could not start (wget healthcheck, no broker credentials)", "VULN-75", "Fixed", (3, 3), (1, 3), (1, 3)),
    ("T-84", "T", "Integration suite spoke a retired auth model and tested cached images", "VULN-76", "Fixed", (3, 2), (1, 2), (1, 2)),
    ("T-85", "D", "odoo-bridge grant omitted the dead-letter exchange, so cold starts failed", "VULN-72", "Fixed", (3, 3), (1, 3), (1, 3)),
    ("T-86", "E", "Agent REST routes forwarded no caller identity: dead for every staff user", "VULN-77", "Fixed", (2, 3), (1, 3), (1, 3)),
    ("T-87", "R", "A refused state transition reported as 500 and logged at Error", "VULN-78", "Fixed", (2, 3), (1, 2), (1, 2)),
    ("T-88", "R", "Gateway mapper: one of two branches discarded the upstream status", "VULN-79", "Fixed", (2, 2), (1, 2), (1, 2)),
    ("T-89", "I,E", "Any customer could read, bill, review and reassign another customer's ticket", "VULN-81", "Fixed", (4, 4), (1, 4), (1, 4)),
    ("T-90", "T,I", "Customer requests set ticket fields the page hides; formulas in staff exports", "VULN-82", "Fixed", (3, 3), (1, 3), (1, 3)),
    ("T-91", "T,E", "Model-chosen tool arguments sidestep the human-approval gate", "VULN-83", "Fixed", (3, 4), (1, 4), (1, 4)),
    ("T-92", "E,T", "Ingestion default accepted ticket.resolved, which posts an invoice", "VULN-84", "Fixed", (3, 4), (1, 4), (1, 4)),
]


BANDS = [(12, "Critical", "#d94a3d"), (8, "High", "#e8823a"), (4, "Medium", "#e5cf6a"), (0, "Low", "#6fbf73")]


def band(score: int) -> tuple[str, str]:
    for floor, name, colour in BANDS:
        if score >= floor:
            return name, colour
    raise AssertionError(score)


def register_ids() -> dict[str, str]:
    """ID -> status as written in the threat register."""
    rows = {}
    for line in REGISTER.read_text().splitlines():
        if not re.match(r"^\| T-\d\d \|", line):
            continue
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        status = re.match(r"([A-Za-z/]+)", cells[-1].replace("*", "")).group(1)
        rows[cells[0]] = status
    return rows


def check() -> list[str]:
    problems = []
    reg = register_ids()
    mine = {t[0]: t[4] for t in THREATS}
    if not reg:
        problems.append("could not parse any threat from threat-model/README.md")
    for tid in sorted(set(reg) | set(mine)):
        if tid not in reg:
            problems.append(f"{tid}: in risk matrix, missing from register")
        elif tid not in mine:
            problems.append(f"{tid}: in register, missing from risk matrix")
        elif reg[tid] != mine[tid]:
            problems.append(f"{tid}: status {reg[tid]!r} in register, {mine[tid]!r} in matrix")
    # Cross-check totals against `threat-model/README.md`. The per-ID comparison
    # above already catches a status change; these totals catch a row that was
    # added to one file and forgotten in the other. They are *read* from the
    # register rather than written here: a hardcoded copy drifted twice (it said
    # 74 fixed while the register said 76) and demanded an edit per wave, which
    # is how a check quietly becomes a formality. bin/check-threat-model.py is
    # what holds the register's prose to its own table, so reading the prose here
    # is not circular.
    totals = dict(
        (word, int(n))
        for n, word in re.findall(r"\*\*(\d+) (fixed|partial|open|not applicable)\*\*", REGISTER.read_text())
    )
    for status in ("Fixed", "Partial", "Open"):
        n = sum(1 for s in mine.values() if s == status)
        expected = totals.get(status.lower())
        if expected is None:
            problems.append(f"the register's totals line has no '{status.lower()}' count")
        elif n != expected:
            problems.append(f"register says {expected} {status.lower()}, matrix has {n}")
    return problems


def render_md() -> str:
    rows = sorted(THREATS, key=lambda t: (-t[6][0] * t[6][1], t[0]))
    counts: dict[str, int] = {}
    for t in THREATS:
        if t[6] == (0, 0):
            continue
        name, _ = band(t[6][0] * t[6][1])
        counts[name] = counts.get(name, 0) + 1
    out = [
        "# Risk matrix — likelihood x impact",
        "",
        "Generated by `bin/risk-matrix.py` from one data table; the grid image",
        "(`report/risk-matrix.png`) and this table come from the same source, and the",
        "script fails if the IDs or statuses in `threat-model/README.md` disagree.",
        "",
        "Method: OWASP Risk Rating Methodology (risk = likelihood x impact), each",
        "factor simplified to four levels because the assignment asks for Low /",
        "Medium / High / Critical. Bands: **1-3 Low**, **4-6 Medium**, **8-9 High**,",
        "**12-16 Critical**.",
        "",
        "| Score | Likelihood | Impact |",
        "|---|---|---|",
        "| 1 | Rare: insider access or a very unusual flaw | Minor: no data exposed, quick recovery |",
        "| 2 | Possible: needs skill and a specific weakness | Moderate: one user's data, or a short outage |",
        "| 3 | Likely: a well-known technique against a common weakness | Major: many users' data exposed or changed |",
        "| 4 | Almost certain: automated tools or a trivial attack | Severe: full compromise, admin takeover, GDPR breach |",
        "",
        "Three ratings per threat: **inherent** (no controls), **current** (the",
        "controls verified in the code today), **target** (after the recommendations).",
        "",
        f"Current distribution: {', '.join(f'{k} {v}' for k, v in sorted(counts.items(), key=lambda kv: -kv[1]))}.",
        "",
        "| ID | STRIDE | Threat | Finding | Status | Inherent | Current | Target |",
        "|---|---|---|---|---|---|---|---|",
    ]
    for tid, stride, name, finding, status, inh, cur, tgt in rows:
        if cur == (0, 0):
            out.append(f"| {tid} | {stride} | {name} | {finding} | {status} | N/A | N/A | N/A |")
            continue
        cur_band, _ = band(cur[0] * cur[1])
        out.append(
            f"| {tid} | {stride} | {name} | {finding} | {status} "
            f"| {inh[0]}x{inh[1]}={inh[0] * inh[1]} | {cur[0]}x{cur[1]}={cur[0] * cur[1]} {cur_band} "
            f"| {tgt[0]}x{tgt[1]}={tgt[0] * tgt[1]} |"
        )
    out += ["", "## Grid (current ratings)", "", "![Risk matrix](report/risk-matrix.png)", ""]
    return "\n".join(out)


def render_dot() -> str:
    cells: dict[tuple[int, int], list[str]] = {}
    for tid, *_rest in THREATS:
        cur = _rest[-2]
        cells.setdefault((cur[0], cur[1]), []).append(tid)
    head = "".join(
        f'<TD BGCOLOR="#f2f2f2"><B>Impact {i}</B></TD>' for i in range(1, 5)
    )
    body = []
    for likelihood in (4, 3, 2, 1):
        row = [f'<TD BGCOLOR="#f2f2f2"><B>Likelihood {likelihood}</B></TD>']
        for impact in (1, 2, 3, 4):
            score = likelihood * impact
            name, colour = band(score)
            ids = sorted(cells.get((likelihood, impact), []))
            label = "<BR/>".join(ids) if ids else "&#8212;"
            row.append(
                f'<TD BGCOLOR="{colour}" WIDTH="112" HEIGHT="58">{label}'
                f'<BR/><FONT POINT-SIZE="8">{score} {name}</FONT></TD>'
            )
        body.append("<TR>" + "".join(row) + "</TR>")
    ranges = {"Low": "1-3", "Medium": "4-6", "High": "8-9", "Critical": "12-16"}
    legend = "".join(
        f'<TD BGCOLOR="{colour}">{name} {ranges[name]}</TD>'
        for _, name, colour in reversed(BANDS)
    )
    return f"""digraph risk {{
  graph [bgcolor="white", pad=0.3, fontname="Helvetica"];
  node [shape=plaintext, fontname="Helvetica", fontsize=10];
  matrix [label=<
    <TABLE BORDER="0" CELLBORDER="0" CELLSPACING="0" CELLPADDING="0">
      <TR><TD BORDER="0">
        <TABLE BORDER="0" CELLBORDER="1" CELLSPACING="0" CELLPADDING="8">
          <TR><TD BORDER="0"></TD>{head}</TR>
          {''.join(body)}
        </TABLE>
      </TD></TR>
      <TR><TD BORDER="0"><BR/></TD></TR>
      <TR><TD BORDER="0">
        <TABLE BORDER="0" CELLBORDER="1" CELLSPACING="0" CELLPADDING="6"><TR>{legend}</TR></TABLE>
      </TD></TR>
    </TABLE>
  >];
}}
"""


def main() -> int:
    problems = check()
    if problems:
        print("\n".join(f"FAIL {p}" for p in problems))
        return 1
    OUT_MD.write_text(render_md())
    OUT_DOT.write_text(render_dot())
    subprocess.run(["dot", "-Tpng", "-Gdpi=170", str(OUT_DOT), "-o", str(OUT_PNG)], check=True)
    subprocess.run(["dot", "-Tsvg", str(OUT_DOT), "-o", str(OUT_PNG.with_suffix(".svg"))], check=True)
    print(f"ok: {OUT_MD.relative_to(ROOT)}, {OUT_PNG.relative_to(ROOT)} ({len(THREATS)} threats)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
