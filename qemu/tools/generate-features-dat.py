#!/usr/bin/env python3
"""
Generate binary features.dat for Symbian Feature Manager Server (UID 0x10205054).
Packs features from featuredatabase.xml and syborg_stem_features.iby into
the binary format expected by CFeatMgrFeatureRegistry::ReadFileL.
"""

import os
import sys
import struct
import xml.etree.ElementTree as ET
from pathlib import Path


def generate_features_dat(xml_path, iby_path, out_path):
    # 1. Parse XML database
    tree = ET.parse(xml_path)
    root = tree.getroot()

    # Map name.lower() -> (name, uid, default_sf)
    features_by_name = {}
    features = {}  # uid -> [sf, ud]

    for f in root.findall(".//feature"):
        name = f.get("name")
        uid = int(f.get("uid"), 0)
        sf = int(f.get("statusflags", "1"), 0)
        features_by_name[name.lower()] = (name, uid, sf)
        features[uid] = [sf, 0]

    dsrs = []
    for d in root.findall(".//defaultfeaturerange"):
        low = int(d.get("loweruid"), 0)
        high = int(d.get("higheruid"), 0)
        dsrs.append((low, high))

    if not dsrs:
        # Fallback default range if none defined in XML
        dsrs.append((0x10279806, 0x10281805))

    # 2. Parse IBY overrides if provided
    if iby_path and os.path.exists(iby_path):
        with open(iby_path, "r", encoding="utf-8", errors="replace") as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("//"):
                    continue
                parts = line.split()
                kw = parts[0].upper()
                if kw not in ("FEATURE", "EXCLUDE_FEATURE"):
                    continue
                feat = parts[1]

                if feat.isdigit():
                    uid = int(feat, 0)
                elif feat.lower().startswith("0x"):
                    uid = int(feat, 16)
                elif feat.lower() in features_by_name:
                    uid = features_by_name[feat.lower()][1]
                else:
                    print(f"[!] Warning: Unknown feature '{feat}' in {iby_path}", file=sys.stderr)
                    continue

                sf = 1 if kw == "FEATURE" else 0
                ud = 0
                if "SF" in parts:
                    sf_val = int(parts[parts.index("SF") + 1], 0)
                    if kw == "FEATURE":
                        sf = sf_val | 1
                    else:
                        sf = sf_val & ~1
                if "UD" in parts:
                    ud = int(parts[parts.index("UD") + 1], 0)

                features[uid] = [sf, ud]

    # 3. Pack binary features.dat
    # Format:
    # Header:
    #   char[4] magic = 'feat' (0x74616566)
    #   uint16  version = 1
    #   uint16  flags = 0
    #   uint32  num_features
    #   uint32  num_dsrs
    # Feature entries (num_features times):
    #   uint32  uid
    #   uint32  status_flags
    #   uint32  user_data
    # DSR entries (num_dsrs times):
    #   uint32  low_uid
    #   uint32  high_uid

    sorted_uids = sorted(features.keys())
    num_features = len(sorted_uids)
    num_dsrs = len(dsrs)

    buf = bytearray()
    buf.extend(struct.pack("<4sHHII", b"feat", 1, 0, num_features, num_dsrs))

    for uid in sorted_uids:
        sf, ud = features[uid]
        buf.extend(struct.pack("<III", uid, sf, ud))

    for low, high in dsrs:
        buf.extend(struct.pack("<II", low, high))

    out_file = Path(out_path)
    out_file.parent.mkdir(parents=True, exist_ok=True)
    out_file.write_bytes(buf)
    print(f"[+] Generated {out_path} ({len(buf)} bytes, {num_features} features, {num_dsrs} DSRs)")


def main():
    if len(sys.argv) < 3:
        print(f"Usage: {sys.argv[0]} <featuredatabase.xml> <syborg_stem_features.iby> <output_features.dat>", file=sys.stderr)
        sys.exit(1)

    xml_path = sys.argv[1]
    iby_path = sys.argv[2] if len(sys.argv) > 3 else None
    out_path = sys.argv[3] if len(sys.argv) > 3 else sys.argv[2]

    generate_features_dat(xml_path, iby_path, out_path)


if __name__ == "__main__":
    main()
