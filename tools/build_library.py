#!/usr/bin/env python3
"""Build the app's bundled seed pack: every approved/reference card, packed as
app/MicroDoc/Library/seed.microdoc through the normal pack builder. The app installs
it on launch through the same importer as any expansion pack.
Version = UTC timestamp (YYYYMMDDHHMM), so each rebuild is a newer version.
"""
import datetime, glob, os, shutil, subprocess, sys
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "app/MicroDoc/Library")
version = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%d%H%M")
shutil.rmtree(OUT, ignore_errors=True); os.makedirs(OUT)
r = subprocess.run([sys.executable, "-I", os.path.join(ROOT, "tools/build_pack.py"), "--title", "MicroDoc Library", "--id-title", "Micro Doc Library",  # renamed 2026-12-02; same pack_id
                    "--all", "--version", version, "--out", OUT] + sys.argv[1:], text=True)   # e.g. --drafts content/v2/cards (test builds)
if r.returncode: sys.exit(r.returncode)
built = glob.glob(os.path.join(OUT, "*.microdoc"))[0]
os.rename(built, os.path.join(OUT, "seed.microdoc"))
print("seed ->", os.path.relpath(os.path.join(OUT, "seed.microdoc"), ROOT), "version", version)
