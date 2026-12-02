#!/usr/bin/env python3
"""Fill images recorded as "PENDING IMAGE: <Commons file>" in image.notes, politely.

  python3 tools/fill_pending_images.py [ID ...]

For each card: looks up the Commons file (size, licence, artist, description) through
the API, downloads via tools/fetch.py (one request at a time per host, randomised gaps,
honest backoff), uses Wikimedia's 2000 px rendition when the original is larger (never
upscales), records full provenance, runs image_meta, and clears the note.
Leaves the card untouched (and says so) if anything fails.
"""
import datetime, html, json, os, re, subprocess, sys, urllib.parse

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CARDS, ASSETS = os.path.join(ROOT, "content/cards"), os.path.join(ROOT, "content/assets")
FETCH = [sys.executable, "-I", os.path.join(ROOT, "tools/fetch.py")]
SKIP = {"MD000104"}   # owner-facing judgement: weak candidate; the drawing serves this card better
OVERRIDE_DESC = {"MD000150": "Anti-Assad graffiti on a wall in Syria, March 2011 (not the Daraa wall itself)"}


def fetch_json(url):
    r = subprocess.run(FETCH + [url, "-"], capture_output=True)
    if r.returncode != 0:
        raise RuntimeError(r.stderr.decode()[-300:])
    return json.loads(r.stdout)


def strip(s):
    return re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", " ", s or ""))).strip()


def main():
    only = set(sys.argv[1:])
    today = datetime.date.today().isoformat()
    for f in sorted(os.listdir(CARDS)):
        cid = f[:-5]
        if only and cid not in only:
            continue
        p = os.path.join(CARDS, f)
        c = json.load(open(p, encoding="utf-8"))
        img = c.get("image") or {}
        note = img.get("notes") or ""
        if not note.startswith("PENDING IMAGE") or cid in SKIP:
            continue
        cands = re.findall(r"['`\"]((?:File:)?[^'`\"]+?\.(?:jpe?g|png|JPE?G|PNG))['`\"]", note) or \
                re.findall(r"File:([^,;()]+?\.(?:jpe?g|png|JPE?G|PNG))", note)
        m = re.match(r"(?:File:)?(.*)", cands[0]) if cands else None
        if not m:
            print(f"{cid}: no file name found in note; skipped"); continue
        name = m.group(1).strip().strip("`'\" ").replace("_", " ")
        api = ("https://commons.wikimedia.org/w/api.php?action=query&format=json&prop=imageinfo"
               "&iiprop=url|size|extmetadata&iiurlwidth=2000&titles=" + urllib.parse.quote("File:" + name))
        try:
            page = next(iter(fetch_json(api)["query"]["pages"].values()))
            ii = page["imageinfo"][0]
        except Exception as e:
            print(f"{cid}: lookup failed for {name!r}: {e}"); continue
        meta = ii.get("extmetadata", {})
        w, h = ii["width"], ii["height"]
        big = max(w, h) > 2400
        url = ii.get("thumburl") if big and ii.get("thumburl") else ii["url"]
        if big and not ii.get("thumburl"):
            print(f"{cid}: no 2000px rendition offered; will downscale locally")
        ext = ".png" if name.lower().endswith(".png") else ".jpg"
        out = os.path.join(ASSETS, cid + ext)
        if subprocess.run(FETCH + [url, out]).returncode != 0:
            print(f"{cid}: download failed; card left unchanged"); continue
        if max(w, h) > 2400:
            subprocess.run(["sips", "-Z", "2000", out], capture_output=True)
        for old in (cid + ".jpg", cid + ".png", cid + ".jpeg"):
            if old != cid + ext and os.path.exists(os.path.join(ASSETS, old)):
                os.remove(os.path.join(ASSETS, old))
        lic = strip(meta.get("LicenseShortName", {}).get("value")) or "See file page"
        artist = strip(meta.get("Artist", {}).get("value")) or "Unknown (see file page)"
        desc = OVERRIDE_DESC.get(cid) or strip(meta.get("ImageDescription", {}).get("value"))[:200] or name
        low = lic.lower()
        restr = None if ("public domain" in low or "cc0" in low or "pd" == low) else (
            "Attribution required if redistributed" + ("; share-alike" if "sa" in low else "") if "cc" in low
            else "See file page; private personal use")
        img.update({
            "status": "obtained", "file": cid + ext, "render": "original", "description": desc,
            "creator": artist, "source_page": ii.get("descriptionurl"), "file_url": ii["url"],
            "license": lic, "credit": f"{artist} / Wikimedia Commons", "accessed": today,
            "modifications": (f"Wikimedia 2000 px rendition of the {w}x{h} original; no crop" if big
                              else f"Original {w}x{h}, unmodified"),
            "restrictions": restr, "notes": None})
        c["image"] = img
        json.dump(c, open(p, "w", encoding="utf-8"), indent=2, ensure_ascii=False)
        subprocess.run([sys.executable, "-I", os.path.join(ROOT, "tools/image_meta.py"), CARDS, cid])
        print(f"{cid}: filled from {name} ({w}x{h}, {lic})")


if __name__ == "__main__":
    main()
