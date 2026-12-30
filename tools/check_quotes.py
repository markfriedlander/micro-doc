#!/usr/bin/env python3
"""Check every source quote against the page it cites. No model involved.

  python3 tools/check_quotes.py content/v2/cards [ID ...]       # all cards, or just these
  python3 tools/check_quotes.py content/v2/cards --no-fetch     # only use pages already cached

Pages come from .page-cache/ (tools/fetch.py fills it whenever a page is printed with "-"),
else they are fetched politely through tools/fetch.py. HTML is reduced to text; PDFs go
through pdftotext, and a scan without text is read by tools/ocr_pdf.swift. Matching ignores case, curly vs straight quotes, dash styles, soft hyphens
and the spacing differences text extractors introduce; "…" or "..." in a quote means an
elision, so each part must appear in order.

Per card it prints: quotes found / not found / page unavailable, plus how much of the card
rests on one page (single-page reliance). Exit 1 if any quote is not found.
"""
import functools, html, json, os, re, subprocess, sys, tempfile
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fetch as F

def scanned_text(pdf, saved):
    """The text of a PDF whose pages are pictures, read by the Mac (tools/ocr_pdf.swift), kept beside the page."""
    if not os.path.exists(saved):
        r = subprocess.run(["swift", os.path.join(os.path.dirname(os.path.abspath(__file__)), "ocr_pdf.swift"), pdf],
                           capture_output=True, text=True)
        if r.returncode or not r.stdout.strip(): return ""      # still unreadable: its quotes count as not found
        open(saved, "w").write(r.stdout)
    return open(saved).read()

@functools.lru_cache(maxsize=64)   # each page is read (or refused) once per run
def page_text(url, allow_fetch=True):
    p = F.cache_path(url)
    if not os.path.exists(p):
        if not allow_fetch: return None
        os.makedirs(F.CACHE, exist_ok=True)
        if F.fetch(url, p) != 0: return None
    data = open(p, "rb").read()
    if data[:5] == b"%PDF-":
        with tempfile.NamedTemporaryFile(suffix=".pdf") as t:
            t.write(data); t.flush()
            r = subprocess.run(["pdftotext", "-q", "-enc", "UTF-8", t.name, "-"], capture_output=True)
            text = r.stdout.decode("utf-8", "replace")
            return text if text.strip() else scanned_text(t.name, p + ".ocr.txt")
    s = data.decode("utf-8", "replace")
    if s.lstrip()[:1] in ("{", "["):   # a JSON record: add a copy with its \\u2013-style escapes undone
        try: s += " " + json.dumps(json.loads(s), ensure_ascii=False)
        except ValueError: pass
    # YouTube keeps a video's title and description inside a script
    yt = [json.loads(m) for m in re.findall(r'"shortDescription":("(?:[^"\\]|\\.)*")', s)] if "youtube.com/" in url else []
    s = re.sub(r"(?is)<(script|style|noscript)\b.*?</\1>", " ", s)
    s = re.sub(r"(?s)<!--.*?-->", " ", s)
    s = re.sub(r"(?i)(?<=[\w-])</?(i|em)(\s[^>]*)?>(?=\w)", "", s)   # inside a word: tap-<i>tapping</i>
    s = re.sub(r"<[^>]+>", " ", s)
    s = html.unescape(html.unescape(s)) + " " + " ".join(yt)
    # A "prove you're human" page is not the article: the page would not open (2026-12-27, PMC).
    if len(s.split()) < 120 and re.search(r"(?i)checking your browser|captcha|are you a robot|verify you are (a )?human|just a moment", s): return None
    return s

@functools.lru_cache(maxsize=64)   # a page is normalised once, not once per quote
def norm(s):
    s = s.replace("­", "").replace("​", "")
    s = re.sub(r"[‘’‚‛′`´]", "'", s)
    s = re.sub(r"[“”„‟″«»]", '"', s)
    s = re.sub(r"[‐-―−]", "-", s)
    s = s.replace(" ", " ").lower()
    s = re.sub(r"\s+", " ", s)
    s = re.sub(r"\s+([,.;:!?)\]'\"])", r"\1", s)      # extractor spacing before punctuation
    s = re.sub(r"([(\['\"])\s+", r"\1", s)
    s = re.sub(r"(\w)-\s(\w)", r"\1\2", s)              # hyphenated line breaks in PDFs
    return s.strip()

def found(quote, text):
    q = norm(quote).strip('"\'')
    parts = [x.strip(" .,") for x in re.split(r"\s*(?:…|\.\.\.)\s*", q) if x.strip(" .,")]
    t, pos = norm(text), 0
    for part in parts:
        i = t.find(part, pos)
        if i < 0:
            i = t.find(part.replace("-", ""), pos) if "-" in part else -1
        if i < 0: return False
        pos = i + len(part)
    return True

def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    allow = "--no-fetch" not in sys.argv
    folder, only = args[0], set(a for x in args[1:] for a in x.split())   # "MD1 MD2" as one argument (zsh) works too
    present = {json.load(open(os.path.join(folder, n)))["id"] for n in os.listdir(folder) if n.endswith(".json")}
    if only - present:   # never report a clean check that checked nothing (2026-12-17 and 2026-12-19)
        sys.exit("check_quotes: no card file for " + ", ".join(sorted(only - present)) + " in " + folder)
    bad = 0; summary = []
    for name in sorted(os.listdir(folder)):
        if not name.endswith(".json"): continue
        c = json.load(open(os.path.join(folder, name)))
        if only and c["id"] not in only: continue
        ok = miss = gone = 0; urls = {}
        for s in c.get("sources") or []:
            q, u = (s.get("quote") or "").strip(), s.get("url") or ""
            if not q or not u: continue
            urls[u] = urls.get(u, 0) + 1
            t = page_text(u, allow)
            if t is None: gone += 1; print(f"  {c['id']} page unavailable: {u}")
            elif found(q, t): ok += 1
            else: miss += 1; print(f"  {c['id']} NOT FOUND on {u}\n      \"{q[:140]}\"")
        n = sum(urls.values()); top = max(urls.values()) if urls else 0
        rel = top / n if n else 0
        summary.append((c["id"], ok, miss, gone, n, rel))
        bad += miss
    print("\nid        found  not-found  unavailable  quotes  most-on-one-page")
    for i, ok, miss, gone, n, rel in summary:
        print(f"{i:9} {ok:5} {miss:10} {gone:12} {n:7}   {rel:.0%}")
    sys.exit(1 if bad else 0)

if __name__ == "__main__":
    main()
