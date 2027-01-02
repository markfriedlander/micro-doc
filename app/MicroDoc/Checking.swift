//  Checking.swift — what stands behind a pack you commissioned: MicroDoc opens the
//  sources and looks for every quotation; a second AI sends a list of corrections, and
//  the ones that hold up go into the cards quietly. A record of it all is kept for
//  whoever checks the pack next. No screens here (they are in CommissionView.swift).

import Foundation
import PDFKit

// ==== LEGO START: 27 Quote Check (Open the Page, Look for the Words) ====

/// What came back when a page was opened.
enum PageResult {
    case text(String)
    case refused          // the site is there but wouldn't show us the page (or was too slow)
    case gone             // no such page

    var words: String? { if case .text(let t) = self { return t } else { return nil } }
}

enum QuoteResult: String, Codable { case found, notOnPage, couldntOpen, noPage }

/// Opens pages politely: MicroDoc says who it is (never who you are), asks one site for
/// one page at a time, and never tries to get past a "prove you're human" page.
actor PageReader {
    static let agent = "MicroDoc/1.0 (+https://markfriedlander.github.io/micro-doc/; non-commercial; one request at a time per site)"
    private var pages: [String: PageResult] = [:]
    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 25; c.timeoutIntervalForResource = 60
        c.httpAdditionalHeaders = ["User-Agent": PageReader.agent, "Accept-Language": "en;q=0.9,*;q=0.5"]
        return URLSession(configuration: c)
    }()

    func page(_ address: String) async -> PageResult {
        if let known = pages[address] { return known }
        let result = await open(address)
        pages[address] = result
        return result
    }

    private func open(_ address: String) async -> PageResult {
        guard let url = URL(string: address), url.scheme == "https" else { return .gone }
        do {
            let (data, response) = try await session.data(from: url)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 404 || status == 410 { return .gone }
            guard (200..<300).contains(status), data.count < 30_000_000 else { return .refused }
            guard let text = PageText.read(data) else { return .refused }
            return .text(text)
        } catch let e as URLError where e.code == .cannotFindHost || e.code == .unsupportedURL { return .gone }
        catch { return .refused }
    }
}

/// The words of a page, and whether a quotation is among them. The same rules as the
/// studio's tools/check_quotes.py: case, curly quotes, dashes and spacing don't matter;
/// "…" stands for words left out, so the parts must appear in order.
enum PageText {
    static func read(_ data: Data) -> String? {
        if data.prefix(5) == Data("%PDF-".utf8) {
            guard let s = PDFDocument(data: data)?.string, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return s
        }
        var s = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
        for (pattern, with) in [(#"(?is)<(script|style|noscript)\b.*?</\1>"#, " "), (#"(?s)<!--.*?-->"#, " "),
                                (#"(?i)(?<=[\w-])</?(i|em)(\s[^>]*)?>(?=\w)"#, ""), (#"<[^>]+>"#, " ")] {
            s = s.replacingOccurrences(of: pattern, with: with, options: .regularExpression)
        }
        s = unescape(unescape(s))
        let few = s.split(whereSeparator: \.isWhitespace).count < 120
        if few, s.range(of: #"(?i)checking your browser|captcha|are you a robot|verify you are (a )?human|just a moment"#,
                        options: .regularExpression) != nil { return nil }
        return s
    }

    static func normal(_ text: String) -> String {
        var s = text.precomposedStringWithCanonicalMapping.lowercased()
        for (pattern, with) in [("[\u{00AD}\u{200B}]", ""), ("[‘’‚‛′`´]", "'"), ("[“”„‟″«»]", "\""), ("[‐-―−]", "-"),
                                ("[\\s\u{00A0}]+", " "), (#"\s+([,.;:!?)\]'"])"#, "$1"), (#"([(\['"])\s+"#, "$1"),
                                (#"(\w)-\s(\w)"#, "$1$2")] {
            s = s.replacingOccurrences(of: pattern, with: with, options: .regularExpression)
        }
        return s.trimmingCharacters(in: .whitespaces)
    }

    /// `page` is already normal(…): a page is tidied once, not once per quotation.
    static func contains(_ quote: String, in page: String) -> Bool {
        let q = normal(quote).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        let parts = q.replacingOccurrences(of: "...", with: "…").components(separatedBy: "…")
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " .,")) }.filter { !$0.isEmpty }
        guard !parts.isEmpty else { return false }
        var from = page.startIndex
        for part in parts {
            guard let r = page.range(of: part, options: .literal, range: from..<page.endIndex)
                    ?? (part.contains("-") ? page.range(of: part.replacingOccurrences(of: "-", with: ""), options: .literal, range: from..<page.endIndex) : nil)
            else { return false }
            from = r.upperBound
        }
        return true
    }

    private static let named: [String: String] = {
        var t = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "ndash": "–", "mdash": "—",
                 "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”", "sbquo": "‚", "bdquo": "„", "hellip": "…",
                 "bull": "•", "prime": "′", "Prime": "″", "shy": "", "thinsp": " ", "ensp": " ", "emsp": " ", "zwnj": "",
                 "zwj": "", "euro": "€", "trade": "™", "minus": "−", "oelig": "œ", "OElig": "Œ", "scaron": "š", "Scaron": "Š", "Yuml": "Ÿ"]
        // The Latin-1 letters and signs, in order from character 161.
        let latin = """
        iexcl cent pound curren yen brvbar sect uml copy ordf laquo not - reg macr deg plusmn sup2 sup3 acute micro para middot \
        cedil sup1 ordm raquo frac14 frac12 frac34 iquest Agrave Aacute Acirc Atilde Auml Aring AElig Ccedil Egrave Eacute Ecirc \
        Euml Igrave Iacute Icirc Iuml ETH Ntilde Ograve Oacute Ocirc Otilde Ouml times Oslash Ugrave Uacute Ucirc Uuml Yacute \
        THORN szlig agrave aacute acirc atilde auml aring aelig ccedil egrave eacute ecirc euml igrave iacute icirc iuml eth \
        ntilde ograve oacute ocirc otilde ouml divide oslash ugrave uacute ucirc uuml yacute thorn yuml
        """.split(separator: " ")
        for (i, name) in latin.enumerated() where name != "-" { t[String(name)] = String(UnicodeScalar(UInt8(161 + i))) }
        return t
    }()

