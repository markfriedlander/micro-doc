#!/usr/bin/env python3
"""House-style checker for drawings (content/assets/*-drawing.svg), any vendor.

  python3 tools/lint_drawings.py            # report
  python3 tools/lint_drawings.py --fix      # normalise the mechanical parts in place

Covers drawings AND diagram images (cards whose image is an SVG diagram).\nChecks the parts of the style a tool can judge:
- viewBox "0 0 200 150"; monochrome (only currentColor / none; no other colours)
- no <script>, <image>, <foreignObject>, external href, event handlers
- stroke widths between 0.6 and 2.5 (house line weight ~1.5)
- exactly one label: <text> with font-family="monospace", font-size 6.5–9, letter-spacing ≥ 1
--fix normalises label font-family/size/letter-spacing to the house values
(monospace / 7.5 / 2). Composition and wit are judged by eye (contact sheet).
"""
import glob, os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
fix = "--fix" in sys.argv
# --v2 lints the studio's staging folder (content/v2), including story-page drawings (-bN.svg).
V2 = "--v2" in sys.argv
CARDS_DIR, ASSETS_DIR = ("content/v2/cards", "content/v2/assets") if V2 else ("content/cards", "content/assets")
PATTERNS = ["*-drawing.svg", "*-b[0-9].svg"] if V2 else ["*-drawing.svg"]
bad = 0
import json
diagram_files = set()
for cf in glob.glob(os.path.join(ROOT, CARDS_DIR, "*.json")):
    im = json.load(open(cf, encoding="utf-8")).get("image") or {}
    if im.get("status") == "diagram" and (im.get("file") or "").endswith(".svg"):
        diagram_files.add(os.path.join(ROOT, ASSETS_DIR, im["file"]))
FILES = {f for pat in PATTERNS for f in glob.glob(os.path.join(ROOT, ASSETS_DIR, pat))}
for p in sorted(FILES | diagram_files):
    if not os.path.exists(p):   # a card names a diagram that isn't there (yet): report it, don't crash (2026-12-19)
        bad += 1
        print(f"{os.path.basename(p)}: MISSING (named by a card's image block)")
        continue
    s = open(p, encoding="utf-8").read()
    probs = []
    vb = re.search(r'viewBox="([^"]+)"', s)
    if not vb or vb.group(1).split() != ["0", "0", "200", "150"]:
        probs.append(f"viewBox {vb.group(1) if vb else None!r}")
    colours = set(re.findall(r'(?:stroke|fill|color)\s*[:=]\s*"?\s*(#[0-9a-fA-F]{3,8}|rgb[a]?\([^)]*\)|[a-zA-Z]+)', s))
    colours -= {"currentColor", "none", "transparent", "inherit"}
    if colours:
        probs.append(f"colours {sorted(colours)}")
    if re.search(r"<script|<image|foreignObject|href\s*=\s*['\"]http|\son\w+\s*=", s, re.I):
        probs.append("active/external content")
    widths = [float(w) for w in re.findall(r'stroke-width\s*[:=]\s*"?([0-9.]+)', s)]
    scales = re.findall(r'scale\(([0-9.]+)\)', s)      # one scaled group: the lines are as wide as they're drawn
    if len(scales) == 1: widths = [round(w * float(scales[0]), 2) for w in widths]
    if widths and (min(widths) < 0.6 or max(widths) > 2.5):
        probs.append(f"stroke-width range {min(widths)}–{max(widths)}")
    texts = re.findall(r"<text\b[^>]*>", s)
    if len(texts) != 1:
        probs.append(f"{len(texts)} labels")
    for t in texts:
        fam = re.search(r'font-family="([^"]*)"', t)
        size = re.search(r'font-size="([0-9.]+)"', t)
        ls = re.search(r'letter-spacing="([0-9.]+)"', t)
        if not fam or fam.group(1) != "monospace": probs.append(f"font {fam.group(1) if fam else None!r}")
        if not size or not (6.5 <= float(size.group(1)) <= 9): probs.append(f"font-size {size.group(1) if size else None}")
        if not ls or float(ls.group(1)) < 1: probs.append(f"letter-spacing {ls.group(1) if ls else None}")
    if fix and len(texts) == 1:
        def norm(m):
            t = m.group(0)
            t = re.sub(r'\sfont-family="[^"]*"', "", t); t = re.sub(r'\sfont-size="[^"]*"', "", t)
            t = re.sub(r'\sletter-spacing="[^"]*"', "", t)
            return t[:-1].rstrip("/").rstrip() + ' font-family="monospace" font-size="7.5" letter-spacing="2"' + ("/>" if t.endswith("/>") else ">")
        s2 = re.sub(r"<text\b[^>]*>", norm, s)
        if s2 != s:
            open(p, "w", encoding="utf-8").write(s2)
    if probs:
        bad += 1
        print(f"{os.path.basename(p)}: " + "; ".join(probs))
print(f"\n{len(FILES | diagram_files)} drawings+diagrams, {bad} with style issues" + (" (label fonts normalised)" if fix else ""))
