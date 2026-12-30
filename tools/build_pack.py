#!/usr/bin/env python3
"""Build a .microdoc expansion pack from approved cards.

  python3 tools/build_pack.py --title "Batch 2" --cards MD000028-MD000077 [--version 1] [--out packs/published]
  python3 tools/build_pack.py --title "Everything" --all

A .microdoc file is a ZIP (stored, not compressed: images are already compressed)
containing:
  manifest.json   schema, pack_id (UUID, stable per title), pack_version, title, created_at,
                  producer, counts, and SHA-256 + byte length of every other file
  cards.json      the cards (reader fields only; evidence stays in the repo)
  assets/<file>   one image per card (SVG diagrams rasterised to PNG masks)

Only status 'approved' or 'reference' cards are packed; the validator must pass.
The same pack (same id + version) always has the same content; re-importing it is a no-op.
"""
import argparse, datetime, hashlib, json, os, subprocess, sys, uuid, zipfile
from concurrent.futures import ThreadPoolExecutor

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CARDS, ASSETS = os.path.join(ROOT, "content/cards"), os.path.join(ROOT, "content/assets")
KEEP = ("id", "subject", "kind", "category", "date", "headline", "body", "closing", "spoiler",
        "evidence_label", "sources", "experience", "image", "drawing")
V2 = ("turn", "story", "meaning", "related", "format", "links", "constellations")   # deep-card fields (docs/FORMAT_V2.md); packed only when present
SCHEMA = "microdoc-pack-1"
NAMESPACE = uuid.UUID("6f1c6a52-2d0e-4c5b-9a7e-6d1f3b0c8e21")   # pack_id = uuid5(NAMESPACE, title)


# Drawings become PNG masks once: each is kept in .drawing-cache under a hash of the SVG and
# of the converter, so an unchanged drawing is never drawn again and a changed one always is.
DRAWN = os.path.join(ROOT, ".drawing-cache")
CONVERTER = os.path.join(ROOT, "tools/svg2png.swift")


def digest(*parts):
    return hashlib.sha256(b"".join(parts)).hexdigest()[:32]


def png_path(svg):
    return os.path.join(DRAWN, digest(open(CONVERTER, "rb").read(), open(svg, "rb").read()) + ".png")


def draw_all(svgs):
    """Convert every SVG not converted yet, a few at a time, with the converter compiled once."""
    os.makedirs(DRAWN, exist_ok=True)
    todo = {out: svg for svg in svgs if not os.path.isfile(out := png_path(svg))}
    if not todo: return
    tool = os.path.join(DRAWN, "svg2png-" + digest(open(CONVERTER, "rb").read()))
    if not os.path.isfile(tool):
        subprocess.run(["swiftc", "-O", CONVERTER, "-o", tool + ".new"], check=True, capture_output=True)
        os.replace(tool + ".new", tool)
    def draw(item):
        out, svg = item
        subprocess.run([tool, svg, out + ".new"], check=True, capture_output=True)
        os.replace(out + ".new", out)      # never leaves a half-written picture behind
    with ThreadPoolExecutor(4) as pool: list(pool.map(draw, todo.items()))
    print(f"drew {len(todo)} drawings")