    private static func unescape(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var out = "", rest = Substring(s)
        while let amp = rest.firstIndex(of: "&") {
            out += rest[..<amp]
            let after = rest[rest.index(after: amp)...]
            if let semi = after.prefix(12).firstIndex(of: ";") {
                let name = after[..<semi]
                var value: String?
                if name.hasPrefix("#") {
                    let digits = name.dropFirst()
                    let code = digits.lowercased().hasPrefix("x") ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
                    value = code.flatMap(UnicodeScalar.init).map(String.init)
                } else { value = named[String(name)] }
                if let value { out += value; rest = after[after.index(after: semi)...]; continue }
            }
            out += "&"; rest = after
        }
        return out + rest
    }
}

/// The quotations a pack gives for its claims, and what became of each.
struct QuoteCheck: Codable {
    struct Item: Codable { let card: String; let supports: String?; let url: String; let quote: String; let result: QuoteResult }
    var items: [Item]
    var wordless: Int?           // claims that name a page but not its words, so nothing could be looked up

    static func wordless(_ cards: [[String: Any]]) -> [(card: String, supports: String, url: String)] {
        cards.flatMap { c in (c["sources"] as? [[String: Any]] ?? []).filter { ($0["quote"] as? String ?? "").isEmpty }
            .map { (c["id"] as? String ?? "", $0["supports"] as? String ?? "", $0["url"] as? String ?? "") } }
    }
    /// Cards that rest wholly or almost wholly (four claims in five) on one page.
    static func leaning(_ cards: [[String: Any]]) -> [(card: String, url: String, claims: Int, of: Int)] {
        cards.compactMap { c in
            let urls = (c["sources"] as? [[String: Any]] ?? []).compactMap { $0["url"] as? String }
            guard let top = Dictionary(grouping: urls, by: { $0 }).max(by: { $0.value.count < $1.value.count }),
                  top.value.count == urls.count || (urls.count >= 5 && top.value.count * 5 >= urls.count * 4) else { return nil }
            return (c["id"] as? String ?? "", top.key, top.value.count, urls.count)
        }
    }
    func count(_ r: QuoteResult) -> Int { items.filter { $0.result == r }.count }

