//  PackFormat.swift — what a pack's file is, and the one reader for it: the app adds packs
//  with it, and the page Messages and Mail show for a pack (MicroDocPreview) reads with it too.

import Foundation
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
    /// Who wrote and checked it, in a file saved from MicroDoc: whoever gets it starts reading
    /// instead of having it checked all over again.
    var credits: PackCredits? = nil
}

/// Names only, and only as the file tells them.
struct PackCredits: Codable, Equatable {
    var writtenBy: String?
    var checkedBy: [String] = []
    var saidByFile: Bool? = nil      // these names came with the file; nothing here can vouch for them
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

    /// Only manifest.json, cards.json and assets/<plain name>.<jpg|jpeg|png|svg> are allowed. An SVG is
    /// only ever read by LineDrawing, and must be a drawing it knows (PackStore.stage).
    static func isSafe(_ name: String) -> Bool {
        if name == "manifest.json" || name == "cards.json" { return true }
        guard name.hasPrefix("assets/") else { return false }
        let file = String(name.dropFirst(7))
        return file.range(of: #"^[A-Za-z0-9._-]{1,120}\.(jpg|jpeg|png|svg)$"#, options: .regularExpression) != nil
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
