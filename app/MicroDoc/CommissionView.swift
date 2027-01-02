//  CommissionView.swift — "Commission a pack…": copies a self-contained prompt the
//  owner can paste into any capable agent (Claude, ChatGPT/Codex) that can run code
//  and make files. The agent returns a .microdoc pack; the importer protects the rest.

import SwiftUI
import UIKit

// ==== LEGO START: 18 Commission a Pack (Prompt Builder, Sheet) ====

enum CommissionPrompt {
    /// How every drawing is made, whichever way the cards come.
    private static let lineArt = """
        - Style: black line art with generous empty space, simple enough to read at a glance and carefully built from real shapes: <svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 200 150' fill='none' stroke='currentColor' stroke-width='1.5' stroke-linecap='round' stroke-linejoin='round'>. Fill only small accents (fill='currentColor'). Every card's drawing carries one short UPPERCASE caption near the bottom, one to four words that add something to the picture ("ONLY ONE LOOKED", "NINE WORDS"), not the subject's name: <text x='100' y='142' text-anchor='middle' font-size='7.5' letter-spacing='2' fill='currentColor' stroke='none'>.
        - Size, the same for every drawing: always that 200 × 150 frame. The drawing itself sits in the middle of x 15 to 185 and y 15 to 120, usually about 150 wide or 90 tall, so that one drawing isn't tiny beside the next. Nothing but the caption goes below y 125. Main lines are 1.5 wide, finer detail 1.
        - Use only path, line, polyline, polygon, circle, ellipse, rect, text and g. No styles, colours, gradients, images, clips or definitions.
        """

    /// A free block of 100 IDs in the commissioned range (MD500000–MD999999), avoiding
    /// anything installed. Studio cards use MD000001+, so the ranges never meet.
    static func reserveBlock(avoiding ids: Set<String>) -> Int {
        for _ in 0..<200 {
            let start = 500_000 + Int.random(in: 0..<4_999) * 100
            if !(start..<(start + 100)).contains(where: { ids.contains(String(format: "MD%06d", $0)) }) { return start }
        }
        return 500_000
    }