    /// Different sites side by side (a few at a time), one site one page at a time.
    static func run(_ cards: [[String: Any]], reader: PageReader, progress: @escaping @Sendable (Int, Int) -> Void) async -> QuoteCheck {
        struct Ask: Sendable { let order: Int; let card: String; let supports: String?; let url: String; let quote: String }
        var asks: [Ask] = []
        for c in cards {
            for s in c["sources"] as? [[String: Any]] ?? [] {
                guard let q = s["quote"] as? String, !q.isEmpty, let u = s["url"] as? String else { continue }
                asks.append(Ask(order: asks.count, card: c["id"] as? String ?? "", supports: s["supports"] as? String, url: u, quote: q))
            }
        }
        let sites = Dictionary(grouping: asks) { URL(string: $0.url)?.host ?? "" }.values.sorted { $0.count > $1.count }
        let total = asks.count
        progress(0, total)
        var done: [(Int, Item)] = []
        await withTaskGroup(of: [(Int, Item)].self) { group in
            var waiting = sites.makeIterator()
            func next() {
                guard let site = waiting.next() else { return }
                group.addTask {
                    var out: [(Int, Item)] = []
                    var first = true
                    for (address, wanted) in Dictionary(grouping: site, by: \.url) {
                        if Task.isCancelled { break }
                        if !first { try? await Task.sleep(for: .seconds(1.5)) }
                        first = false
                        let page = await reader.page(address)
                        let words = page.words.map(PageText.normal)
                        for a in wanted {
                            let r: QuoteResult
                            switch page {
                            case .text: r = PageText.contains(a.quote, in: words ?? "") ? .found : .notOnPage
                            case .refused: r = .couldntOpen
                            case .gone: r = .noPage
                            }
                            out.append((a.order, Item(card: a.card, supports: a.supports, url: a.url, quote: a.quote, result: r)))
                        }
                    }
                    return out
                }
            }
            for _ in 0..<6 { next() }
            for await part in group { done += part; progress(done.count, total); next() }
        }
        return QuoteCheck(items: done.sorted { $0.0 < $1.0 }.map(\.1), wordless: wordless(cards).count)
    }
}

// ==== LEGO END: 27 Quote Check (Open the Page, Look for the Words) ====

// ==== LEGO START: 28 Corrections (Read the Answer, Prove, Apply) ====

struct Correction: Codable {
    let card: String
    let `where`: String
    let old: String
    let new: String
    let kind: String?
    let why: String?
    let url: String?
    let quote: String?

    /// The same correction backwards: if it fits, the card already says the new words.
    var swapped: Correction { Correction(card: card, where: self.where, old: new, new: old, kind: kind, why: why, url: url, quote: quote) }
}

struct CheckAnswer: Codable {
    let pack_id: String?
    let checked_by: String?
    let clean: [String]?
    let corrections: [Correction]

    /// The empty form printed in our own prompt, not an answer.
    var isPattern: Bool { checked_by?.hasPrefix("<") ?? false }

    /// People paste the whole reply, so find the list inside it: the first complete
    /// {…} that holds "corrections", whatever stands around it.
    static func find(in reply: String) -> CheckAnswer? {
        let s = Array(reply.unicodeScalars)
        var i = 0
        while i < s.count {
            guard s[i] == "{" else { i += 1; continue }
            var depth = 0, inString = false, escaped = false, j = i
            scan: while j < s.count {
                let c = s[j]
                if inString {
                    if escaped { escaped = false } else if c == "\\" { escaped = true } else if c == "\"" { inString = false }
                } else if c == "\"" { inString = true }
                else if c == "{" { depth += 1 }
                else if c == "}" { depth -= 1; if depth == 0 { break scan } }
                j += 1
            }
            guard j < s.count else { return nil }
            var part = String.UnicodeScalarView(); part.append(contentsOf: s[i...j])
            if let a = try? JSONDecoder().decode(CheckAnswer.self, from: Data(String(part).utf8)), !a.isPattern { return a }
            i += 1
        }
        return nil
    }
}

/// What happened to one correction, kept in the record.
struct AppliedCorrection: Codable {
    enum Outcome: String, Codable {
        case applied              // the old words are on the card, the quotation is on its page
        case appliedPicture       // about a drawing or photograph: the picture is the proof
        case appliedUnopened      // the site wouldn't show us the page
        case alreadyDone          // an earlier correction in the same answer had changed it
        case oldNotFound, quoteNotFound, noProof, wouldBreakCard
        var isApplied: Bool { [.applied, .appliedPicture, .appliedUnopened].contains(self) }
    }
    let correction: Correction
    let outcome: Outcome
}

