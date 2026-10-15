#!/usr/bin/env python3
"""
map_repositories.py - Maps Symbian repositories to the canonical Foundation tree topology.

Loads repository to target mount-path mappings from a JSON mapping file (or falls back
to parsing index markdown) and creates symbolic links:
  /workspace/repos/<repo_name> -> /sf/...
                               -> /sftools/...
                               -> /utilities/...
                               -> /interim/...
                               -> /examples/...
                               -> /api_ref/...
"""

import os
import sys
import re
import json
import argparse

def find_workspace_root(start_dir):
    """Locate the root of the symbian-build workspace containing repos/."""
    candidates = [start_dir, "/workspace", os.getcwd()]
    for candidate in candidates:
        if candidate and os.path.isdir(os.path.join(candidate, "repos")):
            return candidate
    return start_dir

def find_mapping_file(workspace, custom_path=None):
    """Locate repository mapping JSON file across common search locations."""
    if custom_path and os.path.isfile(custom_path):
        return custom_path

    candidates = [
        os.path.join(workspace, "docker", "repository_mapping.json"),
        os.path.join(workspace, "docker", "repository_map.json"),
        os.path.join(workspace, "repository_mapping.json"),
        os.path.join(os.path.dirname(os.path.abspath(__file__)), "repository_mapping.json"),
        "/opt/symbian/scripts/repository_mapping.json",
    ]
    for candidate in candidates:
        if os.path.isfile(candidate):
            return candidate
    return None

def load_json_mapping(mapping_path, repos_dir):
    """Extract repository to mount-path mappings from a JSON mapping file."""
    if not os.path.isfile(mapping_path):
        raise FileNotFoundError(f"Repository mapping JSON file not found at: {mapping_path}")

    with open(mapping_path, "r", encoding="utf-8") as f:
        data = json.load(f)

    mappings = []
    if isinstance(data, dict):
        for repo_name, target in data.items():
            if isinstance(target, dict):
                dst = target.get("target") or target.get("dst") or target.get("path")
            else:
                dst = str(target)
            
            repo_name = repo_name.strip()
            dst = dst.strip()
            src_path = os.path.join(repos_dir, repo_name)
            if os.path.exists(src_path):
                mappings.append((src_path, dst, repo_name))
            else:
                print(f"[WARN] Repository directory not found on disk: {src_path}", file=sys.stderr)
    elif isinstance(data, list):
        for item in data:
            if isinstance(item, dict):
                repo_name = (item.get("repo") or item.get("name") or item.get("source") or "").strip()
                dst = (item.get("target") or item.get("dst") or item.get("path") or "").strip()
                if repo_name and dst:
                    src_path = os.path.join(repos_dir, repo_name)
                    if os.path.exists(src_path):
                        mappings.append((src_path, dst, repo_name))
                    else:
                        print(f"[WARN] Repository directory not found on disk: {src_path}", file=sys.stderr)

    return mappings

def parse_index_md(index_path, repos_dir):
    """Fallback: extract repository to mount-path mappings from markdown file."""
    if not os.path.isfile(index_path):
        raise FileNotFoundError(f"Index mapping file not found at: {index_path}")

    with open(index_path, "r", encoding="utf-8") as f:
        content = f.read()

    # Matches table entries: [repo_dir](./path) | `sys_id` | `target_mount_path`
    matches = re.findall(r"\[([^\]]+)\]\([^\)]+\)\s*\|\s*`([^`]+)`.*?\|\s*`([^`]+)`", content)
    mappings = []
    
    for repo_name, sys_id, dst in matches:
        repo_name = repo_name.strip()
        sys_id = sys_id.strip()
        dst = dst.strip()

        # Disambiguate duplicate destination mounts in index.md
        if "sf.tools.platformtools" in repo_name:
            dst = "/sf/tools/platformtools"
        elif "sf.tools.rndtools" in repo_name:
            dst = "/sf/tools/rndtools"
        elif "sf.tools.homescreentools" in repo_name:
            dst = "/sf/tools/homescreentools"

        src_path = os.path.join(repos_dir, repo_name)
        if os.path.exists(src_path):
            mappings.append((src_path, dst, repo_name))
        else:
            print(f"[WARN] Repository directory not found on disk: {src_path}", file=sys.stderr)

    return mappings