def id_range(spec):
    a, b = spec.split("-")
    w = len(a) - 2
    return {f"MD{n:0{w}d}" for n in range(int(a[2:]), int(b[2:]) + 1)}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--title", required=True)
    ap.add_argument("--id-title", help="derive pack_id from this older title (keeps a renamed pack the same pack)")
    ap.add_argument("--cards", help="ID range like MD000028-MD000077 (comma-separate several)")
    ap.add_argument("--all", action="store_true")
    ap.add_argument("--version", type=int, default=1)
    ap.add_argument("--drafts", help="TEST BUILDS ONLY: a cards dir (e.g. content/v2/cards) whose cards replace or add to the "
                                     "library even if not yet approved; its assets dir is searched first")
    ap.add_argument("--out", default=os.path.join(ROOT, "packs/published"))
    a = ap.parse_args()

    if subprocess.run([sys.executable, "-I", os.path.join(ROOT, "tools/validate_cards.py"), CARDS, "--status", "approved,reference", "--no-quotes"],
                      capture_output=True).returncode != 0:
        sys.exit("validator reports errors; fix them first")
    wanted = None
    if a.cards:
        wanted = set().union(*(id_range(s) for s in a.cards.split(",")))
    cards, files = [], {}
    reg_path = os.path.join(ROOT, "content/registry/published.json")
    registry = json.load(open(reg_path)) if os.path.isfile(reg_path) else {}
    entries = [(CARDS, f) for f in sorted(os.listdir(CARDS)) if f.endswith(".json")]
    draft_dir = os.path.abspath(a.drafts) if a.drafts else None
    if draft_dir:
        drafts = [f for f in sorted(os.listdir(draft_dir)) if f.endswith(".json")]
        entries = [e for e in entries if e[1] not in drafts] + [(draft_dir, f) for f in drafts]
        print(f"TEST BUILD: {len(drafts)} draft cards from {os.path.relpath(draft_dir, ROOT)}")
    def drawn(svg): return open(png_path(svg), "rb").read()
    svgs = set()
    for cdir, f in entries:
        c = json.load(open(os.path.join(cdir, f), encoding="utf-8"))
        if wanted is not None and c["id"] not in wanted: continue
        for pic in [c.get("image"), c.get("drawing")] + [b.get("picture") for b in c.get("story") or []]:
            name = (pic or {}).get("file") or ""
            for d in (os.path.join(os.path.dirname(cdir), "assets"), ASSETS):
                if name.endswith(".svg") and os.path.isfile(os.path.join(d, name)):
                    svgs.add(os.path.join(d, name)); break
    draw_all(svgs)
    for cdir, f in entries:
        is_draft = cdir == draft_dir
        adir = os.path.join(os.path.dirname(cdir), "assets")
        def asset(name, adir=adir):
            p1 = os.path.join(adir, name)
            return p1 if os.path.isfile(p1) else os.path.join(ASSETS, name)
        c = json.load(open(os.path.join(cdir, f), encoding="utf-8"))
        if wanted is not None and c["id"] not in wanted: continue
        if not a.all and wanted is None: continue
        if c.get("status") not in ("approved", "reference") and not is_draft:
            print(f"skip {c['id']} (status {c.get('status')})"); continue
        card = {k: c.get(k) for k in KEEP}
        img = dict(card["image"] or {})
        src = img.get("file")
        if src and img.get("status") in ("obtained", "diagram"):
            if src.endswith(".svg"):
                png = src[:-4] + ".png"
                files[f"assets/{png}"] = drawn(asset(src))
                img["file"] = png
            else:
                files[f"assets/{src}"] = open(asset(src), "rb").read()
        card["image"] = {k: img.get(k) for k in ("status", "file", "render", "description", "credit", "license")}
        if img.get("link"): card["image"]["link"] = img["link"]      # linked images (packed only when present)
        dr = c.get("drawing")
        if dr and dr.get("file", "").endswith(".svg") and os.path.isfile(asset(dr["file"])):
            png = dr["file"][:-4] + ".png"
            files[f"assets/{png}"] = drawn(asset(dr["file"]))
            card["drawing"] = {"file": png, "description": dr.get("description")}
        else:
            card["drawing"] = None
        for k in V2:
            if c.get(k) is not None: card[k] = c[k]
        if card.get("story"):
            beats = []
            for b in card["story"]:
                b = {"label": b["label"], "text": b["text"], **({"picture": dict(b["picture"])} if b.get("picture") else {})}
                pic = b.get("picture")
                if pic:
                    pf = pic["file"]
                    if pf.endswith(".svg"):
                        png = pf[:-4] + ".png"
                        files[f"assets/{png}"] = drawn(asset(pf))
                        pf = png
                    else:
                        files[f"assets/{pf}"] = open(asset(pf), "rb").read()
                    b["picture"] = {"kind": pic.get("kind", "image"), "file": pf, "description": pic.get("description"),
                                    "credit": pic.get("credit"), "license": pic.get("license")}
                beats.append(b)
            card["story"] = beats
        card["sources"] = [{"title": s.get("title"), "url": s["url"]} for s in (c.get("sources") or [])]
        # Registry: a card whose packed content changed since it was last published
        # gets revision + 1 (written back to the card file), so importers see an
        # explicit revision rather than a conflict. Same content keeps its revision.
        body = {k: v for k, v in card.items() if k != "revision"}
        h = hashlib.sha256(json.dumps(body, sort_keys=True, ensure_ascii=False).encode()).hexdigest()
        prev = registry.get(c["id"])
        rev = c.get("revision", 1)
        if prev and prev["hash"] != h:
            rev = max(rev, prev["revision"] + 1)
        elif prev:
            rev = prev["revision"]
        if rev != c.get("revision", 1):
            c["revision"] = rev
            json.dump(c, open(os.path.join(cdir, f), "w", encoding="utf-8"), indent=2, ensure_ascii=False)
        registry[c["id"]] = {"hash": h, "revision": rev}
        card["revision"] = rev
        cards.append(card)
    if not cards:
        sys.exit("no approved cards selected")
    files["cards.json"] = json.dumps({"cards": cards}, ensure_ascii=False, indent=1).encode("utf-8")
    manifest = {
        "schema": SCHEMA,
        "pack_id": str(uuid.uuid5(NAMESPACE, a.id_title or a.title)),
        "pack_version": a.version,
        "title": a.title,
        "created_at": datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0).isoformat(),
        "producer": "microdoc tools/build_pack.py",
        "counts": {"cards": len(cards), "assets": sum(1 for k in files if k.startswith("assets/"))},
        "files": {k: {"sha256": hashlib.sha256(v).hexdigest(), "bytes": len(v)} for k, v in sorted(files.items())},
    }
    os.makedirs(a.out, exist_ok=True)
    slug = "".join(ch if ch.isalnum() else "-" for ch in a.title.lower()).strip("-")
    out = os.path.join(a.out, f"{slug}-v{a.version}.microdoc")
    with zipfile.ZipFile(out, "w", compression=zipfile.ZIP_STORED) as z:
        z.writestr("manifest.json", json.dumps(manifest, indent=1))
        for k, v in sorted(files.items()):
            z.writestr(k, v)
    os.makedirs(os.path.dirname(reg_path), exist_ok=True)
    json.dump(registry, open(reg_path, "w"), indent=1, sort_keys=True)
    print(f"{out}: {len(cards)} cards, {manifest['counts']['assets']} assets, {os.path.getsize(out)//1024} KB, pack_id {manifest['pack_id']}")


if __name__ == "__main__":
    main()