    static func build(topic: String, count: Int, cards: [Card], idStart: Int, packID: UUID, today: String, direct: Direct? = nil) -> String {
        let examples = ["MD000009", "MD0004"].compactMap { id in cards.first { $0.id == id } }
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let exampleJSON = examples.compactMap { try? String(data: enc.encode($0), encoding: .utf8) }.joined(separator: ",\n")
        let existing = Dictionary(grouping: cards, by: \.category)
            .sorted { $0.key < $1.key }
            .map { "\($0.key): " + $0.value.map { "\($0.subject.title) [\($0.id)]" }.sorted().joined(separator: "; ") }
            .joined(separator: "\n")
        // Constellations already in the library, merged across packs (a pack can join one by naming it).
        var groups: [String: (name: String, titles: [String])] = [:]
        for c in cards { for k in c.constellations ?? [] {
            var g = groups[k.id] ?? (k.name, [])
            g.titles.append(k.hub == true ? "\(c.subject.title) (hub)" : c.subject.title)
            groups[k.id] = g
        } }
        let constellations = groups.isEmpty ? "(none yet)" : groups.sorted { $0.value.name < $1.value.name }
            .map { "- \($0.value.name) — id \"\($0.key)\": " + $0.value.titles.joined(separator: "; ") }
            .joined(separator: "\n")
        let first = String(format: "MD%06d", idStart), last = String(format: "MD%06d", idStart + count - 1)
        // Asked directly, an AI can only answer in words: MicroDoc draws and packs what it describes.
        let asked = direct.map { d in d.ids.count == count ? "\(count) cards" : "\(d.ids.count) cards of a pack of \(count)" } ?? "\(count) cards"
        let handOver = direct == nil
            ? "Please research, write, fact-check and package \(count) cards, and give me back ONE downloadable file named `\(slug(topic))-v1.microdoc`. You need web access and the ability to run Python and create files. If you don't have both, tell me instead of guessing."
            : "Please research, write and fact-check \(asked), using web search, and answer with the cards themselves as section 6 describes. My app reads your answer directly and builds the pack; nobody will reply to a question, so decide for yourself."
        let whole = """
        # Commission: a MicroDoc pack of \(count) cards on "\(topic)"

        You are writing for MicroDoc, my private iPhone reading app: beautiful, accurate cards that make me more well read and help me remember what I read. Think of the best page of a great bathroom book, written by someone who actually read the sources. Each subject is a "deep card": a cover I can read in a moment, then a short illustrated story I swipe through when I'm curious. \(handOver)

        ## 1. The card (a cover, then a story)
        - format: 2
        - headline: the cover's first beat, a plain concrete statement or scene, ≤ 60 characters.
        - turn: optional, ≤ 70 characters: the twist or the question the card answers, shown on its own page after the cover (so it must read well alone). Its answer must be the card's main point.
        - body: the cover gist, 25–50 words, complete on its own: the one thing worth knowing if I read nothing else. Name the real subject. *Italics* for titles only.
        - story: 0–8 beats in order, as many as the subject honestly holds (one per distinct idea: two for some, eight for others; never pad toward a number; in a good pack the cards differ in length, and a pack where every card has the same number of beats is wrong), each {"label": "1–3 words", "text": "30–70 words in 1–3 short paragraphs separated by a blank line"}. One idea per beat, told in order like a film, with one concrete instance per claim; name the source in the sentence when it adds trust ("The British Museum says…"). Cut charming asides that aren't the point.
        - meaning: optional last page, ≤ 45 words: what it adds up to (interpretation framed as interpretation).
        - closing: one line, ≤ 90 characters, no asterisks, shown alone on the last page. Prefer a why or how question to turn over; for a work, "Start with: …" is fine.
        - Voice: vivid, compact, specific. Never an encyclopedia summary or trivia. Keep fact and interpretation separate. No hype words (iconic, legendary, masterpiece), no exclamation marks.
        - kind: one of work, idea, discovery, place, person, moment, practice, story, myth, origin. "story" is only for retelling the plot of a classic work of literature (and then spoiler: true); events are "moment".
        - category: exactly one of Music, Film, Television, Literature, Art, Architecture, Design, Science, Technology, History, Philosophy, Religion, Places, Nature, Society, Living Well, Leadership
        - date: {"display": "1969" | "c. 380 BCE" | "1936–39", "start": <integer year, negative for BCE>}, or null when no date is meaningful.
        - No spoilers for film or TV. Disputed science is labelled in the prose. Practice cards (usable advice) need evidence_label set to one of well_supported, mixed, contested, failed_replication, philosophy_not_science or anecdotal; otherwise null.
        - Vary the kinds and angles across the pack. No two cards should make the same point. Where cards in the pack are related, list each other in "related": [{"id", "why"}] and you may link in text as [Name](MD5xxxxx). "related" may also name a subject already in my library by its id in section 2 (e.g. a new spaceflight card naming the Moon landing). The app connects related subjects both ways, so you never need to change my existing cards.
        - constellations (optional): a constellation is a named set of subjects that light each other up, like Apollo 11 or Jazz. If a card belongs to one already in my library (section 2), add {"id": "<its id>", "name": "<its name>"} exactly as listed. If the whole pack is a themed set that isn't there yet, start one: give every card the same {"id": "<lowercase-slug>", "name": "<Short Name>"}, and mark at most one card "hub": true, the subject the others orbit (only if one truly does). Leave it out when nothing fits; never force it.

        ## 2. Don't duplicate what I already have (hard rule)
        These subjects are already in my library, with their ids in brackets. Do NOT write a card whose main subject is any of them, even with a new angle. Choose other subjects.
        \(existing)

        Constellations already in my library (join one by its id when a card belongs):
        \(constellations)

        ## 3. Truth
        - Research every card. Use at least 2 credible sources from 2 different sites, at least one primary or institutional (museum, agency, the original paper, the author, the official site). Wikipedia may help you find sources but never counts.
        - Every factual claim must be supported by a page you actually loaded. Never invent facts, quotes, URLs or IDs. If you can't verify something, leave it out.
        - After writing all the cards, do a separate fact-check pass as a skeptical reviewer. Re-open the sources, check every claim, and fix or drop anything unsupported.
        - sources: [{"title": "<real page title>", "url": "https://...", "supports": "<the claim in your card this backs>", "quote": "<the exact words on that page that back it, copied character for character; five to fifteen words are enough>"}]. One entry per claim: a page that backs three claims appears three times, each time with its own words from the page; "quoted above" is not a quote, and an entry without one can't be checked. Every factual statement in the headline, turn, body, story, meaning and date needs its own entry. My app opens each page and looks for the quote, so copy it, never retype or tidy it; "…" may mark words you left out. The first source is the one I'll tap to read further, so make it the best page for a curious reader. HTTPS only.
        - experience (optional): [{"type": "apple_music" | "youtube" | "web", "url": "https://...", "label": "Listen to …"}]. Only add a link you confirmed is the exact album, track or clip. For Apple Music, use the iTunes Search API `collectionViewUrl` or `trackViewUrl`.

        ## 4. Images (one per card): keep only what's free, link the rest
        - Keep a copy ONLY of images that are public domain, CC0, CC BY/BY-SA or US-government works (old masters from museum open-access collections, Wikimedia Commons files with such a licence, NASA, the Library of Congress). Download the original file (Wikimedia: https://commons.wikimedia.org/wiki/Special:FilePath/<File_name>), JPG or PNG, ≤ 2400 px on the long edge (downscale if larger). **Never upscale.** Save it as assets/<ID>.jpg or .png.
        - Everything else (album and book covers, film and TV posters, modern photographs): do NOT download it. Link to it instead: "image": {"status": "linked", "file": null, "link": "https://<a stable page showing it: the Apple Music album page, the studio's page, the Wikipedia file page>", "description": "...", "credit": "..."}.
        - A story beat may carry its own picture when seeing it carries that beat's idea (at most two or three per card), same rule: only free images are kept. "picture": {"kind": "image" | "drawing", "file": "<ID>-b<N>.jpg, .png or, for a drawing, .svg", "description", "credit", "license"}. Drawings are SVG line art as below.
        - EVERY card also gets an original drawing, its "drawing" (I read in a drawings mode, and it's the only picture when the image is linked). Write it yourself as an SVG file; my app draws it live, sharp at any size. It should explain the card's central idea (the structure, the moment, the gesture), not decorate, and never pass as a copy of a real work. Save it as assets/<ID>-drawing.svg and add "drawing": {"file": "<ID>-drawing.svg", "description": "<what it shows>"}.
        \(lineArt)
        - For ideas and practices you may also draw an original diagram as the image itself: the same SVG line art, saved as assets/<ID>.svg, with "render": "template" so the app tints it for light and dark mode. Never draw something to stand in for a real work, place or person.
        - image: {"status": "obtained" | "diagram" | "linked" | "missing", "file": "<ID>.jpg", "<ID>.svg" for a diagram, or null, "render": "original" | "template", "description": "...", "credit": "<creator · source>", "license": "<license as stated on the file page>", "link": "<for linked>"}.
        - links (optional): [{"kind": "read" | "watch" | "see", "title": "...", "url": "https://..."}], the 1–3 best places for me to go further (an article, a trailer); not every source you used.

        ## 5. IDs and fields
        Use exactly these IDs, in order: \(first) through \(last). Each card is:
        {"id", "format": 2, "subject": {"title"}, "kind", "category", "date", "headline", "turn", "body", "story", "meaning", "closing", "related", "constellations", "links", "drawing", "spoiler": false (true only for a classic-literature plot card), "evidence_label", "sources", "experience", "image", "revision": 1}

        Examples from my library (match this voice and shape):
        [\(exampleJSON)]

        ## 6. Package it
        Put the cards in `cards.json` as {"cards": [...]} and the images in `assets/`. Then run this script exactly. It writes the manifest with checksums and stores the files uncompressed, which my app requires:

        ```python
        import hashlib, json, os, zipfile, datetime, xml.dom.minidom
        files = {"cards.json": open("cards.json", "rb").read()}
        for f in sorted(os.listdir("assets")):
            files["assets/" + f] = open(os.path.join("assets", f), "rb").read()
            if f.endswith(".svg"): assert xml.dom.minidom.parseString(files["assets/" + f]).documentElement.getAttribute("viewBox"), f"{f}: no viewBox"
        cards = json.loads(files["cards.json"])["cards"]
        for c in cards:
            f = (c.get("image") or {}).get("file")
            assert not f or ("assets/" + f) in files, f"missing image for {c['id']}"
            d = (c.get("drawing") or {}).get("file")
            assert d and ("assets/" + d) in files, f"missing drawing for {c['id']}"
            for b in c.get("story") or []:
                pf = (b.get("picture") or {}).get("file")
                assert not pf or ("assets/" + pf) in files, f"missing story picture for {c['id']}"
        manifest = {"schema": "microdoc-pack-1", "pack_id": "\(packID.uuidString.lowercased())", "pack_version": 1,
                    "title": "\(topic.replacingOccurrences(of: "\"", with: "'"))", "created_at": datetime.datetime.now(datetime.timezone.utc).isoformat(),
                    "producer": "<your model name, for example Claude Opus or GPT>",
                    "counts": {"cards": len(cards), "assets": len(files) - 1},
                    "files": {k: {"sha256": hashlib.sha256(v).hexdigest(), "bytes": len(v)} for k, v in files.items()}}
        with zipfile.ZipFile("\(slug(topic))-v1.microdoc", "w", zipfile.ZIP_STORED) as z:
            z.writestr("manifest.json", json.dumps(manifest, indent=1))
            for k, v in files.items(): z.writestr(k, v)
        print("built", len(cards), "cards")
        ```

        Before you finish, confirm: no card's subject appears in the list in section 2; \(count) cards with IDs \(first)–\(last); every cover body 25–50 words and every beat 30–70 words; every card has its drawing; beat counts vary with the subjects; every factual claim has its source entry with an exact quote; every kept image freely licensed, present and not upscaled, every other image linked; all URLs HTTPS. Then give me the .microdoc file, plus a short honest note on anything you couldn't verify or find.
        """
        guard let d = direct, let four = whole.range(of: "\n## 4. Images"), let five = whole.range(of: "\n## 5. IDs"), let six = whole.range(of: "\n## 6. Package it") else { return whole }
        let ids = d.ids.joined(separator: ", ")
        let middle = whole[five.lowerBound..<six.lowerBound]
            .replacingOccurrences(of: "Use exactly these IDs, in order: \(first) through \(last).", with: "Use exactly these IDs, in order: \(ids).")
        return whole[..<four.lowerBound] + """

        ## 4. Pictures: one drawing per card, described as SVG
        - EVERY card gets an original drawing: "drawing": {"svg": "<svg ...>...</svg>", "description": "<what it shows>"}. It should explain the card's central idea (the structure, the moment, the gesture), not decorate, and never pass as a copy of a real work.
        \(lineArt) Use single quotes inside the SVG, so it sits safely in JSON.
        - A story beat may carry its own drawing when seeing it carries that beat's idea (at most two per card): "picture": {"kind": "drawing", "svg": "...", "description": "..."}.
        - image: if a real picture of the subject is worth seeing, link to a stable page that shows it: {"status": "linked", "file": null, "link": "https://...", "description": "...", "credit": "..."}. Otherwise {"status": "missing"}. Never give a file name.
        - links (optional): [{"kind": "read" | "watch" | "see", "title": "...", "url": "https://..."}], the 1–3 best places for me to go further.

        """ + middle + """

        ## 6. Your answer
        \(d.written.isEmpty ? "" : "These cards of the pack are written already. Don't repeat their subjects or their points; you may relate to them by id: \(d.written.joined(separator: "; ")).\n")\(d.opened.isEmpty ? "" : "An earlier attempt at this pack was broken off after opening the pages below. Start from them: open again the ones you need, and search only for what they don't cover.\n\(d.opened.map { "- \($0)" }.joined(separator: "\n"))\n\n")Check before you answer: no subject from the list in section 2; every cover body 25–50 words and every beat 30–70 words; beat counts vary with the subjects; every factual claim has its source entry, and every entry its own exact quote copied from a page you opened (none left out because the page was quoted before); all URLs HTTPS.
        Then answer with the \(d.ids.count) cards and nothing else. Put each card on its own, as one valid JSON object between <card> and </card>:

        <card>
        {"id": "\(d.ids.first ?? first)", "format": 2, ...}
        </card>
        """
    }
    /// What changes when the AI is asked directly: which cards this time, and which are there already.
    struct Direct { let ids: [String]; let written: [String]; var opened: [String] = [] }

