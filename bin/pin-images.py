#!/usr/bin/env python3
"""Resolve container image references to immutable digests (T-13 / VULN-17).

A tag is a moving pointer. `nginx:1.27-alpine` names a line of releases, so the
bytes a deployment starts on Monday need not be the bytes it started on Friday,
and nothing in the repository records the difference. Pinning to the *index*
digest fixes that and stays portable: the index covers every architecture, so it
does not reintroduce the ARM/x64 defect VULN-19 was about.

Compose files are rewritten in place; Dockerfile `FROM` lines too, because a
build is only as reproducible as its base.

Usage:
    python3 bin/pin-images.py            # rewrite every reference to name:tag@sha256:…
    python3 bin/pin-images.py --refresh  # re-resolve references that are pinned
    python3 bin/pin-images.py --check    # exit 1 if any reference is unpinned

`--check` is the gate: it needs no network access, so CI can fail a pull request
that introduces a floating tag without contacting a registry.
"""

from __future__ import annotations

import argparse
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

COMPOSE_FILES = [
    ROOT / "demo/docker-compose.yml",
    ROOT / "docker-compose.tunnel.yml",
    ROOT / "integration-tests/docker/ticket-masala/docker-compose.test.yml",
    ROOT / "integration-tests/docker/gatekeeper-api/docker-compose.test.yml",
    ROOT / "integration-tests/docker/agentic-service/docker-compose.test.yml",
]

# `image: name:tag` in Compose, `FROM name:tag [AS alias]` in a Dockerfile.
COMPOSE_IMAGE = re.compile(r"^(?P<indent>\s*)image:\s*(?P<ref>\S+)\s*$")
DOCKERFILE_FROM = re.compile(
    r"^(?P<lead>FROM\s+(?:--platform=\S+\s+)?)(?P<ref>\S+)(?P<rest>.*)$",
    re.IGNORECASE,
)

# A digest *group*, so a doubled `@sha256:A@sha256:A` is recognised as malformed
# rather than passing as "pinned" (VULN-58).
DIGEST = re.compile(r"(@sha256:[0-9a-f]{64})+")
# Exactly one digest and nothing after it. `--check` matched a trailing digest
# only, so three references carrying the same digest twice passed the gate.
PINNED = re.compile(r"^[^@\s]+@sha256:[0-9a-f]{64}$")


def dockerfiles() -> list[Path]:
    out = []
    for path in ROOT.rglob("Dockerfile*"):
        rel = path.relative_to(ROOT)
        if any(part in {".git", "node_modules", "bin", "obj", "dist"} for part in rel.parts):
            continue
        out.append(path)
    return sorted(out)


def strip_digest(ref: str) -> str:
    return DIGEST.sub("", ref)


def has_tag(ref: str) -> bool:
    """True when the reference names a tag (a digest alone is not enough)."""
    base = strip_digest(ref)
    last = base.rsplit("/", 1)[-1]
    return ":" in last


def resolve(ref: str) -> str:
    """Return the index digest for a reference, as reported by the registry."""
    result = subprocess.run(
        ["docker", "buildx", "imagetools", "inspect", strip_digest(ref)],
        capture_output=True,
        text=True,
    )
    if result.returncode != 0:
        raise RuntimeError(f"{ref}: {result.stderr.strip().splitlines()[-1:]}")
    for line in result.stdout.splitlines():
        if line.startswith("Digest:"):
            return line.split(":", 1)[1].strip()
    raise RuntimeError(f"{ref}: no digest in registry output")


def targets() -> list[tuple[Path, str, re.Match[str], str]]:
    """(file, kind, match, reference) for every image reference we manage."""
    found: list[tuple[Path, str, re.Match[str], str]] = []
    for path in COMPOSE_FILES:
        if not path.exists():
            continue
        for line in path.read_text().splitlines():
            match = COMPOSE_IMAGE.match(line)
            if match:
                found.append((path, "compose", match, match.group("ref")))
    for path in dockerfiles():
        for line in path.read_text().splitlines():
            match = DOCKERFILE_FROM.match(line)
            if match:
                found.append((path, "dockerfile", match, match.group("ref")))
    return found


def check() -> int:
    unpinned = []
    for path, _kind, _match, ref in targets():
        if ref.startswith("$") or ref == "scratch":
            continue
        if not PINNED.match(ref):
            unpinned.append((path.relative_to(ROOT), ref))
    if not unpinned:
        print("ok: every image reference is pinned to a digest")
        return 0
    print(f"FAIL: {len(unpinned)} image reference(s) can move under the build:")
    for path, ref in unpinned:
        print(f"  {path}: {ref}")
    print("run: python3 bin/pin-images.py")
    return 1


def pin(refresh: bool) -> int:
    cache: dict[str, str] = {}
    changes = 0
    by_file: dict[Path, str] = {}

    for path, kind, match, ref in targets():
        if ref.startswith("$") or ref == "scratch":
            continue
        # A digest identifies the image on its own; a tag keeps it readable.
        if not has_tag(ref):
            print(f"  warn: {path.relative_to(ROOT)}: {ref!r} has no tag, only a digest")
        base = strip_digest(ref)
        if PINNED.match(ref) and not refresh:
            continue
        if base not in cache:
            cache[base] = resolve(base)
        pinned = f"{base}@{cache[base]}"
        if pinned == ref:
            continue
        if path not in by_file:
            by_file[path] = path.read_text()
        text = by_file[path]
        if kind == "compose":
            text = text.replace(match.group(0), f"{match.group('indent')}image: {pinned}")
        else:
            text = text.replace(
                match.group(0), f"{match.group('lead')}{pinned}{match.group('rest')}"
            )
        by_file[path] = text
        changes += 1
        print(f"  {path.relative_to(ROOT)}: {ref} -> {pinned}")

    for path, text in by_file.items():
        path.write_text(text)
    print(f"{changes} reference(s) pinned" if changes else "already pinned")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="fail if any reference is unpinned")
    parser.add_argument("--refresh", action="store_true", help="re-resolve pinned references")
    args = parser.parse_args()
    if args.check:
        return check()
    return pin(args.refresh)


if __name__ == "__main__":
    sys.exit(main())
