//  MicroDocWatchApp.swift — MicroDoc on the wrist: the whole library to read, without the phone.
//  It moves as on the phone (Mark, 2027-01-01): swipe left and right through a story, up and down between
//  subjects; the Digital Crown goes the up-and-down way. A page too long for the screen scrolls first.

import SwiftUI

// ==== LEGO START: 51 Watch App (The Library on the Wrist, and Your Place in It) ====

@main
struct MicroDocWatchApp: App {
    init() {
        #if DEBUG       // the phone hands a new version on minutes later: this file says which one the Watch runs
        try? "\(Bundle.main.object(forInfoDictionaryKey: "MDBuildStamp") ?? "?")".write(to: .documentsDirectory.appending(path: "build.txt"), atomically: true, encoding: .utf8)
        #endif
        WatchPhone.shared.start()
    }
    var body: some Scene { WindowGroup { WatchReader() } }
}

@MainActor @Observable
final class WatchLibrary {
    static let shared = WatchLibrary()
    private(set) var cards: [WatchCard]
    /// What you've read: on the phone, and here (WatchMarks.swift).
    private(set) var marks: WatchMarks
    /// Since when the subject on screen has been there.
    @ObservationIgnored private var since = Date()
    /// The subject on screen, counted along the order.
    private(set) var at = 0
    /// The page you were on: of this subject and the one you just left. Any other opens on its cover.
    private(set) var pages: [String: Int] = [:]
    /// Pages that scroll, by subject and page: each moves by so many points, or says it is already at that end.
    @ObservationIgnored var longPages: [String: (CGFloat) -> Bool] = [:]
    func longPage() -> ((CGFloat) -> Bool)? { cards.indices.contains(at) ? longPages["\(cards[at].id)#\(pages[cards[at].id] ?? 0)"] : nil }
    @ObservationIgnored private let kept = UserDefaults.standard

    private init() {
        let (byID, own) = Self.everything(), before = kept.stringArray(forKey: "order") ?? []
        cards = before.compactMap { byID[$0] }; mine = own
        marks = kept.data(forKey: "marks").flatMap { try? JSONDecoder().decode(WatchMarks.self, from: $0) } ?? WatchMarks()
        // If the pack of the subject you were on is gone: the subject that came after it.
        let was = kept.string(forKey: "subject").flatMap { before.firstIndex(of: $0) } ?? 0
        at = max(0, min(before[..<was].filter { byID[$0] != nil }.count, cards.count - 1))
        if cards.indices.contains(at), cards[at].id == kept.string(forKey: "subject") { pages = [cards[at].id: kept.integer(forKey: "page")] }
        mixIn(byID); deal()
    }

    // MARK: The packs you added on the phone. They come in one file, which takes the place of the one before.
    nonisolated static let addedFile = URL.applicationSupportDirectory.appending(path: "added.json")
    private static func read(_ url: URL?) -> [WatchCard] {
        url.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([WatchCard].self, from: $0) } ?? []
    }
    /// A card in both is the phone's: one of your packs brought a newer one.
    private static func everything() -> (cards: [String: WatchCard], mine: Set<String>) {
        let own = read(addedFile), all = read(Bundle.main.url(forResource: "Library", withExtension: "json")) + own
        return (Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { $1 }), Set(own.map(\.id)))
    }
    @ObservationIgnored private var mine: Set<String>
    /// Cards not in the order yet, anywhere further on.
    private func mixIn(_ all: [String: WatchCard]) {
        let known = Set(cards.map(\.id)), new = Self.mixed(all.values.filter { !known.contains($0.id) })
        guard !new.isEmpty else { return }
        if cards.isEmpty { cards = new } else { for c in new { cards.insert(c, at: .random(in: min(at + 2, cards.count)...cards.count)) } }
        kept.set(cards.map(\.id), forKey: "order")
    }
    /// Packs came or went. What you passed, the subject on screen and the next one stay as they are until MicroDoc
    /// opens again, so that nothing moves under your finger.
    func packsArrived() {
        let (all, own) = Self.everything(); mine = own
        if at + 2 < cards.count {
            cards.replaceSubrange((at + 2)..., with: cards[(at + 2)...].compactMap { all[$0.id] })
            kept.set(cards.map(\.id), forKey: "order")
        }
        WatchPages.forget(); mixIn(all); deal()
    }

    /// What comes next (WatchOrder). Only further on: what you passed, the one on screen and the one after it stay
    /// where they are.
    private func deal() {
        guard at + 2 < cards.count else { return }
        let ids = cards.map(\.id), ahead = Array(ids[(at + 2)...])
        let new = WatchOrder.dealt(ahead, after: Array(ids[..<(at + 2)]), mine: mine, isRead: marks.isRead)
        guard new != ahead else { return }
        let byID = Dictionary(cards.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        cards.replaceSubrange((at + 2)..., with: new.compactMap { byID[$0] }); kept.set(cards.map(\.id), forKey: "order")
    }

    // MARK: Read, as on the phone: you reached the last page. Seen: its first page was up for three seconds.
    func finished(_ id: String) { mark(id, read: true) }
    func looked(_ on: Bool = false) {
        if !on, !isWelcoming, cards.indices.contains(at), Date().timeIntervalSince(since) >= 3 { mark(cards[at].id, read: false) }
        since = Date()
    }
    private func mark(_ id: String, read: Bool) {
        if marks.note(id, read: read, at: Date()) { keepMarks(); WatchPhone.shared.send() }
    }
    func hear(_ a: WatchMarks.Answer) { marks.hear(a); keepMarks(); deal() }
    private func keepMarks() { if let d = try? JSONEncoder().encode(marks) { kept.set(d, forKey: "marks") } }

    /// The first lesson is still to be made, or is on screen.
    private(set) var isWelcoming = !UserDefaults.standard.bool(forKey: "lesson.done")
    func welcomed() { isWelcoming = false; kept.set(true, forKey: "lesson.done") }

    func moved(to i: Int) {
        guard i != at, cards.indices.contains(i) else { return }
        looked()
        let left = cards[at].id; at = i
        pages = pages.filter { $0.key == left || $0.key == cards[i].id }
        keep()
    }
    /// How many pages each subject has, as they were cut for this screen.
    @ObservationIgnored var counts: [String: Int] = [:]
    /// A page on or back, without a finger. False at either end.
    func turn(_ by: Int) -> Bool {
        guard cards.indices.contains(at) else { return false }
        let id = cards[at].id, n = (pages[id] ?? 0) + by
        guard n >= 0, n < counts[id] ?? 1 else { return false }
        turned(id, to: n); return true
    }
    func turned(_ id: String, to n: Int) { pages[id] = n; keep() }
    private func keep() { let id = cards[at].id; kept.set(id, forKey: "subject"); kept.set(pages[id] ?? 0, forKey: "page") }

    /// Mixed, and rarely two of a category in a row.
    private static func mixed(_ cards: [WatchCard]) -> [WatchCard] {
        var a = cards.shuffled()
        for i in a.indices.dropFirst() where a[i].category == a[i - 1].category {
            if let k = a[(i + 1)...].firstIndex(where: { $0.category != a[i - 1].category }) { a.swapAt(i, k) }
        }
        return a
    }
}

// ==== LEGO END: 51 Watch App (The Library on the Wrist, and Your Place in It) ====
