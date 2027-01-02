//  PackStore.swift — installed content lives here, separate from reading state.
//  Every pack the owner ever imported is kept unchanged (the ledger), extracted
//  beside it, and recorded in installed.json — the single atomic commit point.
//  The library that comes with the app is a pack too, but it is never copied out: it is
//  read where it lies, inside the app (owner, 2026-12-31).

import Foundation
import os

// ==== LEGO START: 16 Pack Store (Installed Ledger, Load, Stage, Commit) ====

struct InstalledPack: Codable, Identifiable {
    let packID: String
    let version: Int
    let title: String
    let fileSHA256: String
    let installedAt: Date
    let cardIDs: [String]
    let acceptedRevisions: [String]
    let skipped: [String]
    var id: String { "\(packID)@\(version)" }
}

/// What importing a pack would do — shown to the owner before anything changes.
struct ImportPreview: Identifiable {
    let id = UUID()
    let manifest: PackManifest
    let stagedFile: URL
    let fileSHA256: String
    let cards: [Card]
    let newCards: [Card]
    let identical: [Card]
    let revisions: [Card]
    let conflicts: [Card]
    let alreadyInstalled: Bool
}

enum PackStore {
    static var root: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Library", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    static var ledgerURL: URL { root.appendingPathComponent("installed.json") }
    static func packFile(_ id: String) -> URL { root.appendingPathComponent("packs/\(id).microdoc") }
    static func contentDir(_ id: String) -> URL {
        if let b = builtIn, b.pack.id == id { return b.folder }
        return root.appendingPathComponent("content/\(id)", isDirectory: true)
    }

    /// The library that comes with the app: a folder inside it, made by tools/build_library.py.
    /// Nothing of it is stored on the phone a second time or goes into a backup, and a new
    /// version of the app simply brings a new one.
    static let builtIn: (pack: InstalledPack, cards: [Card], folder: URL)? = {
        guard let folder = Bundle.main.url(forResource: "Library", withExtension: nil),
              let md = try? Data(contentsOf: folder.appendingPathComponent("manifest.json")),
              let m = try? JSONDecoder().decode(PackManifest.self, from: md),
              let cd = try? Data(contentsOf: folder.appendingPathComponent("cards.json")),
              let cards = try? JSONDecoder().decode(CardsFile.self, from: cd).cards else {
            NSLog("MicroDoc: no library in the app"); return nil
        }
        return (InstalledPack(packID: m.pack_id, version: m.pack_version, title: m.title, fileSHA256: "", installedAt: .distantPast,
                              cardIDs: cards.map(\.id), acceptedRevisions: [], skipped: []), cards, folder)
    }()

    /// By its key; a corrected pack has a new version, so an old key still finds it.
    static func installed(_ key: String) -> InstalledPack? {
        let all = installed(), id = key.split(separator: "@").first.map(String.init)
        return all.first { $0.id == key } ?? all.filter { $0.packID == id }.max { $0.version < $1.version }
    }

    /// Every pack there is: the added ones in the order they came, then the library itself,
    /// so that it wins when a card is the same in both.
    static func installed() -> [InstalledPack] { added() + (builtIn.map { [$0.pack] } ?? []) }

    /// The packs you added. Only these are stored and listed in installed.json.
    private static func added() -> [InstalledPack] { ledger().filter { $0.packID != Library.seedPackID } }

    private static func ledger() -> [InstalledPack] {
        if let list = KeptFile.load([InstalledPack].self, ledgerURL) { return list }
        // No list, or a damaged one, now set aside: the packs themselves say what was there.
        let found = packsFound()
        if !found.isEmpty { try? saveLedger(found) }
        return found
    }