enum Corrections {
    /// Returns the corrected cards and what happened to every correction. Cards are kept
    /// as plain JSON so nothing a pack carries is lost on the way through.
    static func apply(_ answer: CheckAnswer, to cards: [[String: Any]], reader: PageReader,
                      progress: @Sendable (Int, Int) -> Void = { _, _ in }) async -> (cards: [[String: Any]], results: [AppliedCorrection]) {
        var out = cards, results: [AppliedCorrection] = [], touched = Set<Int>()
        for c in answer.corrections {
            var outcome = await proof(c)
            if outcome.isApplied {
                if let n = out.firstIndex(where: { $0["id"] as? String == c.card }) {
                    if let changed = edit(out[n], c) {
                        if (try? decode(changed)) != nil { out[n] = changed; touched.insert(n) } else { outcome = .wouldBreakCard }
                    } else { outcome = edit(out[n], c.swapped) != nil ? .alreadyDone : .oldNotFound }
                } else { outcome = .oldNotFound }
            }
            results.append(AppliedCorrection(correction: c, outcome: outcome))
            progress(results.count, answer.corrections.count)
        }
        for n in touched { out[n]["revision"] = (out[n]["revision"] as? Int ?? 1) + 1 }
        return (out, results)

        func proof(_ c: Correction) async -> AppliedCorrection.Outcome {
            let place = c.where.lowercased()
            let quote = c.quote ?? ""
            guard let url = c.url, !url.isEmpty else {
                let aboutPicture = place.hasPrefix("drawing") || place.hasPrefix("image") || place.hasPrefix("picture")
                return aboutPicture ? .appliedPicture : .noProof
            }
            guard !quote.isEmpty else { return .noProof }
            switch await reader.page(url) {
            case .text(let t): return PageText.contains(quote, in: PageText.normal(t)) ? .applied : .quoteNotFound
            case .refused: return .appliedUnopened
            case .gone: return .quoteNotFound
            }
        }
    }

    static func decode(_ card: [String: Any]) throws -> Card {
        let c = try JSONDecoder().decode(Card.self, from: JSONSerialization.data(withJSONObject: card))
        guard !c.headline.isEmpty, !c.body.isEmpty else { throw PackError.invalidCard(c.id, "empty text") }
        return c
    }

    /// One correction on one card: nil if its old words aren't there exactly once.
    static func edit(_ card: [String: Any], _ c: Correction) -> [String: Any]? {
        var card = card
        let parts = c.where.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        let place = (parts.first ?? "").lowercased(), label = parts.count > 1 ? parts[1] : ""

        /// Replace in whichever of these fields holds the words; they must occur once in all.
        func replace(in dict: inout [String: Any], _ fields: [String]) -> Bool {
            let hits = fields.flatMap { f in (dict[f] as? String).map { matches(c.old, in: $0) }.map { r in r.map { (f, $0) } } ?? [] }
            guard hits.count == 1, let (field, range) = hits.first, var text = dict[field] as? String else { return false }
            text.replaceSubrange(range, with: c.new); dict[field] = text
            return true
        }
        switch place {
        case "headline", "turn", "body", "meaning", "closing":
            return replace(in: &card, [place]) ? card : nil
        case "date":
            guard var d = card["date"] as? [String: Any], replace(in: &d, ["display"]) else { return nil }
            if let start = d["start"] as? Int, start > 0, year(c.old) == start, let new = year(c.new) { d["start"] = new }
            card["date"] = d; return card
        case "story", "picture":
            guard var story = card["story"] as? [[String: Any]],
                  let n = story.firstIndex(where: { ($0["label"] as? String)?.lowercased() == label.lowercased() }) else { return nil }
            if place == "story" { guard replace(in: &story[n], ["text"]) else { return nil } }
            else {
                guard var p = story[n]["picture"] as? [String: Any], replace(in: &p, ["description", "credit", "license"]) else { return nil }
                story[n]["picture"] = p
            }
            card["story"] = story; return card
        case "image", "drawing":
            guard var i = card[place] as? [String: Any], replace(in: &i, ["description", "credit", "license"]) else { return nil }
            card[place] = i; return card
        case "related":
            guard var r = card["related"] as? [[String: Any]], let n = r.firstIndex(where: { $0["id"] as? String == label }),
                  replace(in: &r[n], ["why"]) else { return nil }
            card["related"] = r; return card
        case "link", "source":
            // An address is changed everywhere the card uses it; a title only where it stands.
            var changed = false
            func walk(_ v: Any) -> Any {
                if let a = v as? [Any] { return a.map(walk) }
                if let d = v as? [String: Any] { return d.mapValues(walk) }
                if let s = v as? String, s == c.old { changed = true; return c.new }
                return v
            }
            for key in ["links", "sources", "experience", "image"] { if let v = card[key] { card[key] = walk(v) } }
            return changed ? card : nil
        default: return nil
        }
    }

