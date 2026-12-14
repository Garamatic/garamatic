#!/usr/bin/env python3
"""Check the pipeline definitions, because a workflow cannot be run here.

GitHub Actions only executes on GitHub, so nothing in this repository would
notice a workflow that references a file that does not exist, calls a `just`
target that was renamed, checks out a path that never existed, or gains a step
with neither `run` nor `uses`. That is the same class of defect the security
review keeps finding in other people's gates: a pipeline that is green for a
reason unrelated to the thing it claims to check.

What is checked:
  1. every workflow parses as YAML and declares triggers and jobs;
  2. every step has exactly one of `run` or `uses`;
  3. every `uses: ./...` resolves to a file in this repository;
  4. every external `uses:` is pinned to a version, not a branch;
  5. paths named inside `run:` blocks exist (bin/ scripts, csproj files,
     package.json prefixes, compose files);
  6. `just <target>` and `make <target>` name targets that exist;
  7. no workflow pushes or deploys — that stays a manual, documented step;
  8. every branch named in a trigger exists in the list of intended branches.

Exit: 0 clean, 1 a defect, 2 nothing to check (a pipeline that silently passes
because the directory is empty is worse than one that fails).
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

try:
    import yaml
except ImportError:  # pragma: no cover
    print("FAIL: pyyaml is not installed, so the workflows cannot be checked", file=sys.stderr)
    sys.exit(2)

ROOT = Path(__file__).resolve().parent.parent
WORKFLOWS = sorted((ROOT / ".github" / "workflows").glob("*.yml"))
COMPOSITE_ACTIONS = sorted((ROOT / ".github" / "actions").glob("*/action.yml"))

# The branch model the rubric asks for: dev -> test/acc -> main.
INTENDED_BRANCHES = {"dev", "test", "acc", "main"}

problems: list[str] = []


def fail(where: str, message: str) -> None:
    problems.append(f"{where}: {message}")


def load(path: Path) -> dict:
    try:
        data = yaml.safe_load(path.read_text())
    except yaml.YAMLError as exc:
        fail(path.name, f"not valid YAML: {exc}")
        return {}
    if not isinstance(data, dict):
        fail(path.name, "does not parse to a mapping")
        return {}
    return data


def triggers(doc: dict) -> dict:
    # PyYAML resolves the bare key `on` to the boolean True (YAML 1.1).
    value = doc.get("on", doc.get(True))
    if value is None:
        fail("workflow", "declares no triggers")
        return {}
    return value if isinstance(value, dict) else {}


def check_branch_filters(name: str, doc: dict) -> None:
    for event, spec in triggers(doc).items():
        if not isinstance(spec, dict):
            continue
        for key in ("branches", "branches-ignore"):
            for branch in spec.get(key) or []:
                if branch.startswith("!"):
                    branch = branch[1:]
                if branch not in INTENDED_BRANCHES:
                    fail(name, f"trigger on branch {branch!r}, which is not one of {sorted(INTENDED_BRANCHES)}")


def steps_of(job_name: str, job: dict) -> list[dict]:
    steps = job.get("steps")
    if not isinstance(steps, list) or not steps:
        fail(job_name, "job declares no steps")
        return []
    return [s for s in steps if isinstance(s, dict)]


def check_uses(where: str, uses: str) -> None:
    if uses.startswith("./"):
        target = ROOT / uses[2:]
        if not (target.is_file() or (target / "action.yml").is_file()):
            fail(where, f"uses local action {uses!r}, which does not exist")
        return
    if "@" not in uses:
        fail(where, f"uses {uses!r} without a version")
        return
    ref = uses.rsplit("@", 1)[1]
    if ref in {"main", "master", "HEAD"}:
        fail(where, f"uses {uses!r}, a moving branch rather than a pinned version")


_PATH_TOKEN = re.compile(r"(?:^|[\s=])((?:\./)?[\w./-]+/[\w./-]+|[\w./-]+\.(?:sh|py|csproj|json|yml|yaml))\b")


def check_run_paths(name: str, where: str, script: str) -> None:
    if re.search(r"\bgit\s+push\b", script):
        fail(where, "runs `git push` — deployment is a documented manual step, not a pipeline side effect")
    if re.search(r"\b(docker\s+compose\s+up|kubectl\s+apply|helm\s+upgrade)\b", script):
        fail(where, "deploys a stack; the pipeline builds, it does not deploy")

    for raw in script.splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        for token in _PATH_TOKEN.findall(line):
            if token.startswith(("http://", "https://")) or "github.com" in token:
                continue
            candidate = ROOT / token
            # Only assert on tokens that name this repository's own files: a
            # bare `a/b` is ambiguous, a known script/extension is not.
            if token.startswith("bin/") or token.endswith((".sh", ".py", ".csproj")):
                if not candidate.exists():
                    fail(where, f"references {token!r}, which does not exist")
            elif token.startswith(("demo/", "portal/", "masala-web/", "agentic-service/",
                                   "ticket-masala/", "odoo-integration/", "mailing-service/",
                                   "integration-tests/", "security-review/")):
                if not candidate.exists():
                    fail(where, f"references {token!r}, which does not exist")

    for tool, source in (("just", ROOT / "justfile"), ("make", ROOT / "Makefile")):
        if not source.is_file():
            continue
        declared = set(re.findall(r"^([a-zA-Z0-9_-]+):", source.read_text(), re.MULTILINE))
        # The tool has to be in command position — start of a line, or after
        # `;`, `&&`, `||`, `|` or `$(`. A `\b` match anywhere in the text also
        # matched prose inside an error message ("... or make them public"),
        # which is how this check first failed on its own wording.
        pattern = re.compile(
            rf"(?:^|[;&|]|\$\()\s*{tool}\s+(?:-{{1,2}}[\w-]+\s+)*([A-Za-z0-9_-]+)",
            re.MULTILINE,
        )
        for target in pattern.findall(script):
            if target not in declared:
                fail(where, f"calls `{tool} {target}`, which is not a target in {source.name}")


def check_checkout_order(name: str, job_name: str, steps: list[dict]) -> None:
    """A local `./` action needs the repository to be on disk first.

    This is not a style rule: the first published run of these workflows failed
    in nine seconds across six jobs with "Can't find 'action.yml' ... Did you
    forget to run actions/checkout before running your local action?". The
    repository is not cloned until `actions/checkout` runs, so a local composite
    action cannot be a job's first step — and nothing local could have noticed,
    which is why the rule lives here.
    """
    checked_out = False
    for step in steps:
        uses = str(step.get("uses", ""))
        if uses.startswith("actions/checkout@"):
            checked_out = True
            continue
        if uses.startswith("./") and not checked_out:
            fail(
                f"{name}/{job_name}/{step.get('name', '<unnamed>')}",
                f"uses the local action {uses!r} before any `actions/checkout`, which cannot work: the repository is not on disk yet",
            )


def check_workflow(path: Path) -> None:
    name = path.name
    doc = load(path)
    if not doc:
        return
    check_branch_filters(name, doc)

    jobs = doc.get("jobs")
    if not isinstance(jobs, dict) or not jobs:
        fail(name, "declares no jobs")
        return
    for job_name, job in jobs.items():
        if not isinstance(job, dict):
            fail(name, f"job {job_name!r} is not a mapping")
            continue
        if not job.get("runs-on"):
            fail(name, f"job {job_name!r} declares no runs-on")
        check_checkout_order(name, job_name, steps_of(f"{name}/{job_name}", job))
        for step in steps_of(f"{name}/{job_name}", job):
            where = f"{name}/{job_name}/{step.get('name', '<unnamed>')}"
            has_run, has_uses = "run" in step, "uses" in step
            if has_run == has_uses:
                fail(where, "a step needs exactly one of `run` or `uses`")
            if has_uses:
                check_uses(where, str(step["uses"]))
            if has_run:
                check_run_paths(name, where, str(step["run"]))


def check_composite(path: Path) -> None:
    doc = load(path)
    if not doc:
        return
    runs = doc.get("runs") or {}
    if runs.get("using") != "composite":
        fail(path.name, "is not a composite action")
    for step in runs.get("steps") or []:
        where = f"{path.parent.name}/{step.get('name', '<unnamed>')}"
        has_run, has_uses = "run" in step, "uses" in step
        if has_run == has_uses:
            fail(where, "a step needs exactly one of `run` or `uses`")
        if has_uses:
            check_uses(where, str(step["uses"]))
        if has_run:
            check_run_paths(path.name, where, str(step["run"]))


def check_local_action_references() -> None:
    """A workflow using a composite action that does not exist is a red build."""
    declared = {p.parent.name for p in COMPOSITE_ACTIONS}
    for path in WORKFLOWS:
        for uses in re.findall(r"uses:\s*(\./\.github/actions/[\w-]+)", path.read_text()):
            if uses.rsplit("/", 1)[1] not in declared:
                fail(path.name, f"uses local action {uses!r}, which has no action.yml")


def main() -> int:
    if not WORKFLOWS:
        print("FAIL: no workflows found — a pipeline check that finds nothing is not a pass", file=sys.stderr)
        return 2

    for path in WORKFLOWS:
        check_workflow(path)
    for path in COMPOSITE_ACTIONS:
        check_composite(path)
    check_local_action_references()

    if problems:
        print(f"FAIL: {len(problems)} problem(s) in the pipeline definitions")
        for problem in problems:
            print(f"  - {problem}")
        return 1

    total_steps = 0
    for path in WORKFLOWS:
        doc = load(path) or {}
        for job in (doc.get("jobs") or {}).values():
            total_steps += len(job.get("steps") or [])
    print(f"ok: {len(WORKFLOWS)} workflow(s), {len(COMPOSITE_ACTIONS)} composite action(s), {total_steps} steps checked")
    return 0


if __name__ == "__main__":
    sys.exit(main())