    private static func plain(_ cards: [[String: Any]]) -> String {
        let unused: Set<String> = ["file", "render", "status", "revision", "format", "accessed", "publisher", "constellations"]
        func trim(_ v: Any) -> Any {
            if let a = v as? [Any] { return a.map(trim) }
            if let d = v as? [String: Any] { return d.filter { !unused.contains($0.key) }.mapValues(trim) }
            return v
        }
        /// One entry per page with all it backs, instead of the address again for every claim.
        func byPage(_ card: [String: Any]) -> [String: Any] {
            guard let sources = card["sources"] as? [[String: Any]] else { return card }
            var order: [String] = [], titles: [String: String] = [:], backs: [String: [[String: Any]]] = [:]
            for s in sources {
                let url = s["url"] as? String ?? ""
                if titles[url] == nil { order.append(url); titles[url] = s["title"] as? String ?? "" }
                let claim = s.filter { ["supports", "quote"].contains($0.key) }
                if !claim.isEmpty { backs[url, default: []].append(claim) }
            }
            var out = card
            out["sources"] = order.map { ["url": $0, "title": titles[$0] ?? "", "backs": backs[$0] ?? []] as [String: Any] }
            return out
        }
        return cards.map(byPage).compactMap { try? JSONSerialization.data(withJSONObject: trim($0), options: [.sortedKeys, .withoutEscapingSlashes]) }
            .compactMap { String(data: $0, encoding: .utf8) }.joined(separator: "\n\n")
    }

