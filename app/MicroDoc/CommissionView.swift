//  CommissionView.swift — "Commission a pack…": copies a self-contained prompt the
//  owner can paste into any capable agent (Claude, ChatGPT/Codex) that can run code
//  and make files. The agent returns a .microdoc pack; the importer protects the rest.

import SwiftUI
import UIKit

// ==== LEGO START: 18 Commission a Pack (Prompt Builder, Sheet) ====

enum CommissionPrompt {
    /// A free block of 100 IDs in the commissioned range (MD500000–MD999999), avoiding
    /// anything installed. Studio cards use MD000001+, so the ranges never meet.
    static func reserveBlock(avoiding ids: Set<String>) -> Int {
        for _ in 0..<200 {
            let start = 500_000 + Int.random(in: 0..<4_999) * 100
            if !(start..<(start + 100)).contains(where: { ids.contains(String(format: "MD%06d", $0)) }) { return start }
        }
        return 500_000
    }

    static func build(topic: String, count: Int, cards: [Card], idStart: Int, packID: UUID, today: String) -> String {
        let examples = ["MD000009", "MD0004"].compactMap { id in cards.first { $0.id == id } }
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let exampleJSON = examples.compactMap { try? String(data: enc.encode($0), encoding: .utf8) }.joined(separator: ",\n")
        let existing = Dictionary(grouping: cards, by: \.category)
            .sorted { $0.key < $1.key }
            .map { "\($0.key): " + $0.value.map(\.subject.title).sorted().joined(separator: "; ") }
            .joined(separator: "\n")
        let first = String(format: "MD%06d", idStart), last = String(format: "MD%06d", idStart + count - 1)
        return """
        # Commission: a MicroDoc pack of \(count) cards on "\(topic)"

        You are writing for MicroDoc, my private iPhone reading app: beautiful, accurate cards that make me more well read and help me remember what I read. Think of the best page of a great bathroom book, written by someone who actually read the sources. Each subject is a "deep card": a cover I can read in a moment, then a short illustrated story I swipe through when I'm curious. Please research, write, fact-check and package \(count) cards, and give me back ONE downloadable file named `\(slug(topic))-v1.microdoc`. You need web access and the ability to run Python and create files. If you don't have both, tell me instead of guessing.

        ## 1. The card (a cover, then a story)
        - format: 2
        - headline: the cover's first beat, a plain concrete statement or scene, ≤ 60 characters.
        - turn: optional second beat shown in italics after the headline: the twist or the question the card answers, ≤ 70 characters. Its answer must be the card's main point.
        - body: the cover gist, 25–50 words, complete on its own: the one thing worth knowing if I read nothing else. Name the real subject. *Italics* for titles only.
        - story: 0–8 beats in order (typically 3–6; depth is earned, never padded), each {"label": "1–3 words", "text": "30–70 words in 1–3 short paragraphs separated by a blank line"}. One idea per beat, told in order like a film, with one concrete instance per claim; name the source in the sentence when it adds trust ("The British Museum says…"). Cut charming asides that aren't the point.
        - meaning: optional last page, ≤ 45 words: what it adds up to (interpretation framed as interpretation).
        - closing: one line, ≤ 90 characters, no asterisks. Prefer a why or how question to turn over; for a work, "Start with: …" is fine.
        - Voice: vivid, compact, specific. Never an encyclopedia summary or trivia. Keep fact and interpretation separate. No hype words (iconic, legendary, masterpiece), no exclamation marks.
        - kind: one of work, idea, discovery, place, person, moment, practice, story, myth, origin. "story" is only for retelling the plot of a classic work of literature (and then spoiler: true); events are "moment".
        - category: exactly one of Music, Film, Television, Literature, Art, Architecture, Design, Science, Technology, History, Philosophy, Religion, Places, Nature, Society, Living Well, Leadership
        - date: {"display": "1969" | "c. 380 BCE" | "1936–39", "start": <integer year, negative for BCE>}, or null when no date is meaningful.
        - No spoilers for film or TV. Disputed science is labelled in the prose. Practice cards (usable advice) need evidence_label set to one of well_supported, mixed, contested, failed_replication, philosophy_not_science or anecdotal; otherwise null.
        - Vary the kinds and angles across the pack. No two cards should make the same point. Where cards in the pack are related, list each other in "related": [{"id", "why"}] and you may link in text as [Name](MD5xxxxx).

        ## 2. Don't duplicate what I already have (hard rule)
        These subjects are already in my library. Do NOT write a card whose main subject is any of them, even with a new angle. Choose other subjects.
        \(existing)

        ## 3. Truth
        - Research every card. Use at least 2 credible sources from 2 different sites, at least one primary or institutional (museum, agency, the original paper, the author, the official site). Wikipedia may help you find sources but never counts.
        - Every factual claim must be supported by a page you actually loaded. Never invent facts, quotes, URLs or IDs. If you can't verify something, leave it out.
        - After writing all the cards, do a separate fact-check pass as a skeptical reviewer. Re-open the sources, check every claim, and fix or drop anything unsupported.
        - sources: [{"title": "<real page title>", "url": "https://..."}]. The first source is the "Source" link I'll tap to read further, so make it the best page for a curious reader. HTTPS only.
        - experience (optional): [{"type": "apple_music" | "youtube" | "web", "url": "https://...", "label": "Listen to …"}]. Only add a link you confirmed is the exact album, track or clip. For Apple Music, use the iTunes Search API `collectionViewUrl` or `trackViewUrl`.

        ## 4. Images (one per card)
        - Use the real thing: the actual artwork, photograph, cover or place. Good free sources are Wikimedia Commons (original file via https://commons.wikimedia.org/wiki/Special:FilePath/<File_name>), museum open-access collections (Met, Art Institute of Chicago, NGA, Rijksmuseum), NASA, and the Library of Congress. Album covers can come from iTunes Search API artwork.
        - A story beat may carry its own picture when seeing it carries that beat's idea (at most two or three per card): "picture": {"kind": "image" | "drawing", "file": "<ID>-b<N>.jpg or .png", "description", "credit", "license"}. Drawings are PNG line art as below.
        - For ideas and practices you may draw an original diagram: monochrome black line art on a transparent background, saved as PNG, with "render": "template" so the app tints it for light and dark mode. Never draw something to stand in for a real work, place or person.
        - JPG or PNG only. Use the largest original available, ≤ 2400 px on the long edge (downscale if larger). **Never upscale.** Save it as assets/<ID>.jpg or .png.
        - image: {"status": "obtained" | "diagram" | "missing", "file": "<ID>.jpg", "render": "original" | "template", "description": "...", "credit": "<creator · source>", "license": "<license as stated on the file page>"}. If you truly can't find an image, use status "missing", file null.

        ## 5. IDs and fields
        Use exactly these IDs, in order: \(first) through \(last). Each card is:
        {"id", "format": 2, "subject": {"title"}, "kind", "category", "date", "headline", "turn", "body", "story", "meaning", "closing", "related", "spoiler": false (true only for a classic-literature plot card), "evidence_label", "sources", "experience", "image", "revision": 1}

        Examples from my library (match this voice and shape):
        [\(exampleJSON)]

        ## 6. Package it
        Put the cards in `cards.json` as {"cards": [...]} and the images in `assets/`. Then run this script exactly. It writes the manifest with checksums and stores the files uncompressed, which my app requires:

        ```python
        import hashlib, json, os, zipfile, datetime
        files = {"cards.json": open("cards.json", "rb").read()}
        for f in sorted(os.listdir("assets")):
            files["assets/" + f] = open(os.path.join("assets", f), "rb").read()
        cards = json.loads(files["cards.json"])["cards"]
        for c in cards:
            f = (c.get("image") or {}).get("file")
            assert not f or ("assets/" + f) in files, f"missing image for {c['id']}"
            for b in c.get("story") or []:
                pf = (b.get("picture") or {}).get("file")
                assert not pf or ("assets/" + pf) in files, f"missing story picture for {c['id']}"
        manifest = {"schema": "microdoc-pack-1", "pack_id": "\(packID.uuidString.lowercased())", "pack_version": 1,
                    "title": "\(topic.replacingOccurrences(of: "\"", with: "'"))", "created_at": datetime.datetime.now(datetime.timezone.utc).isoformat(),
                    "producer": "commissioned via MicroDoc prompt (\(today))",
                    "counts": {"cards": len(cards), "assets": len(files) - 1},
                    "files": {k: {"sha256": hashlib.sha256(v).hexdigest(), "bytes": len(v)} for k, v in files.items()}}
        with zipfile.ZipFile("\(slug(topic))-v1.microdoc", "w", zipfile.ZIP_STORED) as z:
            z.writestr("manifest.json", json.dumps(manifest, indent=1))
            for k, v in files.items(): z.writestr(k, v)
        print("built", len(cards), "cards")
        ```

        Before you finish, confirm: no card's subject appears in the list in section 2; \(count) cards with IDs \(first)–\(last); every cover body 25–50 words and every beat 30–70 words; every quote-worthy claim checked; every image file present and not upscaled; all URLs HTTPS. Then give me the .microdoc file, plus a short honest note on anything you couldn't verify or find.
        """
    }

