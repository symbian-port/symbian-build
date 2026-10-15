#!/bin/bash
# Apply (or verify / revert) the local patch series stored in qemu/patches/.
#
# The repos/* submodules point at upstream forks. Our QEMU/Syborg fixes are kept
# as patch files in this repo so a fresh `git submodule update --init` plus this
# script reproduces the exact source tree that the docs describe.
#
#   qemu/patches/<submodule-dir-name>/NNNN-description.patch
#
# Usage: apply-patches.sh [apply|check|revert]     (default: apply)
#   apply   apply every patch that is not already applied (idempotent)
#   check   report status only; exit 1 if any patch is neither applied nor applicable
#   revert  reverse every applied patch, newest first
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PATCH_ROOT="$ROOT/qemu/patches"
MODE="${1:-apply}"
rc=0

status_of() { # <repo-dir> <patch>
    if git -C "$1" apply --reverse --check --whitespace=nowarn "$2" 2>/dev/null; then
        echo applied
    elif git -C "$1" apply --check --whitespace=nowarn "$2" 2>/dev/null; then
        echo pending
    else
        echo conflict
    fi
}

for dir in "$PATCH_ROOT"/*/; do
    name="$(basename "$dir")"
    repo="$ROOT/repos/$name"
    if [ ! -e "$repo/.git" ]; then
        echo "[!] $name: submodule not checked out (run: git submodule update --init repos/$name)"
        rc=1; continue
    fi
    patches=("$dir"*.patch)
    [ "$MODE" = revert ] && mapfile -t patches < <(printf '%s\n' "${patches[@]}" | sort -r)
    for p in "${patches[@]}"; do
        s="$(status_of "$repo" "$p")"
        label="$name/$(basename "$p")"
        case "$MODE:$s" in
            apply:pending)   git -C "$repo" apply --whitespace=nowarn "$p"; echo "[+] applied    $label" ;;
            apply:applied)   echo "[=] up-to-date $label" ;;
            revert:applied)  git -C "$repo" apply --reverse --whitespace=nowarn "$p"; echo "[-] reverted   $label" ;;
            revert:pending)  echo "[=] not applied $label" ;;
            check:*)         echo "[?] $s  $label"; [ "$s" = conflict ] && rc=1 ;;
            *:conflict)      echo "[!] CONFLICT   $label (tree has diverged from the patch base)"; rc=1 ;;
        esac
    done
done
exit $rc
