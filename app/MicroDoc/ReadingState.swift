//  ReadingState.swift — the owner's personal state. Kept apart from content,
//  keyed only by stable card IDs, written atomically.

import Foundation

// ==== LEGO START: 4 Reading State (Read Marks, Position, Atomic Persistence) ====

struct ReadingState: Codable {
    struct Mark: Codable { var firstRead: Date; var lastRead: Date; var views: Int }

    var schema = "microdoc-reading-0.1"
    var read: [String: Mark] = [:]      // card ID → read mark (reached the end; never "learned")
    var lastCardID: String?
    /// Seed for the varied reading order; fixed once so the order is stable between launches.
    var orderSeed: UInt64?
    /// Marks you cleared ("mark unread"), kept so reading history is never lost.
    var cleared: [String: [Mark]]? = nil
    /// Subjects whose first page you saw but whose story you didn't finish (deep cards).
    /// "Read" (above) means you reached the last page.
    var seen: [String: Date]? = nil
    /// Cards you had read that were corrected since: unread again, and marked Updated
    /// until you have seen them once.
    var updated: Set<String>? = nil
    /// "What do you remember?": how many times each finished subject has come back,
    /// and when last. No score is kept, ever; only when to ask again.
    struct Recall: Codable { var step: Int; var last: Date }
    var recall: [String: Recall]? = nil
    /// Gaps before a finished subject returns: days, then weeks, then months
    /// (docs/research/MEMORY_BRIEF.md; even gaps work about as well as growing ones).
    static let recallGapsDays: [Double] = [3, 10, 30, 90, 270]
    /// Seconds spent reading, by local day ("2026-12-07"). A plain record: no goals.
    var readingSeconds: [String: Double]? = nil
    /// The most a single pause between page turns can count for, so an app left open
    /// on the nightstand adds a minute and a half, not an hour.
    static let longestCountedPause: TimeInterval = 90

    /// A card counts as read once it has been on screen this long before you move on.
    static let readAfterSeconds: TimeInterval = 8
    /// A subject counts as seen once its first page has been on screen this long.
    static let seenAfterSeconds: TimeInterval = 3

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

    mutating func markSeen(_ id: String, at date: Date = Date()) {
        guard read[id] == nil else { return }
        var s = seen ?? [:]; if s[id] == nil { s[id] = date }; seen = s
    }

    mutating func markUnread(_ id: String) {
        seen?[id] = nil
        recall?[id] = nil          // unread again: its returns start over when you next finish it
        guard let m = read.removeValue(forKey: id) else { return }
        var c = cleared ?? [:]; c[id, default: []].append(m); cleared = c
    }

    mutating func markRead(_ id: String, at date: Date = Date()) {
        seen?[id] = nil
        updated?.remove(id)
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
