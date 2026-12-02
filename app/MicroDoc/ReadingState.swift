//  ReadingState.swift — the owner's personal state. Kept apart from content,
//  keyed only by stable card IDs, written atomically.

import Foundation

// ==== LEGO START: 4 Reading State (Read Marks, Position, Atomic Persistence) ====

struct ReadingState: Codable {
    struct Mark: Codable { var firstRead: Date; var lastRead: Date; var views: Int }

    var schema = "microdoc-reading-0.1"
    var read: [String: Mark] = [:]      // card ID → read mark ("seen", never "learned")
    var lastCardID: String?
    /// Seed for the varied reading order; fixed once so the order is stable between launches.
    var orderSeed: UInt64?
    /// Marks you cleared ("mark unread"), kept so reading history is never lost.
    var cleared: [String: [Mark]]? = nil

    /// A card counts as read once it has been on screen this long before you move on.
    static let readAfterSeconds: TimeInterval = 8

    static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("reading-state.json")
    }

    static func load() -> ReadingState {
        guard let data = try? Data(contentsOf: fileURL) else { return ReadingState() }
        return (try? JSONDecoder.iso.decode(ReadingState.self, from: data)) ?? ReadingState()
    }

    func save() {
        do {
            let data = try JSONEncoder.iso.encode(self)
            try data.write(to: Self.fileURL, options: .atomic)
        } catch {
            NSLog("MicroDoc: reading state save failed — %@", "\(error)")
        }
    }

    mutating func markUnread(_ id: String) {
        guard let m = read.removeValue(forKey: id) else { return }
        var c = cleared ?? [:]; c[id, default: []].append(m); cleared = c
    }

    mutating func markRead(_ id: String, at date: Date = Date()) {
        if var m = read[id] {
            m.lastRead = date; m.views += 1; read[id] = m
        } else {
            read[id] = Mark(firstRead: date, lastRead: date, views: 1)
        }
    }
}

extension JSONEncoder {
    static let iso: JSONEncoder = {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys]; return e
    }()
}
extension JSONDecoder {
    static let iso: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()
}

// ==== LEGO END: 4 Reading State (Read Marks, Position, Atomic Persistence) ====