    /// Where the words stand. Straight and curly quotation marks count as the same.
    private static func matches(_ words: String, in text: String) -> [Range<String.Index>] {
        guard !words.isEmpty else { return [] }
        func plain(_ s: String) -> [Character] {
            s.map { "‘’".contains($0) ? "'" : "“”".contains($0) ? "\"" : $0 == "\u{00A0}" ? " " : $0 }
        }
        let t = plain(text), w = plain(words)
        guard t.count >= w.count else { return [] }
        let at = Array(text.indices) + [text.endIndex]
        return (0...(t.count - w.count)).compactMap { i in
            t[i] == w[0] && t[i..<(i + w.count)].elementsEqual(w) ? at[i]..<at[i + w.count] : nil
        }
    }

    private static func year(_ s: String) -> Int? {
        s.range(of: #"\b\d{3,4}\b"#, options: .regularExpression).flatMap { Int(s[$0]) }
    }
}

// ==== LEGO END: 28 Corrections (Read the Answer, Prove, Apply) ====

// ==== LEGO START: 29 Packs in the Making (Stages, Record, Second Prompt) ====

/// A pack you asked for, from the first prompt to ready. Kept on the phone, so a
/// half-finished one waits in My Canon.
struct PackInTheMaking: Codable, Identifiable {
    enum Stage: String, Codable { case beingWritten, writing, lookingUp, secondOpinion, outForChecking, asking, ready }
    let packID: String
    var topic: String
    let count: Int
    let prompt: String?          // to copy again; nil once the pack is here
    let started: Date
    var stage: Stage
    var quotes: QuoteCheck?
    var writtenBy: String?       // the AI's own name for itself, from the pack
    var asked: AI?               // the one asked directly, last
    var askedAt: Date?
    var askedModel: AIModel?
    var firstID: Int?            // where its card numbers start, when it is written directly
    var shelved: Bool?           // you started reading without a check: it is in Packs, not waiting
    var rounds: Int?             // how often its writer has been asked
    var trouble: DirectError?    // why the last direct question didn't work
    var id: String { packID }
    /// Something is still to happen to it. A finished pack lives in the library, under Packs (owner, 2026-12-28).
    var isUnfinished: Bool {
        guard stage == .secondOpinion else { return stage != .ready }
        return shelved != true && PackRecord.load(packID)?.checks.isEmpty != false      // checked once: finished, even if you look at asking again
    }
}

/// Everything done to a pack after it was written, for whoever checks it next. The
/// reader is never shown a correction (owner, 2026-12-27); this file is the record.
struct PackRecord: Codable {
    struct Check: Codable {
        let date: Date
        let checkedBy: String?
        let clean: [String]
        let results: [AppliedCorrection]
        let fromVersion: Int, toVersion: Int
    }
    var packID: String
    var title: String
    var quotes: QuoteCheck?
    var checks: [Check] = []
    /// What the file said about itself, when the pack was written and checked elsewhere.
    var credits: PackCredits?

    static func folder(_ packID: String) -> URL { PackStore.root.appendingPathComponent("records/\(packID)", isDirectory: true) }
    static func load(_ packID: String) -> PackRecord? {
        KeptFile.load(PackRecord.self, folder(packID).appendingPathComponent("record.json"))
    }
    func save() throws {
        let dir = Self.folder(packID)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let e = JSONEncoder.iso; e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try KeptFile.save(e.encode(self), dir.appendingPathComponent("record.json"))
        Task { @MainActor in PackStore.changed?() }
    }
    /// Two records of one pack, from two devices: every check of both, each once.
    static func joined(_ a: PackRecord, _ b: PackRecord) -> PackRecord {
        var out = a
        func name(_ c: Check) -> String { "\(Int(c.date.timeIntervalSince1970)) \(c.checkedBy ?? "")" }
        let have = Set(a.checks.map(name))
        out.checks = (a.checks + b.checks.filter { !have.contains(name($0)) }).sorted { name($0) < name($1) }
        if (b.quotes?.items.count ?? -1) > (a.quotes?.items.count ?? -1) { out.quotes = b.quotes }
        out.credits = a.credits ?? b.credits
        return out
    }
    static func originalURL(_ packID: String) -> URL { folder(packID).appendingPathComponent("cards-as-written.json") }

