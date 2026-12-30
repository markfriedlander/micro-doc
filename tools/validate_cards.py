#!/usr/bin/env python3
"""Validate MicroDoc card files against authoring/AUTHORING.md.

Usage: python3 tools/validate_cards.py content/cards [--batch content/assignments/batch-0001.json]
  --no-quotes   the cards were published without the words quoted from their sources (the public
                library: title, link and what each source supports are kept)
Exit code 0 = no errors (warnings allowed), 1 = errors.
Stdlib only, so any agent (Claude, Codex, ...) can run it.
"""
import hashlib, json, os, re, subprocess, sys

CATEGORIES = {"Music", "Film", "Television", "Literature", "Art", "Architecture", "Design", "Science",
              "Technology", "History", "Philosophy", "Religion", "Places", "Nature", "Society",
              "Living Well", "Leadership"}
KINDS = {"work", "idea", "discovery", "place", "person", "moment", "practice", "story", "myth", "origin"}
EVIDENCE = {"well_supported", "mixed", "contested", "failed_replication", "philosophy_not_science", "anecdotal"}
STATUSES = {"reference", "drafted", "fact_checked", "rejected", "approved"}
EXPERIENCE_HOSTS = {"apple_music": ("music.apple.com",), "youtube": ("www.youtube.com", "youtube.com", "youtu.be")}
IMG_STATUS = {"obtained", "diagram", "missing", "linked"}   # linked: we link to it, not keep it (2026-12-07)
LINK_KINDS = {"read", "watch", "listen", "see"}
FREE = ("public domain", "cc0", "cc by", "cc-by", "pd-", "no known copyright", "no restrictions", "copyrighted free use")
NO_QUOTES = "--no-quotes" in sys.argv
ID_RE = re.compile(r"^MD\d{4,6}$")
HYPE = re.compile(r"\b(iconic|legendary|groundbreaking|masterpiece|game-chang\w*)\b", re.I)
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# One card per subject (owner ruling 2026-12-19). A card merged into another is retired: its ID is never
# used again and nothing may link to it. Canon lines that repeat a subject already covered are listed in
# skipped-duplicates.json; no card may be written for them.
_ret = os.path.join(ROOT, "content/registry/retired.json")
RETIRED = json.load(open(_ret, encoding="utf-8")) if os.path.isfile(_ret) else {}
_skip = os.path.join(ROOT, "content/assignments/skipped-duplicates.json")
SKIPPED_LINES = {int(m.group(1)): x.get("duplicate_of", "") for x in
                 (json.load(open(_skip, encoding="utf-8"))["cards"] if os.path.isfile(_skip) else [])
                 for m in [re.match(r"canon\.txt:(\d+)", x.get("canon_ref", ""))] if m}


def canon_line(c):
    m = re.match(r"canon\.txt:(\d+)", ((c.get("subject") or {}).get("canon_ref") or "") if isinstance(c.get("subject"), dict) else "")
    return int(m.group(1)) if m else None


def words(s):
    return len(re.findall(r"[\w’'-]+", s or ""))


