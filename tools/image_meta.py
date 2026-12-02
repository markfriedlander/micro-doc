#!/usr/bin/env python3
"""Fill the computed image fields (sha256, width, height, bytes) on card files.

Usage: python3 tools/image_meta.py content/cards [MD000028 MD000029 ...]
Deterministic bookkeeping so writers never hand-type checksums or dimensions.
Run after saving or replacing any image. Stdlib + macOS `sips`.
"""
import hashlib, json, os, re, subprocess, sys

cards_dir = sys.argv[1]
only = set(sys.argv[2:])
assets = os.path.join(os.path.dirname(os.path.abspath(cards_dir)), "assets")
for f in sorted(os.listdir(cards_dir)):
    if not f.endswith(".json") or (only and f[:-5] not in only):
        continue
    p = os.path.join(cards_dir, f)
    c = json.load(open(p, encoding="utf-8"))
    img = c.get("image") or {}
    name = img.get("file")
    if not name or not os.path.isfile(os.path.join(assets, name)):
        continue
    path = os.path.join(assets, name)
    img["sha256"] = hashlib.sha256(open(path, "rb").read()).hexdigest()
    img["bytes"] = os.path.getsize(path)
    if name.lower().endswith((".jpg", ".jpeg", ".png")):
        out = subprocess.run(["sips", "-g", "pixelWidth", "-g", "pixelHeight", path], capture_output=True, text=True).stdout
        w = re.search(r"pixelWidth: (\d+)", out); h = re.search(r"pixelHeight: (\d+)", out)
        img["width"], img["height"] = (int(w.group(1)) if w else None), (int(h.group(1)) if h else None)
    else:
        m = re.search(r'viewBox="[\d.\s-]*?([\d.]+)\s+([\d.]+)"', open(path, encoding="utf-8").read())
        img["width"], img["height"] = (float(m.group(1)), float(m.group(2))) if m else (None, None)
    c["image"] = img
    json.dump(c, open(p, "w", encoding="utf-8"), indent=2, ensure_ascii=False)
    print(f"{c['id']}: {img['width']}x{img['height']} {img['bytes']} bytes")
