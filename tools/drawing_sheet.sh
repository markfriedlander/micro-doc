#!/bin/bash
# One picture of up to 20 house drawings side by side, to look a batch over (the owner likes to see them).
#   bash tools/drawing_sheet.sh out.png content/assets/MD000613-drawing.svg ...
out=$1; shift; t=$(mktemp -d)
{ echo '<svg xmlns="http://www.w3.org/2000/svg" width="1000" height="600" viewBox="0 0 1000 600"><rect width="1000" height="600" fill="white"/>'; n=0
for f in "$@"; do echo "<g transform='translate($((n%5*200)),$((n/5*150)))' color='black'>"; sed -e 's/<?xml[^>]*>//' "$f" | python3 -c '
import re, sys
s = sys.stdin.read(); w, h = map(float, re.search(r"viewBox=.0 0 ([0-9.]+) ([0-9.]+)", s).groups()); k = min(200 / w, 150 / h)   # any shape of drawing fits its box
style = " ".join(m for m in re.findall(r"[a-z-]+=\"[^\"]*\"", re.search(r"<svg[^>]*>", s).group()) if re.match("fill|stroke|font|color", m))
print(f"<g {style} transform=\"translate({(200 - w * k) / 2} {(150 - h * k) / 2}) scale({k})\">" + re.sub(r"<svg[^>]*>", "", s, count=1).replace("</svg>", "") + "</g>")'; echo "</g>"; n=$((n+1)); done; echo '</svg>'; } > "$t/s.svg"
sips -s format png "$t/s.svg" --out "$out" >/dev/null && echo "$out"