def check(path, assets_dir, allowed_ids):
    errs, warns = [], []
    E, W = errs.append, warns.append
    try:
        c = json.load(open(path, encoding="utf-8"))
    except Exception as e:
        return [f"invalid JSON: {e}"], []
    cid = c.get("id", "")
    if not ID_RE.match(cid): E(f"bad id {cid!r}")
    if cid in RETIRED: E(f"{cid} is retired (merged into {RETIRED[cid]['merged_into']}); never reuse it")
    linked = {r.get("id") for r in c.get("related") or []} | set(re.findall(r"\]\((MD\d{4,6})\)", json.dumps(c, ensure_ascii=False)))
    for x in sorted(linked & set(RETIRED)): E(f"links to retired card {x}; link {RETIRED[x]['merged_into']} instead")
    ln = canon_line(c)
    if ln in SKIPPED_LINES: E(f"canon.txt:{ln} is a known duplicate subject ({SKIPPED_LINES[ln]}); see skipped-duplicates.json")
    if os.path.basename(path) != f"{cid}.json": E("file name must be <id>.json")
    if allowed_ids is not None and cid not in allowed_ids: E(f"{cid} is not in the assigned batch")
    ref = c.get("status") == "reference"
    if c.get("status") not in STATUSES: E(f"status must be one of {sorted(STATUSES)}")
    if c.get("kind") not in KINDS: E(f"kind must be one of {sorted(KINDS)}")
    if c.get("category") not in CATEGORIES: E(f"category {c.get('category')!r} not allowed")
    subj = c.get("subject") or {}
    if not subj.get("title"): E("subject.title required")
    h, b, cl = c.get("headline") or "", c.get("body") or "", c.get("closing") or ""
    v2 = c.get("format") == 2
    bw = words(b)
    if v2:   # deep cards: docs/FORMAT_V2.md
        if not h or len(h) > 60: E(f"headline must be 1–60 chars (is {len(h)})")
        t = c.get("turn")
        if t is not None and (not t or len(t) > 70): E(f"turn must be 1–70 chars (is {len(t or '')})")
        if not (25 <= bw <= 50): E(f"cover body must be 25–50 words (is {bw})")
        story = c.get("story") or []
        if not isinstance(story, list) or len(story) > 8: E("story must be a list of at most 8 beats")
        for i, beat in enumerate(story if isinstance(story, list) else []):
            if not (beat.get("label") or "").strip(): E(f"beat {i+1} needs a label")
            tw = words(beat.get("text"))
            if not (30 <= tw <= 70): E(f"beat {i+1} ({beat.get('label')}) must be 30–70 words (is {tw})")
            pic = beat.get("picture")
            if pic:
                pf = pic.get("file") or ""
                if not os.path.isfile(os.path.join(assets_dir, pf)): E(f"beat {i+1} picture {pf!r} missing")
                if pic.get("kind") not in ("drawing", "image"): E(f"beat {i+1} picture kind must be drawing or image")
                # VoiceOver reads this aloud (docs/ACCESSIBILITY_CHECKLIST.md).
                if len((pic.get("description") or "").strip()) < 10: E(f"beat {i+1} picture needs a description (VoiceOver reads it)")
                if pic.get("kind") == "image" and not (pic.get("license") and pic.get("credit")):
                    E(f"beat {i+1} image needs license and credit")
        mw = words(c.get("meaning"))
        if c.get("meaning") is not None and mw > 45: E(f"meaning must be ≤ 45 words (is {mw})")
        for r in c.get("related") or []:
            if not ID_RE.match(r.get("id", "")): E(f"related id {r.get('id')!r} is not a card id")
    else:
        if not h or len(h) > 36: E(f"headline must be 1–36 chars (is {len(h)})")
        if not (30 <= bw <= 70): E(f"body must be 30–70 words (is {bw})")
        if len(b) > 420: E(f"body must be ≤ 420 chars (is {len(b)})")
        if bw > 55: W(f"body is {bw} words; fine if it earns it; never trim at the cost of being compelling")
    if not cl or len(cl) > 90: E(f"closing must be 1–90 chars (is {len(cl)})")
    if cl.startswith("*"): E("closing must not be wrapped in asterisks")
    for field, text in (("headline", h), ("body", b), ("closing", cl)):
        if "!" in text: W(f"{field} contains '!'")
        if HYPE.search(text): W(f"{field} uses hype word {HYPE.search(text).group(0)!r}")
    d = c.get("date")
    if d is not None and not isinstance(d, dict): E("date must be an object or null")
    if c.get("kind") == "story" and c.get("spoiler") is not True: E("story cards must set spoiler: true")
    if c.get("kind") == "practice" and c.get("evidence_label") not in EVIDENCE:
        E(f"practice cards need evidence_label in {sorted(EVIDENCE)}")
    if c.get("evidence_label") not in EVIDENCE | {None}: E("unknown evidence_label")
    # sources
    srcs = c.get("sources") or []
    if not ref:
        nonwiki = [s for s in srcs if "wikipedia.org" not in (s.get("url") or "")]
        hosts = {re.sub(r"^www\.", "", (s.get("url") or "").split("/")[2]) for s in nonwiki if (s.get("url") or "").count("/") >= 2}
        if len(nonwiki) < 2 or len(hosts) < 2: E("need ≥ 2 non-Wikipedia sources from ≥ 2 different sites")
    for i, s in enumerate(srcs):
        u = s.get("url") or ""
        if not u.startswith("https://"): E(f"source {i}: url must be https")
        if not ref:
            for k in ("title", "accessed", "supports") + (() if NO_QUOTES else ("quote",)):
                if not s.get(k): E(f"source {i}: {k} required")
            if s.get("quote") and words(s["quote"]) > 40: E(f"source {i}: quote must be ≤ 40 words")
    # A BCE date is stored as a negative year (2026-12-21: seven cards had it positive, so the app filed them under CE).
    _dt = c.get("date") or {}; _disp, _y = _dt.get("display") or "", _dt.get("start")
    if isinstance(_y, int):
        _bce = re.search(r"\bBCE?\b", _disp) and not re.search(r"\b(CE|AD)\b", re.split(r"[–—-]|\bto\b", _disp)[0])
        if _bce and _y > 0: E(f"date.start must be negative for a BCE date ({_disp}, start {_y})")
        if _y < 0 and not re.search(r"\bBCE?\b", _disp): E(f"date.start is negative but the date isn't BCE ({_disp})")
    # experience
    for i, x in enumerate(c.get("experience") or []):
        t, u = x.get("type"), x.get("url") or ""
        if t not in ("apple_music", "youtube", "web"): E(f"experience {i}: bad type {t!r}")
        if not u.startswith("https://"): E(f"experience {i}: url must be https")
        if "&amp;" in u or " " in u: E(f"experience {i}: url contains an HTML escape or space")
        elif t in EXPERIENCE_HOSTS and u.split("/")[2] not in EXPERIENCE_HOSTS[t]:
            E(f"experience {i}: {t} url must be on {EXPERIENCE_HOSTS[t]}")
    # image
    img = c.get("image") or {}
    st = img.get("status")
    if st not in IMG_STATUS: E(f"image.status must be one of {sorted(IMG_STATUS)}")
    if st in ("obtained", "diagram"):
        f = img.get("file")
        p = os.path.join(assets_dir, f or "")
        if not f or not os.path.isfile(p): E(f"image file {f!r} not found in {assets_dir}")
        else:
            if not f.startswith(cid + "."): E("image file must be named <id>.<ext>")
            sha = hashlib.sha256(open(p, "rb").read()).hexdigest()
            if img.get("sha256") != sha: E("image sha256 mismatch")
            if img.get("render") not in ("original", "template"): E("image.render must be original|template")
            if f.lower().endswith((".jpg", ".jpeg", ".png")):
                try:
                    out = subprocess.run(["sips", "-g", "pixelWidth", "-g", "pixelHeight", p],
                                         capture_output=True, text=True).stdout
                    dims = [int(x) for x in re.findall(r"pixel\w+: (\d+)", out)]
                    if dims and max(dims) < 1000 and st == "obtained": W(f"image long edge {max(dims)} < 1000 px")
                    mods = (img.get("modifications") or "").lower()
                    if "upscal" in mods or "enlarg" in mods: E("image was upscaled; use the largest original instead (never upscale)")
                    if dims and max(dims) > 2400: E(f"image long edge {max(dims)} > 2400 px (sips -Z 2000)")
                except FileNotFoundError:
                    W("sips not available; image size unchecked")
            if f.lower().endswith(".svg"):
                svg = open(p, encoding="utf-8").read()
                if re.search(r"<script|href\s*=\s*['\"]http|foreignObject|on\w+\s*=", svg, re.I):
                    E("svg contains active or external content")
            if f and os.path.isfile(p):
                if img.get("bytes") != os.path.getsize(p) or not img.get("width") or not img.get("height"):
                    E("image width/height/bytes missing or stale (run: python3 tools/image_meta.py content/cards <ID>)")
        if st == "obtained":
            for k in ("description", "creator", "source_page", "file_url", "license", "credit", "accessed", "modifications"):
                if not img.get(k): E(f"image.{k} required for obtained images")
            if "restrictions" not in img: E("image.restrictions required (null if none)")
            if img.get("accessed") and not re.match(r"^\d{4}-\d{2}-\d{2}$", img["accessed"]): E("image.accessed must be YYYY-MM-DD")
    elif st == "missing" and not img.get("notes"):
        E("image.notes must explain why the image is missing")
    elif st == "linked":
        if img.get("file"): E("a linked image keeps no file (file must be null)")
        if not (img.get("link") or "").startswith("https://"): E("image.link (https) required for linked images")
        if not img.get("description"): E("image.description required for linked images")
    if st == "obtained" and c.get("status") in ("drafted", "fact_checked"):
        lic = (img.get("license") or "").lower()
        if not any(k in lic for k in FREE) or "personal" in lic:
            E("only freely licensed images may be kept (public domain, CC0, CC BY); link to others with status \"linked\" (AUTHORING §5)")
    for k in c.get("constellations") or []:
        if not re.fullmatch(r"[a-z0-9]+(-[a-z0-9]+)*", k.get("id") or ""): E("constellations: id must be a lowercase slug like apollo-11")
        if not (k.get("name") or "").strip() or len(k["name"]) > 40: E("constellations: name required, at most 40 characters")
        if "hub" in k and not isinstance(k["hub"], bool): E("constellations: hub must be true or false")
    for l in c.get("links") or []:
        if l.get("kind") not in LINK_KINDS: E(f"links: kind must be one of {sorted(LINK_KINDS)}")
        if not (l.get("url") or "").startswith("https://"): E("links: url must be https")
    dr = c.get("drawing")
    if dr and len((dr.get("description") or "").strip()) < 10: E("drawing needs a description (VoiceOver reads it)")
    if (c.get("image") or {}).get("status") in ("obtained", "diagram") and not (c["image"].get("description") or "").strip():
        E("image.description required (VoiceOver reads it)")
    if dr:
        f = dr.get("file") or ""
        p2 = os.path.join(assets_dir, f)
        if not f.endswith(".svg") or not os.path.isfile(p2): E(f"drawing file {f!r} missing (must be .svg in assets)")
        else:
            svg = open(p2, encoding="utf-8").read()
            if re.search(r"<script|<image|href\s*=\s*['\"]http|foreignObject|on\w+\s*=", svg, re.I): E("drawing svg has active/external content")
            if "currentColor" not in svg: E("drawing svg must use currentColor")
    prod = c.get("producer") or {}
    if not prod.get("vendor") or not prod.get("agent"): E("producer.vendor and producer.agent required")
    return errs, warns


