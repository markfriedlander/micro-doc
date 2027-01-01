//  PackStore.swift — installed content lives here, separate from reading state.
//  Every pack the owner ever imported is kept unchanged (the ledger), extracted
//  beside it, and recorded in installed.json — the single atomic commit point.
//  The bundled library is itself a pack, installed through the same path.

import Foundation
import os
import UniformTypeIdentifiers

// ==== LEGO START: 15 Pack Format (Manifest, Stored-ZIP Reader) ====

extension UTType {
    static let microdocPack = UTType(exportedAs: "com.markfriedlander.microdoc.pack")
}

struct PackManifest: Codable {
    struct FileEntry: Codable { let sha256: String; let bytes: Int }
    let schema: String
    let pack_id: String
    let pack_version: Int
    let title: String
    let created_at: String
    let producer: String?
    let counts: [String: Int]?
    let files: [String: FileEntry]
}

enum PackError: LocalizedError {
    case unreadable, notZip, unsupported(String), unsafePath(String), missing(String)
    case checksum(String), tooLarge, schema(String), invalidCard(String, String), changedSameVersion
    var errorDescription: String? {
        switch self {
        case .unreadable: return "The file couldn't be read."
        case .notZip: return "This isn't a MicroDoc pack (not a valid archive)."
        case .unsupported(let s): return "Unsupported pack: \(s)."
        case .unsafePath(let p): return "The pack contains an unsafe file path (\(p)), so it was refused."
        case .missing(let f): return "The pack is incomplete: \(f) is missing."
        case .checksum(let f): return "The pack is damaged: \(f) doesn't match its checksum."
        case .tooLarge: return "The pack is larger than this app accepts."
        case .schema(let s): return "Unsupported pack format (\(s))."
        case .invalidCard(let id, let why): return "Card \(id) is invalid: \(why)."
        case .changedSameVersion: return "A different pack with this same name and version is already installed. It was refused rather than overwrite anything."
        }
    }
}

/// Minimal, strict reader for the pack format: a ZIP whose entries are *stored*
/// (uncompressed — images are already compressed). Anything else is refused.
struct StoredZip {
    let data: Data
    private(set) var entries: [String: Range<Int>] = [:]

    static let maxEntries = 5000
    static let maxBytes = 1_500_000_000

    init(url: URL) throws {
        guard let d = try? Data(contentsOf: url, options: .alwaysMapped) else { throw PackError.unreadable }
        guard d.count <= Self.maxBytes else { throw PackError.tooLarge }
        data = d
        try parse()
    }

    private func u16(_ o: Int) -> Int { Int(data[o]) | Int(data[o + 1]) << 8 }
    private func u32(_ o: Int) -> Int { u16(o) | u16(o + 2) << 16 }

    private mutating func parse() throws {
        let n = data.count
        guard n >= 22 else { throw PackError.notZip }
        var eocd = -1
        var i = n - 22
        while i >= max(0, n - 65_557) { if u32(i) == 0x06054b50 { eocd = i; break }; i -= 1 }
        guard eocd >= 0 else { throw PackError.notZip }
        let count = u16(eocd + 10), cdOffset = u32(eocd + 16)
        guard count <= Self.maxEntries, cdOffset < n else { throw PackError.unsupported("too many entries or ZIP64") }
        var p = cdOffset
        for _ in 0..<count {
            guard p + 46 <= n, u32(p) == 0x02014b50 else { throw PackError.notZip }
            let method = u16(p + 10), csize = u32(p + 20), usize = u32(p + 24)
            let nlen = u16(p + 28), elen = u16(p + 30), clen = u16(p + 32), local = u32(p + 42)
            guard p + 46 + nlen <= n, let name = String(data: data[(p + 46)..<(p + 46 + nlen)], encoding: .utf8)
            else { throw PackError.notZip }
            guard method == 0, csize == usize else { throw PackError.unsupported("compressed entries") }
            guard Self.isSafe(name) else { throw PackError.unsafePath(name) }
            guard local + 30 <= n, u32(local) == 0x04034b50 else { throw PackError.notZip }
            let start = local + 30 + u16(local + 26) + u16(local + 28)
            guard start + usize <= n else { throw PackError.notZip }
            guard entries[name] == nil else { throw PackError.unsafePath("duplicate \(name)") }
            entries[name] = start..<(start + usize)
            p += 46 + nlen + elen + clen
        }
    }

