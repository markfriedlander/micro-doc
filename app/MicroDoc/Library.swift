//  Library.swift — the card model and the bundled library loader.

import UIKit

// ==== LEGO START: 2 Card Model (Decoded Library Format) ====

struct Card: Codable, Identifiable, Hashable {
    struct Subject: Codable, Hashable { let title: String }
    struct CardDate: Codable, Hashable { let display: String?; let start: Int? }
    struct Source: Codable, Hashable { let title: String?; let url: String }
    struct Experience: Codable, Hashable { let type: String; let url: String; let label: String? }
    struct Image: Codable, Hashable {
        let status: String            // obtained | diagram | missing | linked (we link to it, not keep it)
        let file: String?
        let render: String?           // original | template
        let description: String?
        let credit: String?
        let license: String?
        /// For "linked" images: the page where you can see it (we don't keep a copy).
        let link: String?
    }

    let id: String
    let subject: Subject
    let kind: String
    let category: String
    let date: CardDate?
    let headline: String
    let body: String
    let closing: String
    let spoiler: Bool?
    let evidence_label: String?
    let sources: [Source]
    /// Listen / Watch links. Optional in the file: a card without any is still a card
    /// (2026-12-21: 19 cards without the key made the whole built-in library fail to load).
    let experience: [Experience]?
    let image: Image
    let revision: Int?
    /// House-style drawing shown in Drawings mode (optional).
    struct Drawing: Codable, Hashable { let file: String; let description: String? }
    let drawing: Drawing?

    // Deep cards (format 2, docs/FORMAT_V2.md). All optional, so v1 cards decode unchanged.
    struct Picture: Codable, Hashable {
        let kind: String              // drawing | image
        let file: String
        let description: String?
        let credit: String?
        let license: String?
        var isDrawing: Bool { kind == "drawing" }
    }
    struct Beat: Codable, Hashable { let label: String; let text: String; let picture: Picture? }
    struct Related: Codable, Hashable { let id: String; let why: String? }
    /// The second beat of the cover line: the twist, the tension or the question.
    let turn: String?
    /// The story pages (right = deeper), in order.
    let story: [Beat]?
    /// What it adds up to, shown with the closing on the final page.
    let meaning: String?
    let related: [Related]?
    let format: Int?
    var isDeep: Bool { !(story ?? []).isEmpty || meaning != nil }
    /// Hand-picked links for the reader: a little further reading, a trailer, an image.
    struct Link: Codable, Hashable { let kind: String; let title: String?; let url: String }   // read | watch | listen | see
    let links: [Link]?
    /// Constellations this subject belongs to, by stable id ("apollo-11"). Any pack can
    /// join an existing constellation just by naming it; membership is merged across
    /// packs when the library loads, so older cards never need editing.
    struct ConstellationRef: Codable, Hashable { let id: String; let name: String; let hub: Bool? }
    let constellations: [ConstellationRef]?

    /// Everything the Sources button offers, in the order Read, Watch, Listen, See:
    /// the card's own picks, plus the best source, the Listen/Watch link and the
    /// "see it" link for an image we link to rather than keep.
    var readerLinks: [Link] {
        var out = (links ?? []).filter { URL(string: $0.url) != nil }
        if !out.contains(where: { $0.kind == "read" }), let s = sources.first {
            out.append(Link(kind: "read", title: s.title, url: s.url))
        }
        for x in experience ?? [] where !out.contains(where: { $0.url == x.url }) {
            out.append(Link(kind: x.type == "youtube" ? "watch" : x.type == "apple_music" ? "listen" : "read",
                            title: x.label, url: x.url))
        }
        if image.status == "linked", let l = image.link, !out.contains(where: { $0.url == l }) {
            out.append(Link(kind: "see", title: image.description, url: l))
        }
        let order = ["read": 0, "watch": 1, "listen": 2, "see": 3]
        return out.enumerated().sorted { (order[$0.element.kind] ?? 9, $0.offset) < (order[$1.element.kind] ?? 9, $1.offset) }.map(\.element)
    }

    /// Footer number: the digits of the card ID, at least three wide ("MD0001" → "001").
    var number: String {
        let digits = id.filter(\.isNumber)
        return String(format: "%03d", Int(digits) ?? 0)
    }

    /// Century bucket for era browsing (1942 → 1900, -380 → -300, the 300s BCE); nil when
    /// undated. The two centuries beside year 1 have no hundreds: 0 is 1–99 CE, -1 is 1–99 BCE.
    var centuryStart: Int? {
        guard let y = date?.start, date?.display != nil else { return nil }
        return y > -100 && y < 0 ? -1 : (y / 100) * 100      // Swift rounds toward zero: -447 → -400
    }

    var sourceURL: URL? { sources.first.flatMap { URL(string: $0.url) } }
    var primaryExperience: Experience? { experience?.first }
}

// ==== LEGO END: 2 Card Model (Decoded Library Format) ====

// ==== LEGO START: 3 Library Loader (Seed Pack, Installed Packs, Images) ====

enum Library {
    /// The built-in library's pack ID (tools/build_pack.py: uuid5 of its original title).
    static let seedPackID = "d3538c56-3e40-5d79-8f64-b96cfd2e3c64"
    /// The library that ships inside the app is a normal pack, installed through the
    /// same importer as every expansion (founding requirement). Newer seed versions
    /// install automatically on launch; nothing already installed is overwritten.
    static func installSeedIfNeeded() {
        guard let url = Bundle.main.url(forResource: "seed", withExtension: "microdoc")
                ?? Bundle.main.url(forResource: "seed", withExtension: "microdoc", subdirectory: "Library") else {
            NSLog("MicroDoc: no bundled seed pack"); return
        }
        // Already unpacked, as at nearly every opening: nothing to do.
        if let m = PackStore.manifest(of: url), PackStore.installed().contains(where: { $0.id == "\(m.pack_id)@\(m.pack_version)" }) { return }
        do {
            let preview = try PackStore.stage(url, against: PackStore.loadCards(), builtIn: true)
            if preview.alreadyInstalled { PackStore.discard(preview); return }
            try PackStore.commit(preview, applyRevisions: true, keepOriginal: false)
            NSLog("MicroDoc: installed seed %@ v%d", preview.manifest.title, preview.manifest.pack_version)
        } catch {
            NSLog("MicroDoc: seed install failed — %@", error.localizedDescription)
        }
    }

    static func hasImage(named file: String) -> Bool { PackStore.imageURLs[file] != nil }
    static func image(named file: String) -> UIImage? {
        guard let url = PackStore.imageURLs[file] else { return nil }
        return UIImage(contentsOfFile: url.path)
    }
}

// ==== LEGO END: 3 Library Loader (Seed Pack, Installed Packs, Images) ====
