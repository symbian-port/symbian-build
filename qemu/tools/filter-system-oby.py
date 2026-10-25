#!/usr/bin/env python3
"""Reduce the historical StemKit closure to artifacts built for rom-system."""

import os
import re
import sys
from pathlib import Path


ENTRY_RE = re.compile(
    r"^(?P<prefix>\s*(?:primary|secondary|extension|variant|device|file|data)"
    r"(?:\[[^]]+\])?\s*=\s*)(?P<source>[^\s\"]+)(?P<suffix>\s+\"?[^\"\s]+\"?.*)$",
    re.IGNORECASE,
)
ECOM_RE = re.compile(r"^\s*__ECOM_PLUGIN\((.*)\)\s*$", re.I)


class Resolver:
    def __init__(self):
        self.indexes = {}
        for r in ["/epoc32/release/armv5/urel", "/epoc32/data", "/epoc32/rombuild", "/epoc32/winscw"]:
            if os.path.isdir(r):
                for directory, dirs, files in os.walk(r):
                    for name in dirs + files:
                        actual = os.path.join(directory, name)
                        self.indexes[actual.lower()] = actual

    def __call__(self, path):
        path = os.path.normpath(path.replace("\\", "/").replace("DEBUG_DIR", "urel"))
        if os.path.exists(path):
            return path
        res = self.indexes.get(path.lower())
        if res:
            return res
        root = "/" + path.lstrip("/").split("/", 1)[0]
        if root not in ("/epoc32", "") and os.path.isdir(root):
            for directory, dirs, files in os.walk(root):
                for name in dirs + files:
                    actual = os.path.join(directory, name)
                    self.indexes[actual.lower()] = actual
            return self.indexes.get(path.lower())
        return None


def destination(line):
    match = re.match(
        r"^\s*(?:primary|secondary|extension|variant|device|file|data)"
        r"(?:\[[^]]+\])?\s*=\s*[^\s\"]+\s+\"?([^\"\s]+)", line, re.I)
    return match.group(1).replace("\\", "/") if match else None


def main():
    if len(sys.argv) != 3:
        print(f"usage: {sys.argv[0]} INPUT OUTPUT", file=sys.stderr)
        return 2
    source, output = map(Path, sys.argv[1:])
    resolver = Resolver()
    selected = []
    omitted = 0

    for raw in source.read_text(encoding="utf-8", errors="replace").splitlines():
        match = ENTRY_RE.match(raw)
        if match and not re.match(r"^\s*REM(?:\s|$)", raw, re.I):
            actual = resolver(match.group("source"))
            if not actual:
                omitted += 1
                continue
            selected.append(match.group("prefix") + actual + match.group("suffix"))
            continue

        plugin = ECOM_RE.match(raw)
        if plugin:
            parts = [part.strip() for part in plugin.group(1).split(",")]
            if len(parts) != 6:
                omitted += 1
                continue
            binary = resolver(parts[0].replace("\\", "/") + "/" + parts[4])
            resource_name = os.path.splitext(parts[4])[0] + ".rsc"
            resource = resolver(parts[2].replace("\\", "/") + "/" + parts[3].replace("\\", "/") + "/" + resource_name) or resolver(parts[2].replace("\\", "/") + "/" + resource_name)
            if not binary or not resource:
                omitted += 1
                continue
            selected.append(f'file={binary} "{parts[1].replace(chr(92), "/")}/{parts[5]}"')
            selected.append(f'data={resource} "{parts[3].replace(chr(92), "/")}/{resource_name}"')
            continue

        selected.append(raw)

    targets = {destination(line).lower() for line in selected if destination(line)}
    final = []
    for line in selected:
        patch = re.match(r"^\s*patchdata\s+(\S+)", line, re.I)
        if patch and not any(target.endswith("/" + patch.group(1).lower()) for target in targets):
            omitted += 1
            continue
        alias = re.match(r"^\s*alias\s+(\S+)\s+(\S+)", line, re.I)
        if alias and alias.group(1).replace("\\", "/").lower().lstrip("/") not in targets:
            omitted += 1
            continue
        final.append(line)

    output.write_text("\n".join(final) + "\n", encoding="utf-8")
    print(f"[+] selected {len(targets)} ROM destinations; omitted {omitted} unavailable entries")
    return 0


if __name__ == "__main__":
    sys.exit(main())
