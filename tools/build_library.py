#!/usr/bin/env python3
"""Build the library that comes with the app: every approved/reference card, packed by the
normal pack builder and laid out as plain files in app/MicroDoc/Library (manifest.json,
cards.json, assets/). Xcode copies that folder into the app, and the app reads it there.
Version = UTC timestamp (YYYYMMDDHHMM), so each rebuild is a newer version.
"""
import datetime, glob, json, os, re, shutil, subprocess, sys, zipfile
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "app/MicroDoc/Library")
version = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%d%H%M")
shutil.rmtree(OUT, ignore_errors=True); os.makedirs(OUT)
r = subprocess.run([sys.executable, "-I", os.path.join(ROOT, "tools/build_pack.py"), "--title", "MicroDoc Library", "--id-title", "Micro Doc Library",  # renamed 2026-12-02; same pack_id
                    "--all", "--version", version, "--out", OUT] + sys.argv[1:], text=True)   # e.g. --drafts content/v2/cards (test builds)
if r.returncode: sys.exit(r.returncode)
built = glob.glob(os.path.join(OUT, "*.microdoc"))[0]
with zipfile.ZipFile(built) as z: z.extractall(OUT)
os.remove(built)

def for_the_watch():
    """The same library for the Watch: only what it shows (app/Shared/WatchCard.swift), drawings as their own words, in one small file."""
    out = []
    for c in json.load(open(os.path.join(OUT, "cards.json")))["cards"]:
        svg = next((f for f in ((c.get(k) or {}).get("file") or "" for k in ("drawing", "image")) if f.endswith(".svg")), None)
        if not svg: sys.exit(f"{c['id']}: no drawing for the Watch")
        svg = open(os.path.join(OUT, "assets", svg), encoding="utf-8").read()
        out.append({k: v for k, v in dict(id=c["id"], title=c["subject"]["title"], category=c["category"], headline=c["headline"], body=c["body"],
            turn=c.get("turn"), story=[{"label": b.get("label"), "text": b["text"]} for b in c.get("story") or []] or None, meaning=c.get("meaning"),
            closing=c.get("closing"), svg=re.sub(r">\s+<", "><", svg.strip()), art=(c.get("drawing") or c.get("image") or {}).get("description")).items() if v})
    path = os.path.join(ROOT, "app/MicroDocWatch/Library.json")
    json.dump(out, open(path, "w", encoding="utf-8"), ensure_ascii=False, separators=(",", ":"))
    print(f"Watch library: {len(out)} cards, {os.path.getsize(path) / 1e6:.1f} MB")
if os.path.isdir(os.path.join(ROOT, "app/MicroDocWatch")): for_the_watch()
print("library ->", os.path.relpath(OUT, ROOT), "version", version)
