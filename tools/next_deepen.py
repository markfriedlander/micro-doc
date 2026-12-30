#!/usr/bin/env python3
"""Assign the next short cards (no story yet) to a deepen batch, in ID order.

  python3 tools/next_deepen.py deepen-04 [16]
Cards already in a deepen batch are passed over, also those a writer answered NO STORY for.
"""
import datetime, glob, json, sys
if len(sys.argv) < 2: sys.exit(__doc__)
b, n = sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else 16
done = {c["id"] for f in glob.glob("content/assignments/deepen-*.json") for c in json.load(open(f))["cards"]}
short = [c for f in sorted(glob.glob("content/cards/*.json")) for c in [json.load(open(f))] if not c.get("story") and c["id"] not in done]
cards = [{"id": c["id"], "subject": c["subject"]["title"], "canon_ref": c["subject"].get("canon_ref"), "kind": c["kind"], "category": c["category"],
          "angle": "Give this short early card the mini story that makes it stick (writer_brief, DEEPEN CARDS)."} for c in short[:n]]
json.dump({"batch_id": b, "created": str(datetime.date.today()), "assigned_to": {"vendor": "anthropic"},
           "purpose": "Short early cards without a story: make them stick (owner, 2026-12-27)", "mode": "deepen", "cards": cards},
          open(f"content/assignments/{b}.json", "x"), ensure_ascii=False, indent=2)
print(b, len(cards), "cards;", len(short) - len(cards), "short cards left after these")
for c in cards: print(c["id"], c["subject"])