def main():
    args = sys.argv[1:]
    if not args:
        print(__doc__); sys.exit(2)
    cards_dir = args[0]
    assets_dir = os.path.join(os.path.dirname(os.path.abspath(cards_dir)), "assets")
    allowed = None
    if "--batch" in args:
        b = json.load(open(args[args.index("--batch") + 1]))
        allowed = {x["id"] for x in b["cards"]}
    files = sorted(f for f in os.listdir(cards_dir) if f.endswith(".json"))
    if "--status" in args:   # e.g. --status approved,reference (what a pack build ships)
        want = set(args[args.index("--status") + 1].split(","))
        files = [f for f in files if json.load(open(os.path.join(cards_dir, f), encoding="utf-8")).get("status") in want]
    if allowed is not None:
        files = [f for f in files if f[:-5] in allowed]
    total_e = 0
    seen = set()
    # Two cards on one canon line are the same subject: compare against the whole library, not just this folder.
    lines_used = {}
    for d in {os.path.abspath(cards_dir), os.path.join(ROOT, "content/cards"), os.path.join(ROOT, "content/v2/cards")}:
        for g in (sorted(os.listdir(d)) if os.path.isdir(d) else []):
            if not g.endswith(".json"): continue
            try: ln = canon_line(json.load(open(os.path.join(d, g), encoding="utf-8")))
            except Exception: continue
            if ln: lines_used.setdefault(ln, set()).add(g[:-5])
    for f in files:
        e, w = check(os.path.join(cards_dir, f), assets_dir, allowed)
        cid = f[:-5]
        if cid in seen: e.append("duplicate id")
        seen.add(cid)
        try: ln = canon_line(json.load(open(os.path.join(cards_dir, f), encoding="utf-8")))
        except Exception: ln = None
        others = sorted(lines_used.get(ln, set()) - {cid}) if ln else []
        if others: e.append(f"same canon line (canon.txt:{ln}) as {', '.join(others)}: one card per subject")
        total_e += len(e)
        status = "OK " if not e else "ERR"
        print(f"{status} {f}" + ("" if not (e or w) else ""))
        for x in e: print(f"     error: {x}")
        for x in w: print(f"     warn:  {x}")
    print(f"\n{len(files)} cards checked, {total_e} errors")
    sys.exit(1 if total_e else 0)


if __name__ == "__main__":
    main()