    /// The added packs that lie complete on the phone: the untouched file and its unpacked
    /// cards. An interrupted import never gets that far (see commit).
    private static func packsFound() -> [InstalledPack] {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: root.appendingPathComponent("packs"), includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { file -> InstalledPack? in
            let key = file.deletingPathExtension().lastPathComponent
            guard file.pathExtension == "microdoc", let md = (try? StoredZip(url: file))?.bytes("manifest.json"),
                  let m = try? JSONDecoder().decode(PackManifest.self, from: md), key == "\(m.pack_id)@\(m.pack_version)", m.pack_id != Library.seedPackID,
                  let cd = try? Data(contentsOf: contentDir(key).appendingPathComponent("cards.json")),
                  let cards = try? JSONDecoder().decode(CardsFile.self, from: cd).cards,
                  let whole = try? Data(contentsOf: file, options: .alwaysMapped) else { return nil }
            let when = (try? fm.attributesOfItem(atPath: file.path)[.creationDate]) as? Date
            return InstalledPack(packID: m.pack_id, version: m.pack_version, title: m.title, fileSHA256: Hash.sha256(whole),
                                 installedAt: when ?? Date(), cardIDs: cards.map(\.id), acceptedRevisions: [], skipped: [])
        }.sorted { $0.installedAt < $1.installedAt }
    }

    private static func saveLedger(_ packs: [InstalledPack]) throws {
        try KeptFile.save(JSONEncoder.iso.encode(packs), ledgerURL)
    }

    /// The cards an installed pack brings: those it holds minus the ones declined or in
    /// conflict when it was added. Nil if its content can't be read.
    private static func cards(of pack: InstalledPack) -> [Card]? {
        if let b = builtIn, b.pack.id == pack.id { return b.cards }
        guard let d = try? Data(contentsOf: contentDir(pack.id).appendingPathComponent("cards.json")),
              let cards = try? JSONDecoder().decode(CardsFile.self, from: d).cards else { return nil }
        let skipped = Set(pack.skipped)
        return cards.filter { !skipped.contains($0.id) }
    }

    /// Until 2026-12-31 the library was unpacked beside the added packs, a second copy of some
    /// 500 MB. Strike it from the list; the sweep that follows takes the files. Reading marks
    /// and added packs are kept elsewhere and are not touched.
    static func letGoOfOldCopy() {
        guard builtIn != nil, ledger().count > added().count else { return }
        try? saveLedger(added())
    }

    /// Keep only the newest version of each added pack, and let go of one once the library
    /// carries every one of its cards, at the same revision or newer (owner, 2026-12-27: his
    /// commissioned packs become part of the whole).
    static func pruneSuperseded() {
        let all = added()
        var newest: [String: InstalledPack] = [:]
        for p in all where (newest[p.packID]?.version ?? Int.min) <= p.version { newest[p.packID] = p }
        var keep = all.filter { newest[$0.packID]?.id == $0.id }
        if !keep.isEmpty, let builtIn {
            let revision = Dictionary(builtIn.cards.map { ($0.id, $0.revision ?? 1) }, uniquingKeysWith: max)
            keep.removeAll { p in
                guard let own = cards(of: p) else { return false }
                return own.allSatisfy { (revision[$0.id] ?? 0) >= ($0.revision ?? 1) }
            }
        }
        guard keep.count < all.count else { return }
        do { try saveLedger(keep) } catch { return }
        sweepOrphans()
    }

    /// Remove whatever is not in the list: what an interrupted import left behind, and the
    /// library's old copy. Everything is first moved out of the way, which is instant, and
    /// then deleted in the background; what a closed app leaves of that goes the next time.
    static func sweepOrphans() {
        let keep = Set(ledger().map(\.id)), fm = FileManager.default, tmp = fm.temporaryDirectory, mark = "letting-go-"
        guard !KeptFile.isUnopened(ledgerURL) else { return }        // without the list, nothing is known to be left over
        func inside(_ d: URL) -> [URL] { (try? fm.contentsOfDirectory(at: d, includingPropertiesForKeys: nil)) ?? [] }
        var going = inside(tmp).filter { $0.lastPathComponent.hasPrefix(mark) }
        let orphans = ["content", "packs"].flatMap { inside(root.appendingPathComponent($0)) }
            .filter { !keep.contains($0.lastPathComponent.replacingOccurrences(of: ".microdoc", with: "")) }
        for url in orphans + inside(root.appendingPathComponent("staging")) {
            let aside = tmp.appendingPathComponent(mark + UUID().uuidString)
            do { try fm.moveItem(at: url, to: aside); going.append(aside) } catch { try? fm.removeItem(at: url) }
        }
        guard !going.isEmpty else { return }
        DispatchQueue.global(qos: .utility).async { [going] in for url in going { try? FileManager.default.removeItem(at: url) } }
    }