    /// The second prompt: a different AI looks for mistakes and sends back a list, never a
    /// rewritten pack (tested 2026-12-27: asked to rewrite, it made every card worse).
    static func secondOpinion(title: String, packID: String, cards: [[String: Any]], quotes: QuoteCheck?) -> String {
        let looked: String
        if let q = quotes, !q.items.isEmpty {
            func list(_ r: [QuoteResult]) -> String {
                q.items.filter { r.contains($0.result) }.map { "- \($0.card) | \($0.supports ?? "") | \($0.url) | \u{201C}\($0.quote)\u{201D}" }.joined(separator: "\n")
            }
            let missing = list([.notOnPage, .noPage]), closed = list([.couldntOpen])
            looked = "It opened the pages and looked for every quote: \(q.count(.found)) of \(q.items.count) are there, word for word. That says nothing about whether a quote really supports its claim: that part is yours."
                + (missing.isEmpty ? "" : "\n\nNOT on their pages (start with these):\n" + missing)
                + (closed.isEmpty ? "" : "\n\nPages that would not open for my app:\n" + closed)
        } else {
            looked = "Nothing. The cards give no quotes, so all the checking is yours."
        }
        let bare = QuoteCheck.wordless(cards)
        let wordless = bare.isEmpty || quotes?.items.isEmpty != false ? "" : "\n\nClaims that name a page but not its words, so my app could not look them up. Open each page and see that it says so:\n"
            + bare.map { "- \($0.card) | \($0.supports) | \($0.url)" }.joined(separator: "\n")
        let lean = QuoteCheck.leaning(cards)
        let leaning = lean.isEmpty ? "" : "\n\nCards that rest wholly or almost wholly on one page. Look harder here: find an independent account of what they say.\n"
            + lean.map { "- \($0.card) | \($0.claims) of \($0.of) claims | \($0.url)" }.joined(separator: "\n")
        return """
        # Find the mistakes in these cards before I read them

        At the end of this message are \(cards.count) short illustrated cards, "\(title)", from my private reading app, as JSON. Everything you need is in this message; there is no file. Another AI wrote them. You are the independent checker: trust nothing they claim, including their sources. I will read these cards as true and may repeat them to people.

        ## What my app already checked
        \(looked)\(wordless)\(leaning)

        ## What I want: a list of corrections, not a new pack
        My app keeps every word you don't object to and puts your corrections in by itself. Nobody looks at them first, so send only what you have proved, and make each one fit so well that I can't tell anything was touched.

        ## How to check
        Take one card at a time and finish it before you start the next.
        1. Go through every factual statement, one by one: headline, turn, body, each story beat, meaning, closing, date, the pictures' descriptions and credits, the links.
        2. Open the page meant to back it and read around the quote. Does it say exactly that, and no more?
        3. Look outside the card's own sources. For every date, number, order of events, "who did it", quotation and cause, find the original document or one independent account. Many mistakes sit where the card agrees with its source and the source is wrong, vague or second-hand.
        4. Ask what the card leaves out that changes the meaning. Is somebody's claim, or the writer's own reading, told as fact? If a living person or a company is criticised, is their side there?
        5. You can't see the pictures. Correct a picture's description or credit only when its source page proves it wrong.

        Report only real problems. A clean card is a good answer; a needless correction does harm. Don't correct style, and don't add caution the sources don't call for. When your list is done, go through it again as if somebody else had written it: is the old text really wrong, does the page prove the new one, and does the whole passage still read well, including words nearby that depended on the old ones? Drop or repair any that fail.

        Each correction replaces the smallest piece of text that makes the card true, in the card's own voice. Say what is true instead of blurring what was false.

        ## Your answer
        Give it as text in ONE code block that I can copy, in exactly this form, with nothing else inside the block:

        {"pack_id": "\(packID)",
         "checked_by": "<your model name>",
         "clean": ["<IDs of cards with nothing to correct>"],
         "corrections": [
          {"card": "MD…",
           "where": "headline | turn | body | meaning | closing | date | story: <label> | image | picture: <label> | drawing | related: <ID> | link | source",
           "old": "<the exact text on the card now, copied character for character, long enough to appear only once there>",
           "new": "<what it should say instead>",
           "kind": "wrong | overstated | left out | detail",
           "why": "<one or two plain sentences: what is true, and how you know>",
           "url": "https://…",
           "quote": "<the exact words on that page that prove it>"}]}

        A correction whose old text or quote can't be found is thrown away. To change a web address, use "link" or "source" with the whole old address and the whole new one; it is changed everywhere on that card.

        After the code block, add a short honest note: what you could not check.

        ## The cards
        \(plain(cards))
        """
    }

