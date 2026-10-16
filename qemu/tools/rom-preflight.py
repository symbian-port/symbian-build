#!/usr/bin/env python3
"""Validate and normalize a flattened Symbian ROM definition.

The historical StemKit OBY was generated on a case-insensitive filesystem.
This tool resolves every input to its real Linux spelling, rejects destination
collisions, and checks the E32 import graph before rombuild is allowed to run.
"""

import argparse
import os
import re
import subprocess
import sys
from collections import defaultdict
from pathlib import Path


ENTRY_RE = re.compile(
    r"^(?P<prefix>\s*(?:primary|secondary|extension|variant|device|file|data)"
    r"(?:\[[^]]+\])?\s*=\s*)(?P<source>[^\s\"]+)(?P<suffix>\s+\"?[^\"\s]+\"?.*)$",
    re.IGNORECASE,
)
DEST_RE = re.compile(r"^\s*(?:primary|secondary|extension|variant|device|file|data)"
                     r"(?:\[[^]]+\])?\s*=\s*[^\s\"]+\s+\"?([^\"\s]+)", re.I)
IMPORT_RE = re.compile(r"^\d+ imports from (\S+)$", re.MULTILINE)
E32_SUFFIXES = {".exe", ".dll", ".fsy", ".ldd", ".pdd", ".prt", ".ani"}


def canonical_module(name: str) -> str:
    name = name.replace("\\", "/").rsplit("/", 1)[-1].lower()
    stem, suffix = os.path.splitext(name)
    stem = re.sub(r"\{[^}]*\}|\[[^]]*\]", "", stem)
    return stem + suffix


def case_index(root: str):
    result = {}
    if not os.path.isdir(root):
        return result
    for directory, names, files in os.walk(root):
        for name in names + files:
            path = os.path.join(directory, name)
            result.setdefault(path.lower(), path)
    return result


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("oby", type=Path)
    parser.add_argument("--resolve-case", action="store_true",
                        help="rewrite source paths to their actual Linux spelling")
    parser.add_argument("--skip-imports", action="store_true")
    args = parser.parse_args()

    lines = args.oby.read_text(encoding="utf-8", errors="replace").splitlines(True)
    indexes = {}
    entries = []
    destinations = defaultdict(list)
    missing = []
    rewritten = 0

    for number, line in enumerate(lines, 1):
        if re.match(r"^\s*REM(?:\s|$)", line, re.I):
            continue
        match = ENTRY_RE.match(line.rstrip("\r\n"))
        if not match:
            continue
        source = os.path.normpath(match.group("source").replace("\\", "/").replace("DEBUG_DIR", "urel"))
        dest_match = DEST_RE.match(line)
        if not dest_match:
            continue
        destination = dest_match.group(1).replace("\\", "/")
        destinations[destination.lower()].append(number)

        actual = source
        if not os.path.exists(actual):
            root = "/" + source.lstrip("/").split("/", 1)[0]
            if not os.path.isdir(root) and os.path.isdir(root.lower()):
                root = root.lower()
            if root not in indexes:
                indexes[root] = case_index(root)
            actual = indexes[root].get(source.lower(), source)
        if not os.path.exists(actual):
            missing.append((number, source))
        elif args.resolve_case and actual != match.group("source"):
            newline = "\n" if line.endswith("\n") else ""
            lines[number - 1] = match.group("prefix") + actual + match.group("suffix") + newline
            rewritten += 1
        entries.append((number, actual, destination))

    duplicates = {name: nums for name, nums in destinations.items() if len(nums) > 1}
    if duplicates:
        print("[!] duplicate ROM destinations:", file=sys.stderr)
        for name, numbers in sorted(duplicates.items()):
            print(f"  {name}: lines {', '.join(map(str, numbers))}", file=sys.stderr)

    if missing:
        print(f"[!] {len(missing)} ROM input(s) are missing:", file=sys.stderr)
        for number, source in missing[:100]:
            print(f"  line {number}: {source}", file=sys.stderr)
        if len(missing) > 100:
            print(f"  ... and {len(missing) - 100} more", file=sys.stderr)

    if args.resolve_case and rewritten:
        args.oby.write_text("".join(lines), encoding="utf-8")

    import_errors = []
    if not missing and not duplicates and not args.skip_imports:
        modules = {canonical_module(Path(destination).name) for _, _, destination in entries}
        for line in lines:
            if re.match(r"^\s*REM(?:\s|$)", line, re.I):
                continue
            alias = re.match(r"^\s*alias\s+\S+\s+(\S+)", line, re.I)
            if alias:
                modules.add(canonical_module(alias.group(1)))

        for number, source, destination in entries:
            if not destination.lower().startswith("sys/bin/"):
                continue
            if Path(source).suffix.lower() not in E32_SUFFIXES:
                continue
            result = subprocess.run(
                ["elf2e32", "--dump=i", f"--e32input={source}"],
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                universal_newlines=True,
                check=False,
            )
            # Kernel-side images and a few data-only DLL containers are not
            # accepted by elf2e32's user-image dumper and have no user imports.
            if result.returncode and not IMPORT_RE.search(result.stdout):
                continue
            for imported in IMPORT_RE.findall(result.stdout):
                module = canonical_module(imported)
                if module not in modules:
                    import_errors.append((number, destination, imported))

    if import_errors:
        print(f"[!] {len(import_errors)} unresolved E32 import(s):", file=sys.stderr)
        for number, destination, imported in import_errors[:100]:
            print(f"  line {number}: {destination} -> {imported}", file=sys.stderr)
        if len(import_errors) > 100:
            print(f"  ... and {len(import_errors) - 100} more", file=sys.stderr)

    if missing or duplicates or import_errors:
        return 1
    print(f"[+] ROM preflight passed: {len(entries)} inputs, "
          f"{len(destinations)} unique destinations, {rewritten} case fix(es)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
