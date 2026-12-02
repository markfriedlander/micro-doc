#!/bin/bash
# Quick, token-free status of the current Codex run.   bash tools/codex_status.sh
REPO="$(cd "$(dirname "$0")/.." && pwd)"; WT="$(dirname "$REPO")/MicroDoc-codex"
LOG=$(ls -t "$REPO"/.codex-logs/*.jsonl 2>/dev/null | head -1)
echo "Latest Codex log: $(basename "$LOG")  (modified $(stat -f '%Sm' -t '%H:%M:%S' "$LOG"))"
if pgrep -f "codex-cli/bin/codex exec" >/dev/null || pgrep -f "CodexCLI.app/Contents/MacOS/codex exec" >/dev/null; then echo "Codex: RUNNING"; else echo "Codex: not running"; fi
B=$(basename "$LOG" | sed -E 's/^(images-|review-)?(batch-[0-9]+).*/\2/')
A="$WT/content/assignments/$B.json"
if [ -f "$A" ]; then
  python3 - "$A" "$WT" <<'PY'
import json,os,sys
a=json.load(open(sys.argv[1])); wt=sys.argv[2]
ids=[c["id"] for c in a["cards"]]
cards=[i for i in ids if os.path.exists(f"{wt}/content/cards/{i}.json")]
draw=[i for i in ids if os.path.exists(f"{wt}/content/assets/{i}-drawing.svg")]
img=[i for i in cards if (json.load(open(f"{wt}/content/cards/{i}.json")).get("image") or {}).get("status")=="obtained"]
print(f"{a['batch_id']}: {len(cards)}/{len(ids)} cards written, {len(draw)} drawings, {len(img)} photos")
PY
  P="$WT/content/reports/$B-progress.jsonl"
  [ -f "$P" ] && echo "Last step: $(tail -1 "$P" | python3 -c 'import json,sys;d=json.loads(sys.stdin.read());print(d["id"],d["step"],d["result"],d["time"][11:19])')"
fi
python3 - "$LOG" <<'PY'
import json,sys
for l in reversed(open(sys.argv[1]).read().splitlines()):
    try: e=json.loads(l)
    except: continue
    it=e.get("item",{})
    if it.get("type")=="agent_message": print("Codex last said:", it.get("text","")[:200].replace("\n"," ")); break
PY
