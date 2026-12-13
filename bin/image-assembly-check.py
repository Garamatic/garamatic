#!/usr/bin/env python3
"""Assert that a shipped .NET image carries architecture-neutral assemblies.

Why this exists: VULN-19 was four Dockerfiles that published with
`-r linux-x64` while their base images are multi-arch, so every container died
at startup on arm64 with "The assembly architecture is not compatible". A grep
for the flag catches a *future* regression; it cannot tell you what the image you
are about to ship actually contains. This reads the PE header of the entry
assembly inside the image and fails unless it is IL-only (machine `0x014c`).

Usage:
    python3 bin/image-assembly-check.py <image> <path-inside-image> [...]

Example:
    python3 bin/image-assembly-check.py demo-ticket-masala /app/TicketMasala.Web.dll

Exits 1 if any assembly is built for a specific CPU.
"""

from __future__ import annotations

import struct
import subprocess
import sys
import tempfile
from pathlib import Path

MACHINES = {
    0x014C: "x86 / AnyCPU (IL-only)",
    0x8664: "x86-64",
    0xAA64: "arm64",
    0x01C4: "arm",
}


def machine_of(path: Path) -> int:
    data = path.read_bytes()[:0x200]
    if data[:2] != b"MZ":
        raise ValueError(f"{path} is not a PE file")
    e_lfanew = struct.unpack_from("<I", data, 0x3C)[0]
    if data[e_lfanew : e_lfanew + 4] != b"PE\0\0":
        raise ValueError(f"{path} has no PE signature")
    return struct.unpack_from("<H", data, e_lfanew + 4)[0]


def copy_out(image: str, inner: str, dest: Path) -> None:
    name = f"asm-check-{abs(hash((image, inner))) % 10_000}"
    subprocess.run(["docker", "create", "--name", name, image], check=True,
                   stdout=subprocess.DEVNULL)
    try:
        subprocess.run(["docker", "cp", f"{name}:{inner}", str(dest)], check=True,
                       stdout=subprocess.DEVNULL)
    finally:
        subprocess.run(["docker", "rm", name], check=True, stdout=subprocess.DEVNULL)


def main() -> int:
    if len(sys.argv) < 3:
        print(__doc__.strip().splitlines()[8], file=sys.stderr)
        return 2
    image, paths = sys.argv[1], sys.argv[2:]
    bad = 0
    with tempfile.TemporaryDirectory() as tmp:
        for inner in paths:
            dest = Path(tmp) / Path(inner).name
            try:
                copy_out(image, inner, dest)
                machine = machine_of(dest)
            except Exception as exc:  # noqa: BLE001 - report and continue
                print(f"FAIL {image}:{inner} — {exc}")
                bad += 1
                continue
            label = MACHINES.get(machine, f"unknown 0x{machine:04x}")
            ok = machine == 0x014C
            print(f"{'ok  ' if ok else 'FAIL'} {image}:{inner} — machine {label}")
            bad += 0 if ok else 1
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
