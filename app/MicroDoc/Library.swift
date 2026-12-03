//  Library.swift — the card model and the bundled library loader.

import UIKit

// ==== LEGO START: 2 Card Model (Decoded Library Format) ====

struct Card: Codable, Identifiable, Hashable {
    struct Subject: Codable, Hashable { let title: String }
    struct CardDate: Codable, Hashable { let display: String?; let start: Int? }
    struct Source: Codable, Hashable { let title: String?; let url: String }
    struct Experience: Codable, Hashable { let type: String; let url: String; let label: String? }
    struct Image: Codable, Hashable {
        let status: String            // obtained | diagram | missing
        let file: String?
        let render: String?           // original | template
        let description: String?
        let credit: String?
        let license: String?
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
    let experience: [Experience]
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

    /// "CATEGORY / DATE", or just the category when no date is meaningful.
    var headerLine: String {
        if let d = date?.display, !d.isEmpty { return "\(category) / \(d)".uppercased() }
        return category.uppercased()
    }

    /// Footer number: the digits of the card ID, at least three wide ("MD0001" → "001").
    var number: String {
        let digits = id.filter(\.isNumber)
        return String(format: "%03d", Int(digits) ?? 0)
    }

    /// Century bucket for era browsing (1942 → 1900, -380 → -400); nil when undated.
    var centuryStart: Int? {
        guard let y = date?.start, date?.display != nil else { return nil }
        return y >= 0 ? (y / 100) * 100 : -(((-y) + 99) / 100) * 100
    }

    var sourceURL: URL? { sources.first.flatMap { URL(string: $0.url) } }
    var primaryExperience: Experience? { experience.first }
}

// ==== LEGO END: 2 Card Model (Decoded Library Format) ====

// ==== LEGO START: 3 Library Loader (Seed Pack, Installed Packs, Images) ====

enum Library {
    /// The library that ships inside the app is a normal pack, installed through the
    /// same importer as every expansion (founding requirement). Newer seed versions
    /// install automatically on launch; nothing already installed is overwritten.
    static func installSeedIfNeeded() {
        guard let url = Bundle.main.url(forResource: "seed", withExtension: "microdoc")
                ?? Bundle.main.url(forResource: "seed", withExtension: "microdoc", subdirectory: "Library") else {
            NSLog("MicroDoc: no bundled seed pack"); return
        }
        do {
            let preview = try PackStore.stage(url, against: PackStore.loadCards())
            if preview.alreadyInstalled { PackStore.discard(preview); return }
            try PackStore.commit(preview, applyRevisions: true)
            NSLog("MicroDoc: installed seed %@ v%d", preview.manifest.title, preview.manifest.pack_version)
        } catch {
            NSLog("MicroDoc: seed install failed — %@", error.localizedDescription)
        }
    }

    static func image(named file: String) -> UIImage? {
        guard let url = PackStore.imageURLs[file] else { return nil }
        return UIImage(contentsOfFile: url.path)
    }
}

// ==== LEGO END: 3 Library Loader (Seed Pack, Installed Packs, Images) ====