    // MARK: Load (merge installed packs in install order)

    private(set) static var imageURLs: [String: URL] = [:]
    /// The added pack a card on the phone comes from; nothing for the built-in library's own.
    private(set) static var addedPack: [String: InstalledPack] = [:]

    static func loadCards() -> [Card] {
        // Each card's newest revision wins (a later install wins a tie). Anything you
        // declined or that conflicted at import is in that pack's `skipped` list and
        // never loads, so this is the same result as accepting revisions pack by pack,
        // and it lets superseded versions of a pack be removed (pruneSuperseded).
        var byID: [String: (card: Card, dir: URL, pack: InstalledPack)] = [:]
        var order: [String] = []
        var images: [String: URL] = [:]
        for pack in installed() {
            let dir = contentDir(pack.id)
            guard let cards = cards(of: pack) else { continue }
            for c in cards {
                if let have = byID[c.id] {
                    if (c.revision ?? 1) >= (have.card.revision ?? 1) { byID[c.id] = (c, dir, pack) }
                } else {
                    order.append(c.id); byID[c.id] = (c, dir, pack)
                }
            }
        }
        for (c, dir, _) in byID.values {
            var files = [c.image.file, c.drawing?.file]
            files += (c.story ?? []).map { $0.picture?.file }
            for f in files.compactMap({ $0 }) { images[f] = dir.appendingPathComponent("assets/\(f)") }
        }
        imageURLs = images
        addedPack = byID.compactMapValues { $0.pack.packID == Library.seedPackID ? nil : $0.pack }
        return order.compactMap { byID[$0]?.card }
    }

    struct CardsFile: Codable { let cards: [Card] }

    // MARK: Stage (validate everything; change nothing)

    /// `replacing`: a pack from your own iCloud may take the place of one with the same number.
    static func stage(_ source: URL, against library: [Card], replacing: Bool = false) throws -> ImportPreview {
        let fm = FileManager.default
        let stagingDir = root.appendingPathComponent("staging", isDirectory: true)
        try? fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        let staged = stagingDir.appendingPathComponent(UUID().uuidString + ".microdoc")
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        do { try fm.copyItem(at: source, to: staged) } catch { throw PackError.unreadable }

        let zip = try StoredZip(url: staged)
        guard let mdata = zip.bytes("manifest.json"),
              let manifest = try? JSONDecoder().decode(PackManifest.self, from: mdata) else { throw PackError.missing("manifest.json") }
        guard manifest.schema == "microdoc-pack-1" else { throw PackError.schema(manifest.schema) }
        guard UUID(uuidString: manifest.pack_id) != nil, manifest.pack_version > 0 else { throw PackError.unsupported("bad pack id or version") }
        guard manifest.pack_id != Library.seedPackID else { throw PackError.unsupported("this is MicroDoc's own library, which comes with the app") }
        // Every listed file present and intact; nothing unlisted besides the manifest.
        for (name, entry) in manifest.files {
            guard StoredZip.isSafe(name) else { throw PackError.unsafePath(name) }
            guard let b = zip.bytes(name) else { throw PackError.missing(name) }
            guard b.count == entry.bytes, Hash.sha256(b) == entry.sha256 else { throw PackError.checksum(name) }
            if name.hasSuffix(".svg"), LineDrawing(String(decoding: b, as: UTF8.self)) == nil { throw PackError.unsupported("\(name.dropFirst(7)) isn\u{2019}t a drawing MicroDoc can read") }
        }
        for name in zip.entries.keys where name != "manifest.json" && manifest.files[name] == nil {
            throw PackError.unsafePath("unlisted \(name)")
        }
        guard let cdata = zip.bytes("cards.json") else { throw PackError.missing("cards.json") }
        let cards: [Card]
        do { cards = try JSONDecoder().decode(CardsFile.self, from: cdata).cards }
        catch { throw PackError.schema("cards.json: \(error.localizedDescription)") }
        try validate(cards, files: Set(manifest.files.keys))

        let fileSHA = Hash.sha256(try Data(contentsOf: staged, options: .alwaysMapped))
        let packKey = "\(manifest.pack_id)@\(manifest.pack_version)"
        if let existing = installed().first(where: { $0.id == packKey }), !replacing {
            if existing.fileSHA256 == fileSHA || sameContent(existing, manifest) {
                return ImportPreview(manifest: manifest, stagedFile: staged, fileSHA256: fileSHA, cards: cards,
                                     newCards: [], identical: cards, revisions: [], conflicts: [], alreadyInstalled: true)
            }
            throw PackError.changedSameVersion
        }
        // What a replaced pack brought itself is no conflict: it goes.
        let staying = replacing ? library.filter { addedPack[$0.id]?.packID.lowercased() != manifest.pack_id.lowercased() } : library
        let current = Dictionary(uniqueKeysWithValues: staying.map { ($0.id, $0) })
        var new: [Card] = [], same: [Card] = [], rev: [Card] = [], conflict: [Card] = []
        for c in cards {
            guard let old = current[c.id] else { new.append(c); continue }
            if Hash.content(old) == Hash.content(c) { same.append(c) }
            else if (c.revision ?? 1) > (old.revision ?? 1) { rev.append(c) }
            else { conflict.append(c) }
        }
        return ImportPreview(manifest: manifest, stagedFile: staged, fileSHA256: fileSHA, cards: cards,
                             newCards: new, identical: same, revisions: rev, conflicts: conflict, alreadyInstalled: false)
    }

