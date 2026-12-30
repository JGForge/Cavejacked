#!/usr/bin/env python3
import json
import sys
from pathlib import Path

mods_root = Path("mods")
if not mods_root.exists():
    print("No mods directory found.")
    sys.exit(1)

errors = 0
for mod_dir in sorted(mods_root.iterdir()):
    if not mod_dir.is_dir():
        continue
    manifest = mod_dir / "mod.json"
    if not manifest.exists():
        print(f"[ERROR] Missing mod.json in {mod_dir}")
        errors += 1
        continue
    data_dir = mod_dir / "data"
    if data_dir.exists():
        for jf in sorted(data_dir.glob("*.json")):
            try:
                json.loads(jf.read_text(encoding="utf-8"))
            except Exception as exc:
                print(f"[ERROR] Invalid JSON in {jf}: {exc}")
                errors += 1

if errors:
    sys.exit(1)
print("All mod manifests and JSON files are valid.")