    /// Only manifest.json, cards.json and assets/<plain name>.<jpg|jpeg|png> are allowed.
    static func isSafe(_ name: String) -> Bool {
        if name == "manifest.json" || name == "cards.json" { return true }
        guard name.hasPrefix("assets/") else { return false }
        let file = String(name.dropFirst(7))
        return file.range(of: #"^[A-Za-z0-9._-]{1,120}\.(jpg|jpeg|png)$"#, options: .regularExpression) != nil
            && !file.hasPrefix(".")
    }

    func bytes(_ name: String) -> Data? { entries[name].map { data.subdata(in: $0) } }

    /// Write a pack this reader accepts: every entry stored, nothing compressed.
    static func write(_ files: [(name: String, data: Data)], to url: URL) throws {
        var out = Data(), directory = Data()
        func le(_ v: Int, _ bytes: Int) -> Data { Data((0..<bytes).map { UInt8(truncatingIfNeeded: v >> (8 * $0)) }) }
        for f in files {
            let name = Data(f.name.utf8), crc = Int(crc32(f.data)), offset = out.count
            // version, UTF-8 names, stored, 1 January 1980 00:00, checksum, sizes, lengths
            let common = le(20, 2) + le(0x0800, 2) + le(0, 2) + le(0, 2) + le(0x21, 2) + le(crc, 4)
                       + le(f.data.count, 4) + le(f.data.count, 4) + le(name.count, 2) + le(0, 2)
            out += le(0x04034b50, 4) + common + name + f.data
            directory += le(0x02014b50, 4) + le(20, 2) + common + le(0, 2) + le(0, 2) + le(0, 2) + le(0, 4) + le(offset, 4) + name
        }
        let start = out.count
        out += directory
        out += le(0x06054b50, 4) + le(0, 2) + le(0, 2) + le(files.count, 2) + le(files.count, 2) + le(directory.count, 4) + le(start, 4) + le(0, 2)
        try out.write(to: url, options: .atomic)
    }

    private static let crcTable: [UInt32] = (0..<256).map { i in (0..<8).reduce(UInt32(i)) { c, _ in c & 1 == 1 ? 0xEDB88320 ^ (c >> 1) : c >> 1 } }
    private static func crc32(_ d: Data) -> UInt32 {
        ~d.reduce(~UInt32(0)) { crcTable[Int(($0 ^ UInt32($1)) & 0xFF)] ^ ($0 >> 8) }
    }
}

// ==== LEGO END: 15 Pack Format (Manifest, Stored-ZIP Reader) ====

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
    static func contentDir(_ id: String) -> URL { root.appendingPathComponent("content/\(id)", isDirectory: true) }

    /// By its key; a corrected pack has a new version, so an old key still finds it.
    static func installed(_ key: String) -> InstalledPack? {
        let all = installed(), id = key.split(separator: "@").first.map(String.init)
        return all.first { $0.id == key } ?? all.filter { $0.packID == id }.max { $0.version < $1.version }
    }

    static func installed() -> [InstalledPack] {
        guard let d = try? Data(contentsOf: ledgerURL) else { return [] }
        return (try? JSONDecoder.iso.decode([InstalledPack].self, from: d)) ?? []
    }

    private static func saveLedger(_ packs: [InstalledPack]) throws {
        try JSONEncoder.iso.encode(packs).write(to: ledgerURL, options: .atomic)
    }

    /// The cards an installed pack brings: those it holds minus the ones declined or in
    /// conflict when it was added. Nil if its content can't be read.
    private static func cards(of pack: InstalledPack) -> [Card]? {
        guard let d = try? Data(contentsOf: contentDir(pack.id).appendingPathComponent("cards.json")),
              let cards = try? JSONDecoder().decode(CardsFile.self, from: d).cards else { return nil }
        let skipped = Set(pack.skipped)
        return cards.filter { !skipped.contains($0.id) }
    }

