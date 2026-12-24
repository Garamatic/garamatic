#!/usr/bin/env python3
"""Check the event-ingestion boundary holds, structurally.

Two properties, both of which were false and both of which are easy to
re-break in a way that reads as fine:

  VULN-73  The portal is a public web server, so it must not hold a credential
           that can publish events, and must not proxy the machine ingestion
           route. The old `location /api/` proxied to the gatekeeper *and*
           injected X-Api-Key, so an anonymous POST to :8093/api/ingest
           published whatever the caller named.

  VULN-74  The ingestion endpoint accepts a declared set of event types. It used
           to republish any `event_type` it was handed, which let a key holder
           assert `payment.received` — a financial fact nothing there can
           verify — for mailing-service to deliver.

Why a checker and not a grep in the scorecard: the first versions of these rows
in this review asserted that a *name* appeared in a file, and stayed green while
the binding was removed (`var extensionAccepted = true;` satisfied a grep for
`extensionAccepted`). Every assertion below is on the binding — the guard, its
branch, and what the branch returns — and each was verified by mutation.

Usage: python3 bin/check-ingestion-boundary.py [--id VULN-73|VULN-74]
Exit 0 when the property holds, 1 with the reason otherwise.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
NGINX = ROOT / "portal/nginx.conf"
PORTAL_DOCKERFILE = ROOT / "portal/Dockerfile"
COMPOSE = ROOT / "demo/docker-compose.yml"
GATE = ROOT / "ticket-masala/src/GatekeeperApi/Program.cs"
INIT = ROOT / "demo/rabbitmq/init-permissions.sh"


def strip_comments(text: str, marker: str = "#") -> str:
    out = []
    for line in text.splitlines():
        idx = line.find(marker)
        out.append(line if idx < 0 else line[:idx])
    return "\n".join(out)


def service_block(compose: str, name: str) -> str:
    m = re.search(rf"^  {re.escape(name)}:\s*$", compose, re.M)
    if not m:
        return ""
    rest = compose[m.end():]
    nxt = re.search(r"^  [a-z0-9-]+:\s*$", rest, re.M)
    return rest[: nxt.start()] if nxt else rest


def check_vuln_73() -> list[str]:
    problems: list[str] = []
    nginx = strip_comments(NGINX.read_text())

    # 1. no machine credential is injected by the portal at all
    for pat in ("X-Api-Key", "GATEKEEPER_API_KEY", "gatekeeper-api:8080"):
        if pat in nginx:
            problems.append(f"portal/nginx.conf still references {pat!r}")

    # 2. /api/ answers explicitly instead of falling through to the SPA shell
    m = re.search(r"location\s+\^~\s+/api/\s*\{(.*?)\}", nginx, re.S)
    if not m:
        problems.append("portal/nginx.conf has no explicit `location ^~ /api/` — the SPA "
                        "fallback would answer it with index.html and a 200")
    elif "return 404" not in m.group(1):
        problems.append("`location ^~ /api/` does not return 404, so a refused path looks served")

    # 3. /api/portal/ must still reach ticket-masala (the SPA depends on it)
    portal_loc = re.search(r"location\s+\^~\s+/api/portal/\s*\{(.*?)\}", nginx, re.S)
    if not portal_loc:
        problems.append("the /api/portal/ proxy is gone — the SPA cannot reach ticket-masala")
    elif "X-Portal-Secret" not in portal_loc.group(1):
        problems.append("/api/portal/ no longer injects the portal secret")

    # 4. the container is not handed the key, and envsubst cannot rewrite it in
    block = service_block(COMPOSE.read_text(), "portal")
    if "GATEKEEPER_API_KEY" in strip_comments(block):
        problems.append("the portal service is still given GATEKEEPER_API_KEY in compose")

    dockerfile = strip_comments(PORTAL_DOCKERFILE.read_text())
    env = re.search(r"NGINX_ENVSUBST_FILTER=\"([^\"]+)\"", dockerfile)
    if not env:
        problems.append("portal/Dockerfile has no NGINX_ENVSUBST_FILTER")
    elif "GATEKEEPER_API_KEY" in env.group(1):
        problems.append("the envsubst filter still substitutes GATEKEEPER_API_KEY")
    return problems


def check_vuln_74() -> list[str]:
    problems: list[str] = []
    src = GATE.read_text()
    code = strip_comments(src, "//")

    # 1. the direct event path refuses a type outside the set, and the refusal is
    #    a 400 on that branch — not merely "a set exists".
    guard = re.search(
        r"if\s*\(\s*!\s*allowedEventTypes\.Contains\(\s*eventType\s*\)\s*\)\s*\{(.*?)\n\s*\}",
        code,
        re.S,
    )
    if not guard:
        problems.append("no `if (!allowedEventTypes.Contains(eventType))` guard on the direct path")
    elif "Results.BadRequest" not in guard.group(1):
        problems.append("the allow-list guard does not answer 400")

    # 2. absent configuration means the intake contract, not "everything"
    default = re.search(
        r"configuredEventTypes\s+is\s+null\s*\?\s*new\s+HashSet<string>\(\s*\[([^\]]+)\]",
        code,
        re.S,
    )
    if not default:
        problems.append("no explicit default for Gatekeeper:AllowedEventTypes — absence must mean "
                        "the intake contract, not an empty or open set")
    else:
        types = {t.strip().strip('"') for t in default.group(1).split(",") if t.strip()}
        # VULN-84: ticket.resolved is not part of intake. The bridge posts an invoice for
        # it, so accepting it by default let a key holder bill any ticket at any amount.
        if types != {"ticket.created"}:
            problems.append(
                f"the default accepted set is {sorted(types)}, expected ticket.created only"
            )

    # 3. present-but-empty must refuse everything rather than fall back to the default.
    #    The first version of this asserted that the literal `configuredEventTypes is
    #    null` appeared — which stays true when the assignment is coalesced with `?? ""`,
    #    making the ternary dead code that can never see null. The property is that the
    #    configuration value reaches the ternary uncoalesced.
    assign = re.search(r"var\s+configuredEventTypes\s*=\s*([^;]+);", code)
    if not assign:
        problems.append("Gatekeeper:AllowedEventTypes is never read into a variable")
    elif "??" in assign.group(1):
        problems.append("the configured value is coalesced, so absent and empty configuration "
                        "cannot be told apart — a typo in the deployment would silently open the endpoint")
    elif "configuredEventTypes is null" not in code:
        problems.append("absent and empty configuration are not distinguished, so a typo in the "
                        "deployment silently opens the endpoint")

    # 4. the legacy template+data shape publishes ticket.created, so it is bound too
    if not re.search(r'allowedEventTypes\.Contains\(\s*"ticket\.created"\s*\)', code):
        problems.append("the legacy template+data path is not gated on ticket.created")

    # 5. the broker grant may not exceed the declared contract
    block = service_block(COMPOSE.read_text(), "gatekeeper-api")
    m = re.search(r"^\s*-\s*Gatekeeper__AllowedEventTypes=(\S+)\s*$", block, re.M)
    accepted = sorted(
        t.strip() for t in (m.group(1).split(",") if m else ["ticket.created"]) if t.strip()
    )
    expected = "^event\\.(" + "|".join(re.escape(t) for t in accepted) + ")$"
    topics = [row.split(";") for row in re.findall(r'^  "([^"]+)"$', INIT.read_text(), re.M) if row.count(";") == 2]
    actual = next((t[2] for t in topics if t[0] == "gatekeeper" and t[1] == "event_exchange"), None)
    if actual is None:
        problems.append("the gatekeeper has no topic permission on event_exchange")
    elif actual != expected:
        problems.append("the gatekeeper's publish pattern is not its accepted event types:\n"
                        f"    expected {expected}\n    actual   {actual}")
    return problems


CHECKS = {"VULN-73": check_vuln_73, "VULN-74": check_vuln_74}


def main(argv: list[str]) -> int:
    wanted = list(CHECKS)
    if "--id" in argv:
        idx = argv.index("--id")
        wanted = [argv[idx + 1]]
        if wanted[0] not in CHECKS:
            print(f"FAIL unknown id {wanted[0]!r}")
            return 1

    failures = 0
    for vid in wanted:
        problems = CHECKS[vid]()
        if problems:
            failures += 1
            for p in problems:
                print(f"FAIL {vid}: {p}")
        elif "--id" in argv:
            print(f"ok {vid}")
    if failures:
        return 1
    if "--id" not in argv:
        print(f"ok: {len(wanted)} ingestion-boundary properties hold")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
