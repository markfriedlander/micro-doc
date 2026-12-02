#!/usr/bin/env python3
"""Pick the next batch of unused canon subjects, spread across the whole canon.

  python3 tools/pick_subjects.py batch-0006 --vendor openai [--scale 1.0]

Skips any canon line already used (by canon_ref) or whose normalised title matches an
existing card. Maps canon sections to categories/kinds. Assigns the next free IDs.
Writes content/assignments/<batch>.json. Review the printed list for near-duplicates
(e.g. "The Sphinx" vs "Great Sphinx") before running a writer.
"""
import argparse, collections, glob, json, os, re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
STAND = {"TV", "Self-Help", "Literature", "Novels", "Film", "Albums", "Songs", "Painting", "Sculpture",
         "Architecture & Landmarks", "Design (industrial/graphic/tech)",
         "Installation / Performance / Photography / Media", "Sovereign States"}
QUOTA = {"Film": 4, "Albums": 4, "Songs": 3, "TV": 3, "Novels": 3, "Literature": 3, "Painting": 3, "Sculpture": 1,
         "Installation / Performance / Photography / Media": 1, "Design (industrial/graphic/tech)": 2,
         "Architecture & Landmarks": 2, "Self-Help": 3, "Sovereign States": 3}
UMBQ = {"UNESCO": 3, "History": 4, "Scientific Milestones": 3, "Philosophy": 2, "World Religions": 2,
        "Technology & Innovation": 2, "Environment & Human Impact": 1, "Foundational Texts": 2}


def norm(s):
    s = s.lower().replace("–", "-").replace("—", "-")
    s = re.sub(r"\(.*?\)", "", s); s = re.sub(r"\bthe\b", "", s); s = re.sub(r"[^a-z0-9]+", " ", s)
    return " ".join(sorted(s.split()))


def catkind(u, s, t):
    simple = {"TV": ("Television", "work"), "Film": ("Film", "work"), "Albums": ("Music", "work"), "Songs": ("Music", "work"),
              "Painting": ("Art", "work"), "Sculpture": ("Art", "work"),
              "Installation / Performance / Photography / Media": ("Art", "work"),
              "Architecture & Landmarks": ("Architecture", "place"), "Literature": ("Literature", "work"),
              "Novels": ("Literature", "work"), "Sovereign States": ("Places", "place")}
    if s in simple: return simple[s]
    if s.startswith("Design"): return "Design", "work"
    if s == "Self-Help":
        return ("Leadership", "practice") if re.search(r"Drucker|Goldsmith|Willink|Dalio|One Minute Manager|Start With Why", t) else ("Living Well", "practice")
    if u == "Foundational Texts":
        return {"Philosophy & Thought": ("Philosophy", "idea"), "Law, Politics & Society": ("Society", "idea"),
                "Science & Knowledge": ("Science", "discovery")}.get(s, ("Literature", "work"))
    if u == "UNESCO":
        return {"Natural Wonders": ("Nature", "place"), "Religious & Cultural Icons": ("Architecture", "place"),
                "Modern / Industrial Icons": ("Architecture", "place")}.get(s, ("Places", "place"))
    return {"Scientific Milestones": ("Science", "discovery"), "History": ("History", "moment"),
            "Philosophy": ("Philosophy", "idea"), "World Religions": ("Religion", "idea"),
            "Technology & Innovation": ("Technology", "discovery"),
            "Environment & Human Impact": ("Nature", "moment")}.get(u, (None, None))


def main():
    ap = argparse.ArgumentParser(); ap.add_argument("batch"); ap.add_argument("--vendor", default="openai")
    ap.add_argument("--scale", type=float, default=1.0)
    a = ap.parse_args()
    lines = open(os.path.join(ROOT, "content/canon.txt"), encoding="utf-8").read().splitlines()
    used, usedn, maxid = set(), set(), 0
    for f in glob.glob(os.path.join(ROOT, "content/cards/*.json")) + glob.glob(os.path.join(ROOT, "content/assignments/*.json")):
        d = json.load(open(f, encoding="utf-8"))
        for c in d.get("cards", [d]):
            ref = (c.get("canon_ref") or (c.get("subject") or {}).get("canon_ref") or "") if isinstance(c.get("subject"), dict) else c.get("canon_ref", "")
            m = re.match(r"canon\.txt:(\d+)", ref or "")
            if m: used.add(int(m.group(1)))
            title = c["subject"]["title"] if isinstance(c.get("subject"), dict) else c.get("subject", "")
            usedn.add(norm(title))
            mid = re.match(r"MD(\d{6})$", c.get("id", ""))
            if mid and int(mid.group(1)) < 500000: maxid = max(maxid, int(mid.group(1)))
    for i in used: usedn.add(norm(re.sub(r"^\s*\d+\.\s*", "", lines[i - 1])))
    umb = sec = None; prev = False; groups = collections.defaultdict(list); seen = set()
    for i, l in enumerate(lines, 1):
        if l.startswith("#"):
            name = l.strip("# ").strip()
            if prev: umb = sec
            sec = name; prev = True; continue
        m = re.match(r"\s*\d+\.\s*(.*)", l)
        if not m: continue
        if sec in STAND: umb = None
        prev = False; t = m.group(1).strip(); n = norm(t)
        if i in used or n in usedn or n in seen: continue
        seen.add(n); groups[(umb, sec)].append((i, t))
    picks = []
    for (u, s), lst in groups.items():
        q = round(QUOTA.get(s, 0) * a.scale)
        if q: picks += [(u, s, x) for x in lst[::max(1, len(lst) // q)][:q]]
    for uq, q0 in UMBQ.items():
        q = round(q0 * a.scale); pool = collections.defaultdict(list)
        for (u, s), lst in groups.items():
            if u == uq: pool[s] += lst
        out = []
        while len(out) < q and any(pool.values()):
            for s in list(pool):
                if pool[s] and len(out) < q: out.append((uq, s, pool[s].pop(0)))
        picks += out
    cards = []; nxt = maxid + 1
    for (u, s, (ln, t)) in picks:
        cat, kind = catkind(u, s, t)
        cards.append({"id": f"MD{nxt:06d}", "subject": t, "canon_ref": f"canon.txt:{ln}", "kind": kind, "category": cat,
                      "angle": "Writer's choice: the single most illuminating angle; compelling, calming, memorable."}); nxt += 1
    out = {"batch_id": a.batch, "created": __import__("datetime").date.today().isoformat(),
           "assigned_to": {"vendor": a.vendor}, "purpose": "Canon coverage.", "id_range": [cards[0]["id"], cards[-1]["id"]], "cards": cards}
    json.dump(out, open(os.path.join(ROOT, f"content/assignments/{a.batch}.json"), "w", encoding="utf-8"), indent=2, ensure_ascii=False)
    print(len(cards), cards[0]["id"], "..", cards[-1]["id"]); print("; ".join(c["subject"][:36] for c in cards))


if __name__ == "__main__":
    main()
