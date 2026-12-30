#!/usr/bin/env python3
"""The coordinator's four steps for a card batch staged in content/v2/ (run from the repo root).

  python3 tools/batch.py written <batch>   commit the cards exactly as written, BEFORE anyone repairs them (the audit trail starts here)
  python3 tools/batch.py stage   <batch>   commit its drafted cards, pictures and notes, so Codex can see them
  python3 tools/batch.py collect <batch>   copy Codex's reviews in and print what needs fixing
  python3 tools/batch.py approve <batch>   final checks, then move the batch into the library (git mv; you commit)

Between them: tools/run_codex_review.sh <batch> v2, a second reader (docs/briefs/second_check_brief.txt), a fixer
(docs/briefs/fixer_brief.txt). approve refuses a card without both checks. (2026-12-22, from the scripts of 12-21.)
"""
import collections, glob, json, os, re, shutil, subprocess as s, sys

if len(sys.argv) != 3 or sys.argv[1] not in ("written", "stage", "collect", "approve"): sys.exit(__doc__)
step, b = sys.argv[1:]
batch = json.load(open(f"content/assignments/{b}.json"))
ids = [c["id"] for c in batch["cards"]]
deepen = batch.get("mode") == "deepen"   # its cards replace the short ones already in the library
have = [i for i in ids if os.path.exists(f"content/v2/cards/{i}.json")]


def files(i):
    return [p for d in ("cards", "research", "reviews", "second-checks", "assets")
            for p in glob.glob(f"content/v2/{d}/{i}.*") + glob.glob(f"content/v2/{d}/{i}-*")]


def kept_as_written(i):
    log = s.run(["git", "log", "--format=%s", "--", f"content/v2/cards/{i}.json"], capture_output=True, text=True).stdout.splitlines()
    if any(l.startswith(b + ":") and ("written" in l or "drafted" in l) for l in log): return True
    # Or any commit made before the second reader's file existed (2026-12-28: approving one batch had committed another's drafts).
    seen = f"content/v2/second-checks/{i}.json"
    when = s.run(["git", "log", "--format=%ct", "--", f"content/v2/cards/{i}.json"], capture_output=True, text=True).stdout.split()
    return bool(when) and os.path.exists(seen) and int(when[-1]) < os.path.getmtime(seen)


def add_all(cards):   # this batch's files only, deleted ones too: another batch may be half written
    for i in cards:
        for path in [f"content/v2/*/{i}.*", f"content/v2/*/{i}-*"]:
            if s.run(["git", "ls-files", "-co", "--", f":(glob){path}"], capture_output=True, text=True).stdout.strip():
                s.run(["git", "add", "-A", "--", f":(glob){path}"], check=True)


if step == "written":
    new = [i for i in have if not kept_as_written(i)]
    late = [i for i in new if os.path.exists(f"content/v2/second-checks/{i}.json")]
    if late: print("already read by a second reader, so perhaps repaired:", late)
    f = [p for i in new for p in files(i)]
    if not f: sys.exit("nothing new: every written card is kept already")
    s.run(["git", "add", "--"] + f, check=True)
    s.run(["git", "commit", "-qm", f"{b}: {len(new)} cards as written\n\nCo-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>", "--"] + f, check=True)
    print(b, "kept as written:", " ".join(new), "| not written yet:", [i for i in ids if i not in have])

elif step == "stage":
    lost = [i for i in have if not kept_as_written(i)]
    if lost: sys.exit(f"NOT STAGED: no commit of the first version of {' '.join(lost)}. Run `batch.py written {b}` before repairs next time; now, run it and say in the notes that the first version wasn't kept.")
    # Every card read by a second reader, and its findings answered in the research note since (2026-12-28: a batch was
    # staged while one group was still with its reader).
    unread, open_ = [], []
    for i in have:
        seen, note = f"content/v2/second-checks/{i}.json", f"content/v2/research/{i}.md"
        if not os.path.exists(seen): unread.append(i)
        elif json.load(open(seen)).get("findings") and not (os.path.exists(note) and os.path.getmtime(note) > os.path.getmtime(seen)): open_.append(i)
    if unread or open_: sys.exit(f"NOT STAGED: no second reading: {unread}; findings not answered yet: {open_}")
    add_all(have)
    changed = s.run(["git", "diff", "--cached", "--name-only", "--no-renames"], capture_output=True, text=True).stdout.splitlines()
    f = [p for p in changed if any(re.search(rf"{i}(?!\d)", p) for i in have)]   # MD0002 is not MD000200
    if not f: sys.exit(f"{b}: already staged, nothing new")
    s.run(["git", "commit", "-qm", f"{b}: {len(have)} cards staged for Codex check\n\nCo-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>", "--"] + f, check=True)
    print(b, len(have), "cards,", len(f), "files; not written:", [i for i in ids if i not in have])