    private static func validate(_ cards: [Card], files: Set<String>) throws {
        var seen = Set<String>()
        for c in cards {
            guard c.id.range(of: #"^MD\d{4,6}$"#, options: .regularExpression) != nil else { throw PackError.invalidCard(c.id, "bad id") }
            guard seen.insert(c.id).inserted else { throw PackError.invalidCard(c.id, "duplicate id") }
            guard !c.headline.isEmpty, !c.body.isEmpty else { throw PackError.invalidCard(c.id, "empty text") }
            if let f = c.image.file, !files.contains("assets/\(f)") { throw PackError.invalidCard(c.id, "image \(f) missing") }
            if let d = c.drawing?.file, !files.contains("assets/\(d)") { throw PackError.invalidCard(c.id, "drawing \(d) missing") }
            for b in c.story ?? [] {
                if let f = b.picture?.file, !files.contains("assets/\(f)") { throw PackError.invalidCard(c.id, "story picture \(f) missing") }
            }
            for s in c.sources where !s.url.hasPrefix("https://") { throw PackError.invalidCard(c.id, "source must be https") }
            for l in c.links ?? [] where !l.url.hasPrefix("https://") { throw PackError.invalidCard(c.id, "link must be https") }
            if let l = c.image.link, !l.hasPrefix("https://") { throw PackError.invalidCard(c.id, "image link must be https") }
            for x in c.experience ?? [] {
                guard ["apple_music", "youtube", "web"].contains(x.type), x.url.hasPrefix("https://") else {
                    throw PackError.invalidCard(c.id, "experience link not allowed")
                }
            }
        }
    }

    // MARK: Commit (atomic: the ledger write is the moment it becomes real)

    /// The untouched .microdoc is kept beside its unpacked content.
    /// `replacing`: this file takes the place of whatever is here of the same pack, a higher number included.
    static func commit(_ p: ImportPreview, applyRevisions: Bool, replacing: Bool = false) throws {
        if p.alreadyInstalled { discard(p); return }
        guard !KeptFile.isUnopened(ledgerURL) else { throw PackError.unreadable }
        let fm = FileManager.default
        let key = "\(p.manifest.pack_id)@\(p.manifest.pack_version)"
        let packDst = packFile(key), dir = contentDir(key)
        let partial = dir.deletingLastPathComponent().appendingPathComponent(key + ".partial", isDirectory: true)
        try fm.createDirectory(at: packDst.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.removeItem(at: partial)
        try fm.createDirectory(at: partial.appendingPathComponent("assets"), withIntermediateDirectories: true)
        let zip = try StoredZip(url: p.stagedFile)
        // Several files at once. Nothing counts until the whole folder is moved into place below.
        let names = Array(p.manifest.files.keys), failed = OSAllocatedUnfairLock<Error?>(initialState: nil)
        DispatchQueue.concurrentPerform(iterations: names.count) { i in
            do {
                guard let b = zip.bytes(names[i]) else { throw PackError.missing(names[i]) }
                try b.write(to: partial.appendingPathComponent(names[i]))
            } catch { failed.withLock { $0 = error } }
        }
        if let error = failed.withLock({ $0 }) { try? fm.removeItem(at: partial); throw error }
        // Everything is written. What was here under the same key goes only now, each in one exchange.
        func put(_ new: URL, at place: URL) throws {
            if fm.fileExists(atPath: place.path) { _ = try fm.replaceItemAt(place, withItemAt: new) } else { try fm.moveItem(at: new, to: place) }
        }
        do { try put(partial, at: dir); try put(p.stagedFile, at: packDst) } catch { try? fm.removeItem(at: partial); throw error }
        var packs = added().filter { $0.id != key && !(replacing && $0.packID.lowercased() == p.manifest.pack_id.lowercased()) }
        packs.append(InstalledPack(packID: p.manifest.pack_id, version: p.manifest.pack_version, title: p.manifest.title,
                                   fileSHA256: p.fileSHA256, installedAt: Date(), cardIDs: p.cards.map(\.id),
                                   acceptedRevisions: applyRevisions ? p.revisions.map(\.id) : [],
                                   skipped: p.conflicts.map(\.id) + (applyRevisions ? [] : p.revisions.map(\.id))))
        try saveLedger(packs)   // ← commit point
        pruneSuperseded()
        if replacing { sweepOrphans() }
        Task { @MainActor in changed?() }
    }

    /// Called when an added pack or its record has changed (CloudCopy listens).
    @MainActor static var changed: (() -> Void)?

    /// Take an added pack out, with its record. Never the built-in library.
    static func remove(packID: String) {
        guard packID != Library.seedPackID, !KeptFile.isUnopened(ledgerURL) else { return }
        do { try saveLedger(added().filter { $0.packID != packID }) } catch { return }
        try? FileManager.default.removeItem(at: PackRecord.folder(packID))
        sweepOrphans()
    }

    /// The very same files inside, whatever the manifest around them says.
    private static func sameContent(_ have: InstalledPack, _ m: PackManifest) -> Bool {
        guard let own = manifest(of: have) else { return false }
        return own.files.count == m.files.count && own.files.allSatisfy { m.files[$0.key]?.sha256 == $0.value.sha256 }
    }
    private static func manifest(of pack: InstalledPack) -> PackManifest? {
        (try? StoredZip(url: packFile(pack.id)))?.bytes("manifest.json").flatMap { try? JSONDecoder().decode(PackManifest.self, from: $0) }
    }

    /// The pack as a file of its own, named after it: the same cards and pictures, and the names
    /// of who wrote and checked it.
    static func fileToKeep(_ pack: InstalledPack, credits: PackCredits) throws -> URL {
        let zip = try StoredZip(url: packFile(pack.id))
        guard var m = manifest(of: pack) else { throw PackError.missing("manifest.json") }
        m.credits = credits
        var files: [(name: String, data: Data)] = [("manifest.json", try JSONEncoder().encode(m))]
        for name in m.files.keys.sorted() { guard let b = zip.bytes(name) else { throw PackError.missing(name) }; files.append((name, b)) }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pack-to-keep", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = pack.title.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters)).joined(separator: "-").prefix(80)
        let out = dir.appendingPathComponent((name.isEmpty ? "Pack" : String(name)) + ".microdoc")
        try StoredZip.write(files, to: out)
        return out
    }

    /// Let go of the working copy.
    static func discard(_ p: ImportPreview) { try? FileManager.default.removeItem(at: p.stagedFile) }
}

enum Hash {
    static func sha256(_ d: Data) -> String {
        SHA256Digest.hex(of: d)
    }
    /// Content identity for duplicate/revision detection (stable key order). A drawing kept as
    /// SVG is the same drawing as the PNG an older pack made of it.
    static func content(_ c: Card) -> String {
        let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]
        let text = String(decoding: (try? e.encode(c)) ?? Data(), as: UTF8.self)
        return sha256(Data(text.replacingOccurrences(of: #"("file":"[^"]+)\.svg""#, with: "$1.png\"", options: .regularExpression).utf8))
    }
}

import CryptoKit
enum SHA256Digest {
    static func hex(of d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }
}

// ==== LEGO END: 16 Pack Store (Installed Ledger, Load, Stage, Commit) ====
