#!/usr/bin/env python3
"""Generate the UTF-16 software version used to invalidate AppArc caches."""

import argparse
import hashlib
import os
import re
import sys
from pathlib import Path


ENTRY_RE = re.compile(
    r"^\s*(?:primary|secondary|extension|variant|device|file|data)"
    r"(?:\[[^]]+\])?\s*=\s*(?P<source>[^\s\"]+)",
    re.IGNORECASE,
)


def resolve_case(path: str) -> Path:
    candidate = Path(os.path.normpath(path.replace("\\", "/").replace("DEBUG_DIR", "urel")))
    if candidate.exists():
        return candidate

    parts = candidate.parts
    current = Path(parts[0])
    for part in parts[1:]:
        exact = current / part
        if exact.exists():
            current = exact
            continue
        try:
            match = next(entry for entry in current.iterdir()
                         if entry.name.lower() == part.lower())
        except (StopIteration, OSError):
            return candidate
        current = match
    return current


def write_version(output: Path, version: str) -> None:
    # SysUtil::GetSWVersion requires a BOM-prefixed UTF-16LE display string.
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_bytes(b"\xff\xfe" + version.encode("utf-16le"))


def content_version(oby: Path, output: Path) -> str:
    digest = hashlib.sha256()
    digest.update(b"syborg-system-rom-version-v1\0")
    digest.update(oby.read_bytes())

    output = output.resolve()
    sources = set()
    for line in oby.read_text(encoding="utf-8", errors="replace").splitlines():
        if re.match(r"^\s*REM(?:\s|$)", line, re.IGNORECASE):
            continue
        match = ENTRY_RE.match(line)
        if not match:
            continue
        source = resolve_case(match.group("source"))
        if source.resolve() != output:
            sources.add(source)

    missing = [source for source in sources if not source.is_file()]
    if missing:
        for source in sorted(missing, key=lambda item: str(item).lower()):
            print(f"[!] system-version input missing: {source}", file=sys.stderr)
        raise FileNotFoundError(f"{len(missing)} ROM input(s) missing")

    for source in sorted(sources, key=lambda item: str(item).lower()):
        digest.update(str(source).encode("utf-8"))
        digest.update(b"\0")
        with source.open("rb") as stream:
            for chunk in iter(lambda: stream.read(1024 * 1024), b""):
                digest.update(chunk)

    return "Syborg system " + digest.hexdigest()[:32]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("paths", type=Path, nargs="+")
    parser.add_argument("--placeholder", action="store_true",
                        help="create the file before the OBY availability filter runs")
    args = parser.parse_args()

    if args.placeholder:
        if len(args.paths) != 1:
            parser.error("the placeholder form accepts only OUTPUT")
        output = args.paths[0]
        version = "Syborg system pending"
    else:
        if len(args.paths) != 2:
            parser.error("expected OBY OUTPUT")
        oby, output = args.paths
        version = content_version(oby, output)

    write_version(output, version)
    print(f"[+] system software version: {version}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