    /// Keep only the newest installed version of each pack (the library ships as one
    /// pack whose every update used to stay installed beside the last), and let go of an
    /// added pack once the built-in library carries every one of its cards, at the same
    /// revision or newer (owner, 2026-12-27: his commissioned packs become part of the whole).
    static func pruneSuperseded() {
        let all = installed()
        var newest: [String: InstalledPack] = [:]
        for p in all where (newest[p.packID]?.version ?? Int.min) <= p.version { newest[p.packID] = p }
        var keep = all.filter { newest[$0.packID]?.id == $0.id }
        if keep.contains(where: { $0.packID != Library.seedPackID }),
           let seed = newest[Library.seedPackID], let builtIn = cards(of: seed) {
            let revision = Dictionary(builtIn.map { ($0.id, $0.revision ?? 1) }, uniquingKeysWith: max)
            keep.removeAll { p in
                guard p.packID != Library.seedPackID, let own = cards(of: p) else { return false }
                return own.allSatisfy { (revision[$0.id] ?? 0) >= ($0.revision ?? 1) }
            }
        }
        guard keep.count < all.count else { return }
        do { try saveLedger(keep) } catch { return }
        sweepOrphans()
    }

    /// Remove anything an interrupted import left behind (not in the ledger).
    static func sweepOrphans() {
        // The built-in library's original no longer needs keeping (the app carries it).
        for p in installed() where p.packID == Library.seedPackID { try? FileManager.default.removeItem(at: packFile(p.id)) }
        let keep = Set(installed().map(\.id))
        let fm = FileManager.default
        for sub in ["content", "packs"] {
            let dir = root.appendingPathComponent(sub)
            for name in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] {
                let base = name.replacingOccurrences(of: ".microdoc", with: "")
                if !keep.contains(base) { try? fm.removeItem(at: dir.appendingPathComponent(name)) }
            }
        }
        try? fm.removeItem(at: root.appendingPathComponent("staging"))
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