    static func slug(_ s: String) -> String {
        let t = s.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }
        return String(t).split(separator: "-").joined(separator: "-").prefix(40).description
    }
}

struct CommissionView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @State private var topic = ""
    @State private var count = 10
    @State private var copied = false

    var body: some View {
        let p = Palette.of(scheme)
        VStack(alignment: .leading, spacing: 16) {
            Text("COMMISSION A PACK").font(Typeface.label).tracking(1).foregroundStyle(p.secondary).padding(.top, 24)
            Text("What would you like to learn about?").font(Typeface.endTitle).foregroundStyle(p.headline)
            TextField("Space, jazz, the Renaissance…", text: $topic)
                .font(Typeface.body).foregroundStyle(p.body)
                .padding(.vertical, 10)
                .overlay(alignment: .bottom) { Rectangle().fill(p.hairline).frame(height: 1) }
            Picker("Cards", selection: $count) {
                ForEach([10, 25, 50], id: \.self) { Text("\($0) cards").tag($0) }
            }
            .pickerStyle(.segmented)
            Text("This copies a prompt for Claude, ChatGPT or Codex. Paste it into an agent that can browse the web and make files; it returns a .microdoc pack you add with \u{201C}Add cards from a file\u{2026}\u{201D}. Commissioned cards skip the studio's cross-checks, so read them with that in mind.")
                .font(Typeface.label).foregroundStyle(p.secondary)
            Spacer()
            HStack {
                Button("Cancel") { dismiss() }
                Spacer()
                Button(copied ? "Copied" : "Copy prompt") {
                    UIPasteboard.general.string = model.commissionPrompt(topic: topic, count: count)
                    copied = true
                }
                .fontWeight(.semibold)
                .disabled(topic.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .font(Typeface.body).foregroundStyle(p.headline).buttonStyle(.plain)
            .padding(.bottom, 24).frame(minHeight: 44)
        }
        .padding(.horizontal, 24)
        .background(p.background.ignoresSafeArea())
    }
}

// ==== LEGO END: 18 Commission a Pack (Prompt Builder, Sheet) ====
