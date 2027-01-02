//  ReadingState.swift — the owner's personal state. Kept apart from content,
//  keyed only by stable card IDs, written atomically.

import Foundation
import os

// ==== LEGO START: 4 Reading State (Read Marks, Position, Atomic Persistence) ====

struct ReadingState: Codable {
    struct Mark: Codable, Equatable { var firstRead: Date; var lastRead: Date; var views: Int }

    var schema = "microdoc-reading-0.1"
    var read: [String: Mark] = [:]      // card ID → read mark (reached the end; never "learned")
    var lastCardID: String?
    /// Seed for the varied reading order; fixed once so the order is stable between launches.
    var orderSeed: UInt64?
    /// Marks you cleared ("mark unread"), kept so reading history is never lost.
    var cleared: [String: [Mark]]? = nil
    /// When you marked it unread, until it is read again: what the Watch read before that, and tells only now, is over.
    var unreadSince: [String: Date]? = nil
    /// Subjects whose first page you saw but whose story you didn't finish (deep cards).
    /// "Read" (above) means you reached the last page.
    var seen: [String: Date]? = nil
    /// Cards you had read that were corrected since: unread again, and marked Updated
    /// until you have seen them once.
    var updated: Set<String>? = nil
    /// "What do you remember?": how many times each finished subject has come back,
    /// and when last. No score is kept, ever; only when to ask again.
    struct Recall: Codable, Equatable { var step: Int; var last: Date }
    var recall: [String: Recall]? = nil
    /// Gaps before a finished subject returns: days, then weeks, then months
    /// (docs/research/MEMORY_BRIEF.md; even gaps work about as well as growing ones).
    static let recallGapsDays: [Double] = [3, 10, 30, 90, 270]
    /// Seconds spent reading, by local day ("2026-12-07"). A plain record: no goals.
    var readingSeconds: [String: Double]? = nil
    /// The part of readingSeconds that was read on your other devices (Combining.swift).
    var othersSeconds: [String: Double]? = nil
    /// Cards you did something to since the notes for your other devices were last brought up to
    /// date. Nil as long as there are no such notes: iCloud was never turned on.
    var touched: Set<String>? = nil
    /// This device's name in those notes. Kept here too, so that it stays the same device if they are lost.
    var notesName: String? = nil
    /// When you last chose Start fresh.
    var startedFresh: Date? = nil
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
        KeptFile.load(ReadingState.self, fileURL) ?? ReadingState()
    }

    func save() {
        do {
            let data = try JSONEncoder.iso.encode(self)
            try KeptFile.save(data, Self.fileURL)
        } catch {
            NSLog("MicroDoc: reading state save failed — %@", "\(error)")
        }
    }

    mutating func markSeen(_ id: String, at date: Date = Date()) {
        guard read[id] == nil, seen?[id] == nil else { return }
        seen = (seen ?? [:]).merging([id: date.wholeSecond]) { a, _ in a }
        touched?.insert(id)
    }

    mutating func markUnread(_ id: String, at date: Date = Date()) {
        touched?.insert(id)
        unreadSince = (unreadSince ?? [:]).merging([id: date.wholeSecond]) { $1 }
        seen?[id] = nil
        recall?[id] = nil          // unread again: its returns start over when you next finish it
        guard let m = read.removeValue(forKey: id) else { return }
        var c = cleared ?? [:]; c[id, default: []].append(m); cleared = c
    }

    mutating func markRead(_ id: String, at date: Date = Date()) {
        let date = date.wholeSecond
        touched?.insert(id)
        seen?[id] = nil
        unreadSince?[id] = nil
        updated?.remove(id)
        if var m = read[id] {
            m.lastRead = date; m.views += 1; read[id] = m
        } else {
            read[id] = Mark(firstRead: date, lastRead: date, views: 1)
        }
    }

    /// Something you read or saw on the Watch, perhaps a while ago. True if it was news. The same letter can come
    /// twice; and what you did here since (marked unread, Start fresh) wins over it.
    mutating func hear(_ id: String, read isRead: Bool, at t: Date) -> Bool {
        guard read[id] == nil, max(startedFresh ?? .distantPast, unreadSince?[id] ?? .distantPast) < t, !(cleared?[id] ?? []).contains(where: { $0.lastRead >= t }) else { return false }
        if isRead { markRead(id, at: t); return true }
        guard seen?[id] == nil else { return false }
        markSeen(id, at: t); return true
    }

    /// The subject came back and you lifted the veil: on to the next, longer gap.
    mutating func markReturned(_ id: String, at date: Date = Date()) {
        recall = (recall ?? [:]).merging([id: Recall(step: (recall?[id]?.step ?? 0) + 1, last: date.wholeSecond)]) { _, new in new }
        touched?.insert(id)
    }

    /// Corrected since you read it (unread again, and it says Updated), or seen since.
    mutating func setUpdated(_ id: String, _ on: Bool) {
        guard (updated?.contains(id) ?? false) != on else { return }
        if on { updated = (updated ?? []).union([id]) } else { updated?.remove(id) }
        touched?.insert(id)
    }
}

extension Date {
    /// Marks are kept to the second, as their file writes them, so that the same moment is the
    /// same on every device.
    var wholeSecond: Date { Date(timeIntervalSince1970: timeIntervalSince1970.rounded(.down)) }
}

extension JSONEncoder {
    static let iso: JSONEncoder = {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys]; return e
    }()
}
extension JSONDecoder {
    static let iso: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()
}

/// The files that hold what is yours: reading marks, the list of added packs, packs in the
/// making, check records. A file that can't be read is never taken for an empty one, because
/// the next save would then write over it (Studio, 2026-12-31). A damaged file is set aside
/// under a new name. One that is there but can't be opened is left alone, and nothing is
/// saved over it until it has been read.
enum KeptFile {
    private static let unopened = OSAllocatedUnfairLock<Set<String>>(initialState: [])

    static func isUnopened(_ url: URL) -> Bool { unopened.withLock { $0.contains(url.path) } }
    static var anyUnopened: Bool { unopened.withLock { !$0.isEmpty } }

    /// Nil when there is no such file, or none that can be read.
    static func load<T: Decodable>(_ type: T.Type, _ url: URL) -> T? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        guard let data = try? Data(contentsOf: url) else {
            NSLog("MicroDoc: %@ can't be opened; left alone", url.lastPathComponent)
            unopened.withLock { _ = $0.insert(url.path) }; return nil
        }
        unopened.withLock { _ = $0.remove(url.path) }
        if let t = try? JSONDecoder.iso.decode(type, from: data) { return t }
        let aside = url.deletingPathExtension().lastPathComponent + "-damaged-\(Int(Date().timeIntervalSince1970)).json"
        NSLog("MicroDoc: %@ is damaged; kept as %@", url.lastPathComponent, aside)
        do { try FileManager.default.moveItem(at: url, to: url.deletingLastPathComponent().appendingPathComponent(aside)) }
        catch { unopened.withLock { _ = $0.insert(url.path) } }
        return nil
    }

    static func save(_ data: Data, _ url: URL) throws {
        guard !isUnopened(url) else { throw CocoaError(.fileReadNoPermission) }
        try data.write(to: url, options: .atomic)
    }
}

// ==== LEGO END: 4 Reading State (Read Marks, Position, Atomic Persistence) ====
