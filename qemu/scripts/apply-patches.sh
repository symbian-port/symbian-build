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

# Test a complete series against a temporary index.  Reversing newest first is
# important when a later patch edits lines introduced by an earlier one.
series_all_applied() { # <repo-dir> <patch>...
    local repo="$1"
    shift
    local patches=("$@")
    local temp_index i

    temp_index="$(mktemp)"
    rm -f "$temp_index"
    GIT_INDEX_FILE="$temp_index" git -C "$repo" read-tree HEAD
    GIT_INDEX_FILE="$temp_index" git -C "$repo" add -u --
    for p in "${patches[@]}"; do
        while IFS=$'\t' read -r _ _ file; do
            [ -n "$file" ] && [ -f "$repo/$file" ] && GIT_INDEX_FILE="$temp_index" git -C "$repo" add -- "$file" 2>/dev/null || true
        done < <(git apply --numstat "$p" 2>/dev/null || true)
    done
    for ((i=${#patches[@]}-1; i>=0; i--)); do
        if ! GIT_INDEX_FILE="$temp_index" git -C "$repo" apply --cached --reverse \
                --check --whitespace=nowarn "${patches[$i]}" 2>/dev/null; then
            rm -f "$temp_index"
            return 1
        fi
        GIT_INDEX_FILE="$temp_index" git -C "$repo" apply --cached --reverse \
            --whitespace=nowarn "${patches[$i]}" || {
                rm -f "$temp_index"
                return 1
            }
    done
    rm -f "$temp_index"
}

check_series() { # <repo-dir> <patch>...
    local repo="$1"
    shift
    local patches=("$@")
    local states=() temp_index i p label

    temp_index="$(mktemp)"
    rm -f "$temp_index"
    GIT_INDEX_FILE="$temp_index" git -C "$repo" read-tree HEAD
    GIT_INDEX_FILE="$temp_index" git -C "$repo" add -u --
    for p in "${patches[@]}"; do
        while IFS=$'\t' read -r _ _ file; do
            [ -n "$file" ] && [ -f "$repo/$file" ] && GIT_INDEX_FILE="$temp_index" git -C "$repo" add -- "$file" 2>/dev/null || true
        done < <(git apply --numstat "$p" 2>/dev/null || true)
    done

    for ((i=${#patches[@]}-1; i>=0; i--)); do
        p="${patches[$i]}"
        if GIT_INDEX_FILE="$temp_index" git -C "$repo" apply --cached --reverse \
                --check --whitespace=nowarn "$p" 2>/dev/null; then
            states[$i]=applied
            GIT_INDEX_FILE="$temp_index" git -C "$repo" apply --cached --reverse \
                --whitespace=nowarn "$p" || {
                    states[$i]=conflict
                    rc=1
                }
        elif GIT_INDEX_FILE="$temp_index" git -C "$repo" apply --cached --check \
                --whitespace=nowarn "$p" 2>/dev/null; then
            states[$i]=pending
        else
            states[$i]=conflict
            rc=1
        fi
    done

    rm -f "$temp_index"
    for ((i=0; i<${#patches[@]}; i++)); do
        p="${patches[$i]}"
        label="$(basename "$repo")/$(basename "$p")"
        echo "[?] ${states[$i]}  $label"
    done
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
    if [ "$MODE" = check ]; then
        check_series "$repo" "${patches[@]}"
        continue
    fi
    if [ "$MODE" = apply ] && series_all_applied "$repo" "${patches[@]}"; then
        for p in "${patches[@]}"; do
            echo "[=] up-to-date $name/$(basename "$p")"
        done
        continue
    fi
    for p in "${patches[@]}"; do
        s="$(status_of "$repo" "$p")"
        label="$name/$(basename "$p")"
        case "$MODE:$s" in
            apply:pending)   git -C "$repo" apply --whitespace=nowarn "$p"; echo "[+] applied    $label" ;;
            apply:applied)   echo "[=] up-to-date $label" ;;
            revert:applied)  git -C "$repo" apply --reverse --whitespace=nowarn "$p"; echo "[-] reverted   $label" ;;
            revert:pending)  echo "[=] not applied $label" ;;
            *:conflict)      echo "[!] CONFLICT   $label (tree has diverged from the patch base)"; rc=1 ;;
        esac
    done
done
exit $rc