    static func slug(_ s: String) -> String {
        let t = s.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }
        return String(t).split(separator: "-").joined(separator: "-").prefix(40).description
    }
}

struct CommissionView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State private var topic = ""
    @State private var count = LastChoice.count.value.flatMap(Int.init) ?? 10
    let started: (String) -> Void        // the pack's own page opens next

    private var ready: Bool { !topic.trimmingCharacters(in: .whitespaces).isEmpty }
    private func done(_ id: String) { LastChoice.count.value = String(count); started(id); dismiss() }

    var body: some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 16) {
            Text("COMMISSION A PACK").smallCaps(p).padding(.top, 24)
            Text("What would you like to learn about?").pageTitle(p)
            TextField("Topic", text: $topic, prompt: Text("Space, jazz, the Renaissance…").foregroundStyle(p.hint), axis: .vertical)
                .accessibilityLabel("Topic")
                .font(Typeface.body).foregroundStyle(p.body)
                .frame(minHeight: 44)
                .padding(.vertical, 4)
                .underline(p)
            Picker("Cards", selection: $count) {
                ForEach([10, 25, 50], id: \.self) { Text("\($0) cards").tag($0) }
            }
            .modifier(Segments()).controlSize(.large)
            VStack(alignment: .leading, spacing: 0) {
                Text("Who should write it?").smallNote(p).accessibilityAddTraits(.isHeader)
                WriterChoice(cards: count, busy: model.busy()) { ai in
                    let id = model.startWriting(topic: topic, count: count)
                    done(id)
                    Task { await model.write(ai, id) }
                } copy: {
                    UIPasteboard.general.string = model.startMaking(topic: topic, count: count)
                    LastChoice.writer.value = LastChoice.other
                    Announce.say("Prompt copied")
                    if let id = model.making.last?.packID { done(id) }
                }
                .resting(!ready)
            }
            .padding(.top, 8)
            HStack {
                Button("Cancel") { dismiss() }.buttonStyle(RoomyButton())
                Spacer()
            }
            .font(Typeface.body).foregroundStyle(p.headline).buttonStyle(.plain)
            .padding(.bottom, 24).frame(minHeight: 44)
        }
        .pageColumn().padding(.horizontal, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(p.background.ignoresSafeArea())
    }
}

// ==== LEGO END: 18 Commission a Pack (Prompt Builder, Sheet) ====

// ==== LEGO START: 30 A Pack's Own Page (Wait, Look Up, Second Opinion, Ready) ====

/// Where a pack stands between asking for it and reading it. It never lists a
/// correction: they are in the cards already, and the record is for the next checker.
struct MakingView: View {
    let packID: String
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State private var pickingFile = false
    @State private var looked = (done: 0, of: 0)
    @State private var working = false
    @State private var arrivedFrom: String?      // who the pasted answer is from
    @State private var note: String?
    @State private var last: PackRecord.Check?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var addingKey = false
    @State private var sending: Sending?
    @Environment(\.openURL) private var openURL

    private var asking: Asking? { model.asking[packID] }
    private var pack: PackInTheMaking? { model.making.first { $0.packID == packID } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let pack {
                        Text(pack.topic.uppercased()).smallCaps(p).accessibilityLabel(pack.topic).padding(.top, 24)
                        words(pack)
                        if [.beingWritten, .lookingUp, .outForChecking].contains(pack.stage), pack.firstID == nil { steps(pack).padding(.top, 14) }
                        if [.writing, .asking].contains(pack.stage), pack.asked == .claude {
                            Text("Using your own key. Anthropic bills it\(pack.stage == .asking ? ", \(AskTimes.cost(cards: pack.count, .claude)) for this" : "").").smallNote(p).padding(.top, 10)
                            if let spent = ClaudeSpent.words { Text(spent).smallNote(p).padding(.top, 4) }
                        }
                        if let note { Text(note).font(Typeface.body).foregroundStyle(p.body).padding(.top, 8) }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .pageColumn().padding(.horizontal, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
            if let pack {
                FitBar { left(pack) } trailing: { right(pack) }
                    .font(Typeface.body).foregroundStyle(p.headline).buttonStyle(.plain)
                    .pageColumn().padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 24)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(p.background.ignoresSafeArea())
        .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.microdocPack]) { result in
            if case .success(let url) = result { dismiss(); model.beginImport(url) }
        }
        .popUp(isPresented: $addingKey) { ClaudeKeyView().environment(\.palette, p) }
        .asksBeforeSending($sending)
        .task(id: pack?.stage) {
            guard pack?.stage == .lookingUp else { return }
            await model.lookUpQuotes(packID) { done, of in Task { @MainActor in looked = (done, of) } }
        }
    }

    /// The newest check in the record, for when the page is opened again later.
    private var lastCheck: PackRecord.Check? {
        model.installedPack(packID).flatMap { PackRecord.load($0.pack.packID)?.checks.last }
    }
    private func credits(_ pack: PackInTheMaking, _ check: PackRecord.Check) -> String {
        let checker = check.checkedBy ?? "a second AI"
        return pack.writtenBy.map { "Written by \($0), checked by \(checker)." } ?? "Checked by \(checker)."
    }
    private var drawings: [String] {
        let ids = Set(model.installedPack(packID)?.pack.cardIDs ?? [])
        return model.cards.filter { ids.contains($0.id) }.sorted { $0.id < $1.id }.compactMap { $0.drawnPicture?.file }
    }