elif step == "collect":
    total, fix, none = collections.Counter(), [], []
    os.makedirs("content/v2/reviews", exist_ok=True)
    for i in have:
        p = f"../MicroDoc-codex/content/v2/reviews/{i}.json"
        mine = f"content/v2/reviews/{i}.json"           # a later run may have cleaned Codex's folder already
        if os.path.exists(p): shutil.copy(p, mine)
        if not os.path.exists(mine): none.append(i); continue
        r = json.load(open(mine))
        im, dr = r.get("image_check") or {}, r.get("drawing_check") or {}
        found = [f for f in r.get("findings", []) if f.get("verdict") != "supported"]
        total.update(f.get("severity") for f in found)
        bad = [k for k, v in (("image identity", im.get("identity_ok")), ("licence", im.get("license_ok")),
                              ("drawing safe", dr.get("safe")), ("drawing fits", dr.get("fits"))) if v is False]
        if found or bad or r["result"] != "pass":
            fix.append(i); print(i, r["result"], dict(collections.Counter(f.get("severity") for f in found)), bad or "")
        for f in found:
            if f.get("severity") == "factual": print("   F:", str(f.get("claim"))[:120], ">>", str(f.get("note"))[:220])
    print(b, "to fix:", len(fix), " ".join(fix), "| totals", dict(total), "| no review:", none)

else:
    def die(m): sys.exit("NOT APPROVED: " + m)
    for i in have:
        for d in ("reviews", "second-checks"):
            if not os.path.exists(f"content/v2/{d}/{i}.json"): die(f"{i} has no {d}")
    v = s.run(["python3", "tools/validate_cards.py", "content/v2/cards"], capture_output=True, text=True).stdout
    err, card = [], ""
    for l in v.splitlines():
        if l[:3] in ("OK ", "ERR"): card = l.split()[1][:8]
        elif "error:" in l and card in have: err.append(card + l)   # before anything moves (2026-12-28: a page one word too long was moved, then committed)
    if err: print("\n".join(err[:10])); die("the validator found errors in content/v2/cards; nothing was moved")
    q = s.run(["python3", "tools/check_quotes.py", "content/v2/cards", *have, "--no-fetch"], capture_output=True, text=True).stdout
    rows = [l.split() for l in q.splitlines() if l.startswith("MD") and len(l.split()) > 3]
    if len(rows) != len(have): die("the quote check didn't cover every card")
    if any(r[2] != "0" for r in rows): die("quotes not found: " + ", ".join(r[0] for r in rows if r[2] != "0"))
    print("quotes:", sum(int(r[1]) for r in rows), "found; unavailable:", sum(int(r[3]) for r in rows))
    lib = {os.path.basename(p)[:-5] for p in glob.glob("content/cards/*.json")} | set(have)
    for i in have:
        p = f"content/v2/cards/{i}.json"; d = json.load(open(p))
        for r in list(d.get("related") or []):
            if r["id"] not in lib: d["related"].remove(r); print("dropped a related link to a card not in the library:", i, "->", r["id"])
        d["status"] = "approved"; open(p, "w").write(json.dumps(d, ensure_ascii=False, indent=2) + "\n")
    os.makedirs("content/second-checks", exist_ok=True)
    add_all(have)
    for i in have:
        for p in files(i):
            t = p.replace("content/v2/", "content/")
            if os.path.exists(t) and not deepen: die("already exists: " + t)
            if os.path.exists(t) and "/research/" in t:   # the older note stays, the new one goes under it
                open(t, "a").write(f"\n\n## Deepened ({b})\n\n" + open(p).read())
                s.run(["git", "rm", "-qf", p], check=True); s.run(["git", "add", t], check=True)
            else: s.run(["git", "mv", "-f", p, t], check=True)
        if deepen:
            text = open(f"content/cards/{i}.json").read()
            old = [p for p in glob.glob(f"content/assets/{i}.*") + glob.glob(f"content/assets/{i}-*") if os.path.basename(p) not in text]
            if old: print("no longer used by the card, left in place:", *old)
    v = s.run(["python3", "tools/validate_cards.py", "content/cards"], capture_output=True, text=True).stdout
    err = [l for l in v.splitlines() if "error:" in l]
    if err: print("\n".join(err[:10])); die("the validator found errors (moved, not committed)")
    n = collections.Counter(f["severity"] for i in have for f in json.load(open(f"content/second-checks/{i}.json"))["findings"])
    print("second reader found:", dict(n)); print("ready to commit:", b, len(have), "cards; library", len(glob.glob("content/cards/*.json")))
