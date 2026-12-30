#!/usr/bin/env python3
"""Print cards as the reader meets them (cover, pages, meaning, closing), to read a batch over.

  python3 tools/show_card.py MD000011 MD000017      (staged version in content/v2/cards first, else the library's)
"""
import json, os, sys
if len(sys.argv) < 2: sys.exit(__doc__)
for i in sys.argv[1:]:
    p = next(p for p in (f"content/v2/cards/{i}.json", f"content/cards/{i}.json") if os.path.exists(p))
    c = json.load(open(p)); print(f"## {i} {c['headline']} / {c.get('turn')}\n{c['body']}")
    for b in c.get("story") or []: print(f" > {b['label']}: " + b["text"].replace("\n", " "))
    print(f" = {c.get('meaning')} // {c['closing']}\n")