    private func title(_ s: String) -> some View { Text(s).pageTitle(p) }
    private func text(_ s: String) -> some View { Text(s).font(Typeface.body).foregroundStyle(p.body) }

    /// The check as a list that ticks itself off. Each step comes from what the AI sent back.
    private func steps(_ pack: PackInTheMaking, _ a: Asking) -> some View {
        let now = (a.landing ? AskWatch.Step.opening : a.now.step).rawValue
        let cards = "\(pack.count) \(pack.count == 1 ? "card" : "cards")", n = a.now.searches
        return VStack(alignment: .leading, spacing: 14) {
            step(0, now, "Sending \(cards)", "Sent \(cards)")
            step(1, now, "Reading them", "Read them")
            step(2, now, n == 0 ? "Looking things up" : "Looking things up: \(n) so far", n == 0 ? "Looked things up" : "Looked things up \(n) \(n == 1 ? "time" : "times")",
                 detail: a.now.doing ?? a.now.query)
            step(3, now, "Writing its answer", "Wrote its answer")
            step(4, now, a.of > 0 ? "Opening the pages it points to: \(a.done) of \(a.of)" : "Opening the pages it points to", "")
        }
        .padding(.vertical, 8)
    }
    private func step(_ me: Int, _ now: Int, _ doing: String, _ done: String, detail: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: me < now ? "checkmark" : me == now ? "circle.fill" : "circle")
                .font(me < now ? .footnote.weight(.semibold) : .caption2).frame(minWidth: 18)
                .symbolEffect(.pulse, isActive: me == now && !reduceMotion)
            VStack(alignment: .leading, spacing: 3) {
                Text(me < now ? done : doing).font(Typeface.body).fontWeight(me == now ? .semibold : .regular)
                if me == now, let detail { Text(detail).smallNote(p) }
            }
        }
        .foregroundStyle(me == now ? p.headline : me < now ? p.body : p.secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([me < now ? done : doing, me == now ? detail : nil].compactMap { $0 }.joined(separator: ". "))
        .accessibilityValue(me < now ? "Done" : me == now ? "Happening now" : "Still to come")
    }
    private func sofar(_ pack: PackInTheMaking, _ t: Date, writing: Bool = false) -> String {
        let ai = pack.asked ?? .usual
        let usual = AskTimes.perCard(.seconds, ai, writing: writing) == 0 ? "This can take a good while." : "It usually takes \(AskTimes.time(cards: pack.count, ai, writing: writing))."
        guard let from = pack.askedAt else { return usual }
        let m = Int(t.timeIntervalSince(from) / 60)
        return (m < 1 ? "Started just now. " : "\(m) \(m == 1 ? "minute" : "minutes") in. ") + usual
    }

    @ViewBuilder private func words(_ pack: PackInTheMaking) -> some View {
        switch pack.stage {
        case .beingWritten where pack.firstID != nil:
            let kept = Draft(packID).cards.count
            title(pack.trouble == nil ? "Stopped." : "\(pack.asked?.rawValue ?? "The AI") didn\u{2019}t finish.")
            if let t = pack.trouble { text(t == .limit ? "Its limit is reached for now." : t == .cutOff ? "The answer was cut off." : t.words(pack.asked ?? .usual) ?? "") }
            text(kept == 0 ? "No cards are written yet." : "\(kept) of \(pack.count) cards are written and kept. Whoever you ask writes the rest.")
            WriterChoice(cards: max(1, pack.count - kept), busy: model.busy(besides: packID)) { ai in Task { await model.write(ai, packID) } } copy: {
                UIPasteboard.general.string = pack.prompt; LastChoice.writer.value = LastChoice.other
                var m = pack; m.firstID = nil; m.trouble = nil; model.updateMaking(m); Announce.say("Prompt copied")
            }
            .padding(.top, 6)
        case .beingWritten:
            title("Being written.")
            text("The prompt is copied. Paste it into an AI that can search the web and make files.")
            text("When it hands you the file, tap it and choose MicroDoc.")
        case .writing:
            title("\(pack.asked?.rawValue ?? "The AI") is writing your cards.")
            if let m = pack.askedModel ?? pack.writtenBy.map({ AIModel(id: $0, name: $0) }) { Text("With \(m.name).").smallNote(p) }
            writingSteps(pack, asking ?? Asking())
            TimelineView(.periodic(from: .now, by: 20)) { t in
                VStack(alignment: .leading, spacing: 10) {
                    Text(sofar(pack, t.date, writing: true)).smallNote(p)
                    if let a = asking, !a.landing, case let quiet = Int(t.date.timeIntervalSince(a.heard) / 60), quiet >= 3 {
                        text("Nothing new for \(quiet) minutes. \(quiet < 10 ? "It may be thinking hard. Give it up to ten." : "It is probably stuck. Stop it and ask again.")")
                    }
                }
            }
            Text(asking?.carried == true ? "You can read something or lock the \(Device.name). It carries on without you."
                                         : "You can read something meanwhile, but keep MicroDoc open until it\u{2019}s done.").smallNote(p)
        case .lookingUp:
            title("\(pack.count) cards are here.")
            text("Opening their sources and looking for every quotation.")
            ProgressView(value: Double(looked.done), total: Double(max(looked.of, 1))).tint(p.headline)
            Text(looked.of == 0 ? " " : "\(looked.done) of \(looked.of)").smallNote(p)
        case .secondOpinion:
            if let limit = planLimit(pack) {
                title(limit.title); text(limit.words)
            } else {
                title(lastCheck == nil ? "Your \(pack.count) cards are here." : "Ask another AI?")
                if let t = pack.trouble?.words(pack.asked ?? .usual) { text(t) }
                else if lastCheck == nil, let s = arrival(pack) { text(s) }
                Text("A second AI can check them for mistakes. Best is one that didn\u{2019}t write them.").smallNote(p)
            }
            let busy = model.busy(besides: packID)
            if let busy { text(busy) }
            VStack(spacing: 0) {
                ForEach(checkers(pack), id: \.self) { who in
                    Group { switch who {
                    case AI.claude.rawValue where ClaudeAccount.shared.hasKey:
                        ChoiceRow(name: "Ask Claude", what: "\(ModelChoice.shared.model(.claude).name), with your key. \(capital(AskTimes.cost(cards: pack.count, .claude))), \(AskTimes.time(cards: pack.count, .claude)).\(wrote(pack, .claude) ? " Claude wrote these." : "")") {
                            $sending.ask(.claude, .checking) { Task { await model.ask(.claude, about: packID) } }
                        }
                    case AI.claude.rawValue: ChoiceRow(name: "Ask Claude", what: "Add your own key first.") { addingKey = true }
                    default: ChoiceRow(name: AI.another, what: "Copy the cards, paste back its answer.") { LastChoice.checker.value = LastChoice.other; send(pack) }
                    } }
                    .resting(busy != nil && who != LastChoice.other)
                }
            }
            .padding(.top, 6)
        case .asking:
            title("\(pack.asked?.rawValue ?? "The AI") is checking.")
            if let m = pack.askedModel { Text("With \(m.name).").smallNote(p) }
            steps(pack, asking ?? Asking())
            TimelineView(.periodic(from: .now, by: 20)) { t in
                VStack(alignment: .leading, spacing: 10) {
                    Text(sofar(pack, t.date)).smallNote(p)
                    if let a = asking, !a.landing, case let quiet = Int(t.date.timeIntervalSince(a.heard) / 60), quiet >= 3 {
                        text("Nothing new for \(quiet) minutes. \(quiet < 10 ? "It may be thinking hard. Give it up to ten." : "It is probably stuck. Stop it and ask again.")")
                    }
                }
            }
            Text(asking?.carried == true ? "You can read something or lock the \(Device.name). It carries on without you."
                                         : "You can read something meanwhile, but keep MicroDoc open until it\u{2019}s done.").smallNote(p)
        case .outForChecking:
            title(working ? "Got it." : "Out for checking.")
            if working {
                text(arrivedFrom.map { "An answer from \($0). Opening the pages it points to." } ?? "Reading the answer.")
                ProgressView(value: Double(looked.done), total: Double(max(looked.of, 1))).tint(p.headline)
            } else {
                text("1. Open a different AI and paste. The cards and the instructions are copied, all in one.")
                text("2. When it has answered, copy the whole answer.")
                text("3. Come back here and tap Paste.")
            }
        case .ready:
            title("Ready to read.")
            if let last = last ?? lastCheck {
                text(credits(pack, last))
                if !last.results.contains(where: { $0.outcome == .applied || $0.outcome == .appliedUnopened }) {
                    text("This was a light check. Want to ask another AI?")
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 2), spacing: 12) {
                ForEach(drawings, id: \.self) { SmallDrawing(file: $0) }
            }
            .accessibilityHidden(true)
            .padding(.top, 10)
        }
    }

    /// A plan that is used up gets a page of its own.
    private func planLimit(_ pack: PackInTheMaking) -> (title: String, words: String)? {
        return nil
    }
    private func capital(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
    private func wrote(_ pack: PackInTheMaking, _ ai: AI) -> Bool {
        pack.writtenBy?.range(of: ai.names, options: [.regularExpression, .caseInsensitive]) != nil
    }
    /// The last checker first, but never the one that wrote these.
    private func checkers(_ pack: PackInTheMaking) -> [String] {
        let all = LastChoice.checker.order, own = all.filter { AI(rawValue: $0).map { wrote(pack, $0) } ?? false }
        let rest = all.filter { !own.contains($0) }
        return rest.filter { $0 != LastChoice.other || LastChoice.checker.value == LastChoice.other } + own + rest.filter { $0 == LastChoice.other && LastChoice.checker.value != LastChoice.other }
    }
    /// "GPT-6.2-Sol wrote them. MicroDoc found 58 of the 61 quotations on their pages."
    private func arrival(_ pack: PackInTheMaking) -> String? {
        let q = pack.quotes.map { q in q.items.isEmpty ? nil : "MicroDoc found \(q.count(.found) == q.items.count ? "all \(q.items.count)" : "\(q.count(.found)) of the \(q.items.count)") quotations on their pages.\((q.wordless ?? 0) == 0 ? "" : " \(q.wordless!) more claims name a page but not its words.")" } ?? nil
        let s = [pack.writtenBy.map { "\($0) wrote them." }, q].compactMap { $0 }.joined(separator: " ")
        return s.isEmpty ? nil : s
    }
    private func writingSteps(_ pack: PackInTheMaking, _ a: Asking) -> some View {
        let kept = a.landing ? pack.count : Draft(packID).cards.count
        let now = a.landing ? (a.of > 0 ? 4 : 3) : [0, 0, 1, 2, 2][a.now.step.rawValue], n = a.now.searches
        return VStack(alignment: .leading, spacing: 14) {
            step(0, now, "Sending your request", "Request sent")
            step(1, now, n == 0 ? "Looking things up" : "Looking things up: \(n) so far", n == 0 ? "Looked things up" : "Looked things up \(n) \(n == 1 ? "time" : "times")", detail: a.now.doing ?? a.now.query)
            step(2, now, "Writing the cards: \(min(pack.count, kept + a.now.cards)) of \(pack.count)", "Wrote the cards")
            step(3, now, "Making the drawings", "Made the drawings")
            step(4, now, a.of > 0 ? "Looking up its quotations: \(a.done) of \(a.of)" : "Looking up its quotations", "")
            if !a.landing, kept > 0 { Text(pack.count > Draft.round ? "Ten at a time: \(kept) of \(pack.count) are written and kept." : "\(kept) \(kept == 1 ? "was" : "were") written before and kept.").smallNote(p) }
        }
        .padding(.vertical, 8)
    }

    private func steps(_ pack: PackInTheMaking) -> some View {
        let stage = pack.stage, working = working || asking?.landing == true
        let now = stage == .beingWritten ? 0 : stage == .lookingUp ? 1 : 2
        // Each line says what is true: already done, happening, or still to do.
        let lines = [now == 0 ? "Being written by one AI" : "Written by one AI",
                     now == 0 ? "Look up the quotations" : now == 1 ? "Looking up the quotations" : "Quotations looked up",
                     working ? "Checked by another AI" : stage == .asking ? "Being checked by \(pack.asked?.rawValue ?? "another AI")" : stage == .outForChecking ? "Being checked by another AI" : "Check by another AI"]
        return VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(lines.enumerated()), id: \.offset) { i, s in
                HStack(spacing: 12) {
                    Image(systemName: i < now ? "circle.fill" : i == now ? "circle.inset.filled" : "circle").imageScale(.small)
                    Text(s).fontWeight(i == now ? .semibold : .regular)
                }
                .font(.subheadline).foregroundStyle(i == now ? p.headline : p.secondary)
                .accessibilityElement(children: .combine)
                .accessibilityValue(i < now ? "Done" : i == now ? "Now" : "Later")
            }
        }
    }

    private func button(_ s: String, strong: Bool = false, _ act: @escaping () -> Void) -> some View {
        Button(s, action: act).fontWeight(strong ? .semibold : .regular).buttonStyle(RoomyButton())
    }

    @ViewBuilder private func left(_ pack: PackInTheMaking) -> some View {
        switch pack.stage {
        case .beingWritten where pack.firstID != nil: button("Forget this pack") { model.forgetWriting(packID); dismiss() }
        case .writing: button("Stop") { Task { await model.stopAsking(packID) } }.disabled(asking?.landing == true)
        case .beingWritten:
            button("Copy prompt again") { UIPasteboard.general.string = pack.prompt; note = "Prompt copied."; Announce.say("Prompt copied") }
        case .lookingUp: button("Read them now") { read() }
        case .secondOpinion: button("Close") { dismiss() }
        case .asking: button("Stop") { Task { await model.stopAsking(packID) } }.disabled(asking?.landing == true)
        case .outForChecking: button("Copy again") { send(pack) }.disabled(working)
        case .ready: button("Ask another AI") { var m = pack; m.stage = .secondOpinion; m.trouble = nil; note = nil; model.updateMaking(m) }
        }
    }

    @ViewBuilder private func right(_ pack: PackInTheMaking) -> some View {
        switch pack.stage {
        case .beingWritten where pack.firstID != nil: button("Close") { dismiss() }
        case .writing: button("Close", strong: true) { dismiss() }
        case .beingWritten: button("Add the file\u{2026}", strong: true) { pickingFile = true }
        case .lookingUp: EmptyView()
        case .secondOpinion:
            button("Start reading", strong: true) { read() }
        case .asking: button("Read them now", strong: true) { read() }
        case .outForChecking:
            PasteButton(payloadType: String.self) { texts in
                let reply = texts.joined(separator: "\n")
                Task { @MainActor in await take(reply) }
            }
            .labelStyle(.titleOnly).buttonBorderShape(.capsule).tint(p.secondary).disabled(working)
        case .ready: button("Start reading", strong: true) { read() }
        }
    }

    private func read() {
        if var m = pack, m.stage == .secondOpinion { m.shelved = true; model.updateMaking(m) }
        let first = model.installedPack(packID)?.cards.first?["id"] as? String
        model.openMaking = nil; model.browse = nil
        dismiss()
        if let first { model.jump(to: first) }
    }

    /// Copy the cards with their instructions; from here the page is about bringing the answer back.
    private func send(_ pack: PackInTheMaking) {
        guard let have = model.installedPack(packID) else { note = "The pack couldn\u{2019}t be read."; return }
        UIPasteboard.general.string = CommissionPrompt.secondOpinion(title: pack.topic, packID: have.pack.packID, cards: have.cards, quotes: pack.quotes)
        Announce.say("Copied")
        if pack.stage == .outForChecking { note = "Copied." } else { var m = pack; m.stage = .outForChecking; note = nil; model.updateMaking(m) }
    }

    private func take(_ reply: String) async {
        working = true; note = nil; arrivedFrom = nil; looked = (0, 0)
        Announce.say("Got it")
        do {
            last = try await model.takeAnswer(reply, for: packID, arrived: { arrivedFrom = $0.checked_by ?? "the other AI" },
                                              progress: { done, of in Task { @MainActor in looked = (done, of) } })
            Announce.say("Ready to read")
        }
        catch { note = error.localizedDescription }
        working = false
    }
}


// ==== LEGO END: 30 A Pack's Own Page (Wait, Look Up, Second Opinion, Ready) ====