def create_symlinks(mappings, target_root="/"):
    """Create directory symlinks for each mapping."""
    created = 0
    updated = 0
    skipped = 0

    for src_path, dst_path, repo_name in mappings:
        # Determine actual destination on the filesystem
        if target_root == "/":
            dest = dst_path
        else:
            dest = os.path.join(target_root, dst_path.lstrip("/"))

        parent_dir = os.path.dirname(dest)
        os.makedirs(parent_dir, exist_ok=True)

        if os.path.islink(dest):
            current_target = os.readlink(dest)
            if current_target == src_path:
                skipped += 1
                continue
            else:
                os.unlink(dest)
                updated += 1
        elif os.path.exists(dest):
            # Already exists as regular directory or file
            skipped += 1
            continue

        os.symlink(src_path, dest)
        created += 1

    # Ensure /sf/adapt symlinks to /sf/adaptation for sysdef compatibility
    adapt_target = os.path.join(target_root, "sf/adaptation") if target_root != "/" else "/sf/adaptation"
    adapt_link = os.path.join(target_root, "sf/adapt") if target_root != "/" else "/sf/adapt"
    if os.path.exists(adapt_target) and not os.path.exists(adapt_link):
        os.symlink(adapt_target, adapt_link)
        print(f"[INFO] Created compatibility alias: {adapt_link} -> {adapt_target}")

    # Ensure /sf/adaptation/qemu alias for case sensitivity
    qemu_cap = os.path.join(target_root, "sf/adaptation/Qemu") if target_root != "/" else "/sf/adaptation/Qemu"
    qemu_lower = os.path.join(target_root, "sf/adaptation/qemu") if target_root != "/" else "/sf/adaptation/qemu"
    if os.path.exists(qemu_cap) and not os.path.exists(qemu_lower):
        os.symlink(qemu_cap, qemu_lower)
        print(f"[INFO] Created compatibility alias: {qemu_lower} -> {qemu_cap}")

    return created, updated, skipped

def main():
    parser = argparse.ArgumentParser(description="Map Symbian repositories into canonical tree.")
    parser.add_argument("--workspace", default=None, help="Path to symbian-build root directory")
    parser.add_argument("--mapping", default=None, help="Path to repository JSON mapping file")
    parser.add_argument("--target-root", default="/", help="Root directory for mounting (default: /)")
    args = parser.parse_args()

    workspace = args.workspace or find_workspace_root(os.getcwd())
    repos_dir = os.path.join(workspace, "repos")

    mapping_json = find_mapping_file(workspace, args.mapping)

    print(f"==================================================")
    print(f" Symbian Repository Topology Linker")
    print(f" Workspace   : {workspace}")
    print(f" Repositories: {repos_dir}")
    print(f" Target Root : {args.target_root}")
    if mapping_json:
        print(f" Mapping JSON: {mapping_json}")
    print(f"==================================================")

    if not os.path.isdir(repos_dir):
        print(f"[ERROR] Repositories folder does not exist at {repos_dir}", file=sys.stderr)
        sys.exit(1)

    if mapping_json and os.path.isfile(mapping_json):
        mappings = load_json_mapping(mapping_json, repos_dir)
        print(f"[INFO] Loaded {len(mappings)} package mappings from {os.path.basename(mapping_json)}")
    else:
        index_md = os.path.join(workspace, "docs", "repo-index.md")
        if not os.path.isfile(index_md):
            index_md = os.path.join(repos_dir, "index.md")
        print(f"[INFO] JSON mapping not found. Falling back to {index_md}...")
        mappings = parse_index_md(index_md, repos_dir)
        print(f"[INFO] Found {len(mappings)} valid package mappings in {os.path.basename(index_md)}")

    created, updated, skipped = create_symlinks(mappings, args.target_root)
    print(f"[SUCCESS] Mapping complete: {created} created, {updated} updated, {skipped} already present.")
    print(f"[INFO] Master paths available: /sf, /sftools, /utilities, /interim")

if __name__ == "__main__":
    main()