    /// The cards exactly as they arrived, kept once, before the first correction.
    static func keepOriginal(_ cards: Data, packID: String) throws {
        let f = originalURL(packID)
        guard !FileManager.default.fileExists(atPath: f.path) else { return }
        try FileManager.default.createDirectory(at: folder(packID), withIntermediateDirectories: true)
        try cards.write(to: f, options: .atomic)
    }
}

enum Making {
    private static var url: URL { PackStore.root.appendingPathComponent("making.json") }
    static func all() -> [PackInTheMaking] {
        KeptFile.load([PackInTheMaking].self, url) ?? []
    }
    static func save(_ packs: [PackInTheMaking]) { try? KeptFile.save(JSONEncoder.iso.encode(packs), url) }

    /// The newest installed version of a pack, and its cards as plain JSON.
    static func installed(_ packID: String) -> (pack: InstalledPack, cards: [[String: Any]], raw: Data)? {
        guard let p = PackStore.installed().filter({ $0.packID == packID }).max(by: { $0.version < $1.version }),
              let raw = try? Data(contentsOf: PackStore.contentDir(p.id).appendingPathComponent("cards.json")),
              let cards = (try? JSONSerialization.jsonObject(with: raw) as? [String: Any])?["cards"] as? [[String: Any]] else { return nil }
        return (p, cards, raw)
    }

    /// Apply an answer to an installed pack. The corrected cards go in as the pack's next
    /// version, through the same checks as any pack; the record keeps the rest.
    @discardableResult
    static func apply(_ answer: CheckAnswer, to packID: String, library: [Card], reader: PageReader,
                      progress: @Sendable (Int, Int) -> Void = { _, _ in }) async throws -> PackRecord.Check {
        guard let have = installed(packID) else { throw PackError.missing("cards.json") }
        let (cards, results) = await Corrections.apply(answer, to: have.cards, reader: reader, progress: progress)
        try PackRecord.keepOriginal(have.raw, packID: packID)
        var version = have.pack.version
        if results.contains(where: { $0.outcome.isApplied }) {
            version += 1
            let staged = try rebuild(have.pack, cards: cards, version: version)
            let preview = try PackStore.stage(staged, against: library)
            try? FileManager.default.removeItem(at: staged)
            try PackStore.commit(preview, applyRevisions: true)
        }
        let check = PackRecord.Check(date: Date(), checkedBy: answer.checked_by, clean: answer.clean ?? [], results: results,
                                     fromVersion: have.pack.version, toVersion: version)
        var record = PackRecord.load(packID) ?? PackRecord(packID: packID, title: have.pack.title)
        record.checks.append(check)
        try record.save()
        return check
    }

    private static func rebuild(_ pack: InstalledPack, cards: [[String: Any]], version: Int) throws -> URL {
        let folder = PackStore.contentDir(pack.id).appendingPathComponent("assets")
        let assets = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted().map {
            (name: "assets/\($0)", data: try Data(contentsOf: folder.appendingPathComponent($0)))
        }
        return try write(cards: cards, assets: assets, packID: pack.packID, version: version, title: pack.title, producer: "MicroDoc, corrected")
    }

    /// A pack file with its manifest and checksums, ready to be staged like any other.
    static func write(cards: [[String: Any]], assets: [(name: String, data: Data)], packID: String, version: Int, title: String, producer: String) throws -> URL {
        let files = [(name: "cards.json", data: try JSONSerialization.data(withJSONObject: ["cards": cards], options: [.sortedKeys, .withoutEscapingSlashes]))] + assets
        let manifest = PackManifest(schema: "microdoc-pack-1", pack_id: packID, pack_version: version, title: title,
                                    created_at: ISO8601DateFormatter().string(from: Date()), producer: producer,
                                    counts: ["cards": cards.count, "assets": files.count - 1],
                                    files: Dictionary(uniqueKeysWithValues: files.map { ($0.name, .init(sha256: Hash.sha256($0.data), bytes: $0.data.count)) }))
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).microdoc")
        try StoredZip.write([("manifest.json", try JSONEncoder().encode(manifest))] + files, to: out)
        return out
    }
}

// ==== LEGO END: 29 Packs in the Making (Stages, Record, Second Prompt) ====