    /// `builtIn`: the library inside the app. iOS has already checked the app's signature, so
    /// it is read where it lies, neither copied nor hashed again (on the iPhone XR that took
    /// most of 18 s at the first opening, and 7 s at every one after; 2026-12-31).
    static func stage(_ source: URL, against library: [Card], builtIn: Bool = false) throws -> ImportPreview {
        let fm = FileManager.default
        let stagingDir = root.appendingPathComponent("staging", isDirectory: true)
        try? fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        let staged = builtIn ? source : stagingDir.appendingPathComponent(UUID().uuidString + ".microdoc")
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        if !builtIn { do { try fm.copyItem(at: source, to: staged) } catch { throw PackError.unreadable } }

        let zip = try StoredZip(url: staged)
        guard let mdata = zip.bytes("manifest.json"),
              let manifest = try? JSONDecoder().decode(PackManifest.self, from: mdata) else { throw PackError.missing("manifest.json") }
        guard manifest.schema == "microdoc-pack-1" else { throw PackError.schema(manifest.schema) }
        guard UUID(uuidString: manifest.pack_id) != nil, manifest.pack_version > 0 else { throw PackError.unsupported("bad pack id or version") }
        // Every listed file present and intact; nothing unlisted besides the manifest.
        for (name, entry) in manifest.files {
            guard StoredZip.isSafe(name) else { throw PackError.unsafePath(name) }
            guard let r = zip.entries[name] else { throw PackError.missing(name) }
            guard r.count == entry.bytes else { throw PackError.checksum(name) }
            guard builtIn || zip.bytes(name).map(Hash.sha256) == entry.sha256 else { throw PackError.checksum(name) }
        }
        for name in zip.entries.keys where name != "manifest.json" && manifest.files[name] == nil {
            throw PackError.unsafePath("unlisted \(name)")
        }
        guard let cdata = zip.bytes("cards.json") else { throw PackError.missing("cards.json") }
        let cards: [Card]
        do { cards = try JSONDecoder().decode(CardsFile.self, from: cdata).cards }
        catch { throw PackError.schema("cards.json: \(error.localizedDescription)") }
        try validate(cards, files: Set(manifest.files.keys))

        // The manifest lists every file's checksum, so its own stands for the whole library.
        let fileSHA = Hash.sha256(builtIn ? mdata : try Data(contentsOf: staged, options: .alwaysMapped))
        let packKey = "\(manifest.pack_id)@\(manifest.pack_version)"
        if let existing = installed().first(where: { $0.id == packKey }) {
            if existing.fileSHA256 == fileSHA {
                return ImportPreview(manifest: manifest, stagedFile: staged, fileSHA256: fileSHA, cards: cards,
                                     newCards: [], identical: cards, revisions: [], conflicts: [], alreadyInstalled: true)
            }
            throw PackError.changedSameVersion
        }
        let current = Dictionary(uniqueKeysWithValues: library.map { ($0.id, $0) })
        var new: [Card] = [], same: [Card] = [], rev: [Card] = [], conflict: [Card] = []
        for c in cards {
            guard let old = current[c.id] else { new.append(c); continue }
            if Hash.content(old) == Hash.content(c) { same.append(c) }
            else if (c.revision ?? 1) > (old.revision ?? 1) { rev.append(c) }
            // The built-in library replaces its own earlier cards whatever they said. Calling that a conflict
            // skipped them, and with the old library gone they vanished (216 cards, found 2026-12-31).
            else if manifest.pack_id == Library.seedPackID, addedPack[c.id] == nil { same.append(c) }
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

    /// `keepOriginal`: keep the untouched .microdoc beside its unpacked content. The
    /// built-in library passes false: the app already carries it, and a second copy
    /// doubled MicroDoc's storage (owner, 2026-12-07).
    static func commit(_ p: ImportPreview, applyRevisions: Bool, keepOriginal: Bool = true) throws {
        if p.alreadyInstalled { discard(p); return }
        let fm = FileManager.default
        let key = "\(p.manifest.pack_id)@\(p.manifest.pack_version)"
        let packDst = packFile(key), dir = contentDir(key)
        let partial = dir.deletingLastPathComponent().appendingPathComponent(key + ".partial", isDirectory: true)
        try fm.createDirectory(at: packDst.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.removeItem(at: partial); try? fm.removeItem(at: dir); try? fm.removeItem(at: packDst)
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
        try fm.moveItem(at: partial, to: dir)
        if keepOriginal { try fm.moveItem(at: p.stagedFile, to: packDst) } else { discard(p) }
        var ledger = installed()
        ledger.append(InstalledPack(packID: p.manifest.pack_id, version: p.manifest.pack_version, title: p.manifest.title,
                                    fileSHA256: p.fileSHA256, installedAt: Date(), cardIDs: p.cards.map(\.id),
                                    acceptedRevisions: applyRevisions ? p.revisions.map(\.id) : [],
                                    skipped: p.conflicts.map(\.id) + (applyRevisions ? [] : p.revisions.map(\.id))))
        try saveLedger(ledger)   // ← commit point
        pruneSuperseded()
    }


    /// Let go of the working copy; never the library inside the app, which has none.
    static func discard(_ p: ImportPreview) {
        guard !p.stagedFile.path.hasPrefix(Bundle.main.bundlePath) else { return }
        try? FileManager.default.removeItem(at: p.stagedFile)
    }

    /// The pack's name and version, without opening anything else in it.
    static func manifest(of url: URL) -> PackManifest? {
        (try? StoredZip(url: url))?.bytes("manifest.json").flatMap { try? JSONDecoder().decode(PackManifest.self, from: $0) }
    }
}

enum Hash {
    static func sha256(_ d: Data) -> String {
        SHA256Digest.hex(of: d)
    }
    /// Content identity for duplicate/revision detection (stable key order).
    static func content(_ c: Card) -> String {
        let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]
        return sha256((try? e.encode(c)) ?? Data())
    }
}

import CryptoKit
enum SHA256Digest {
    static func hex(of d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }
}

// ==== LEGO END: 16 Pack Store (Installed Ledger, Load, Stage, Commit) ====
