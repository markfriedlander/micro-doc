//  AppModel.swift — single source of truth for what's on screen. Every human
//  action goes through here, so the antenna can do exactly what a thumb can.

import SwiftUI
import Observation

// ==== LEGO START: 5 App Model (Navigation, Appearance, Instruments, Reading Order) ====

enum AppearanceChoice: String, CaseIterable { case system, light, dark }
enum PictureMode: String, CaseIterable { case photos, drawings }

@MainActor
@Observable
final class AppModel {
    /// Cards in reading order (varied mix; see ReadingOrder).
    private(set) var cards: [Card]
    /// 0..<cards.count are cards; cards.count is the explicit end-of-library page.
    var page: Int = 0 { didSet { pageChanged(from: oldValue) } }
    var reading = ReadingState.load()
    var appearance: AppearanceChoice = AppearanceChoice(rawValue: UserDefaults.standard.string(forKey: "appearance") ?? "") ?? .system {
        didSet { UserDefaults.standard.set(appearance.rawValue, forKey: "appearance") }
    }
    /// Photographs (the real thing) or house-style Drawings, library-wide.
    var pictureMode: PictureMode = PictureMode(rawValue: UserDefaults.standard.string(forKey: "pictureMode") ?? "") ?? .photos {
        didSet { UserDefaults.standard.set(pictureMode.rawValue, forKey: "pictureMode") }
    }
    var drawingCount: Int { cards.filter { $0.drawing != nil }.count }
    /// Testing override for text size (antenna); nil = follow the system setting.
    var dynamicTypeOverride: DynamicTypeSize?
    var browserURL: URL?
    var enlargedImageCardID: String?
    /// Browse sheet (My Canon, a category, an era); nil when reading.
    var browse: BrowseTarget?
    /// Cards you jumped away from via browsing; BACK pops one.
    var returnStack: [String] = []

    /// While the owner is testing, read marks are recorded but do not change the order.
    static let orderPrefersUnread = false

    // Instruments (read by the antenna; never shown to the reader).
    var overflowingCards: Set<String> = []
    /// Points of text hidden below the fold per card at the current size (instrument).
    var overflowPoints: [String: Int] = [:]
    var effectiveColorScheme: ColorScheme = .light

    private var pageShownAt = Date()

    // Import flow
    var pendingImport: ImportPreview?
    var importMessage: String?

    init() {
        PackStore.sweepOrphans()
        Library.installSeedIfNeeded()
        let library = PackStore.loadCards()
        var state = ReadingState.load()
        if state.orderSeed == nil { state.orderSeed = UInt64.random(in: 1...UInt64.max); state.save() }
        reading = state
        cards = ReadingOrder.arrange(library, seed: state.orderSeed!,
                                     unreadFirst: Self.orderPrefersUnread ? Set(state.read.keys) : nil)
        if let last = reading.lastCardID, let i = cards.firstIndex(where: { $0.id == last }) {
            page = i
        }
    }

    var currentCard: Card? { cards.indices.contains(page) ? cards[page] : nil }
    var isAtEnd: Bool { page == cards.count }
    var readCount: Int { cards.filter { reading.read[$0.id] != nil }.count }
    var enlargedCard: Card? { cards.first { $0.id == enlargedImageCardID } }

    // MARK: Actions (thumb and antenna alike)

    func next() { if page < cards.count { withAnimation { page += 1 } } }
    func previous() { if page > 0 { withAnimation { page -= 1 } } }
    func go(to id: String, animated: Bool = true) -> Bool {
        guard let i = cards.firstIndex(where: { $0.id == id }) else { return false }
        if animated { withAnimation { page = i } } else { page = i }
        return true
    }
    func openSource() -> Bool {
        guard let url = currentCard?.sourceURL else { return false }
        browserURL = url
        return true
    }
    func closeBrowser() { browserURL = nil }

    // MARK: Packs

    func beginImport(_ url: URL) {
        browse = nil
        importMessage = nil
        if let old = pendingImport { PackStore.discard(old); pendingImport = nil }
        do { pendingImport = try PackStore.stage(url, against: cards) }
        catch { importMessage = error.localizedDescription }
    }

    func confirmImport(applyRevisions: Bool) {
        guard let p = pendingImport else { return }
        pendingImport = nil
        do {
            try PackStore.commit(p, applyRevisions: applyRevisions)
            reloadLibrary()
            importMessage = p.alreadyInstalled ? "“\(p.manifest.title)” is already in your library."
                : "Added \(p.newCards.count) new \(p.newCards.count == 1 ? "card" : "cards") from “\(p.manifest.title)”."
        } catch {
            importMessage = "Nothing was changed. \(error.localizedDescription)"
        }
    }

    func cancelImport() {
        if let p = pendingImport { PackStore.discard(p) }
        pendingImport = nil
    }

    /// Re-read installed packs; keep your place by card ID.
    func reloadLibrary() {
        let here = currentCard?.id
        cards = ReadingOrder.arrange(PackStore.loadCards(), seed: reading.orderSeed ?? 1,
                                     unreadFirst: Self.orderPrefersUnread ? Set(reading.read.keys) : nil)
        if let here, let i = cards.firstIndex(where: { $0.id == here }) { page = i }
    }

    // MARK: Commission

    func commissionPrompt(topic: String, count: Int) -> String {
        let t = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        return CommissionPrompt.build(topic: t, count: count, cards: cards,
                                      idStart: CommissionPrompt.reserveBlock(avoiding: Set(cards.map(\.id))),
                                      packID: UUID(), today: f.string(from: Date()))
    }

    // MARK: Browsing

    func cards(inCategory c: String) -> [Card] { cards.filter { $0.category == c }.sorted { $0.headline < $1.headline } }
    func cards(inEra e: Int) -> [Card] {
        cards.filter { $0.centuryStart == e }.sorted { ($0.date?.start ?? 0, $0.headline) < ($1.date?.start ?? 0, $1.headline) }
    }

    /// Jump from a browse list to a card, remembering where you were.
    /// The page changes only after the browse sheet has fully closed (see ReaderView
    /// onDismiss): changing a paging TabView's selection mid-dismissal makes it snap
    /// back to a stale page (reproduced via antenna, 2026-11-30).
    var pendingJumpID: String?
    func jump(to id: String) {
        if let here = currentCard?.id, here != id { returnStack.append(here) }
        if browse == nil { _ = go(to: id, animated: false); return }
        pendingJumpID = id
        browse = nil
    }

    func completePendingJump() {
        guard let id = pendingJumpID else { return }
        pendingJumpID = nil
        _ = go(to: id, animated: false)
    }

    func back() {
        guard let id = returnStack.popLast() else { return }
        _ = go(to: id)
    }

    struct CanonStats {
        struct Category { let name: String; let read: Int; let total: Int }
        let cards: Int, cardsRead: Int, subjects: Int, subjectsExplored: Int
        let categories: [Category]
        let recent: [Card]
    }

    var canonStats: CanonStats {
        let read = reading.read
        let subjects = Dictionary(grouping: cards, by: { $0.subject.title })
        let cats = Dictionary(grouping: cards, by: \.category).map { name, cs in
            CanonStats.Category(name: name, read: cs.filter { read[$0.id] != nil }.count, total: cs.count)
        }.sorted { $0.name < $1.name }
        let recent = cards.filter { read[$0.id] != nil }
            .sorted { read[$0.id]!.lastRead > read[$1.id]!.lastRead }.prefix(10)
        return CanonStats(cards: cards.count, cardsRead: cards.filter { read[$0.id] != nil }.count,
                          subjects: subjects.count,
                          subjectsExplored: subjects.values.filter { $0.contains { read[$0.id] != nil } }.count,
                          categories: cats, recent: Array(recent))
    }

    /// Clears every read mark (testing). Order and position are kept.
    func resetReading() {
        for id in Array(reading.read.keys) { reading.markUnread(id) }
        reading.save()
    }

    /// Mark any set of cards read or unread (card, category, era, pack — or everything).
    func setRead(_ ids: [String], _ isRead: Bool) {
        for id in ids { isRead ? reading.markRead(id) : reading.markUnread(id) }
        reading.save()
    }

    func cards(inPack packKey: String) -> [Card] {
        guard let pack = PackStore.installed().first(where: { $0.id == packKey }) else { return [] }
        let ids = Set(pack.cardIDs)
        return cards.filter { ids.contains($0.id) }.sorted { $0.headline < $1.headline }
    }

    /// Re-deal the varied order with a new seed (testing).
    func reshuffle() {
        let id = currentCard?.id
        reading.orderSeed = UInt64.random(in: 1...UInt64.max)
        cards = ReadingOrder.arrange(cards, seed: reading.orderSeed!, unreadFirst: nil)
        reading.save()
        if let id, let i = cards.firstIndex(where: { $0.id == id }) { page = i } else { page = 0 }
    }

    /// Records the card being left as read if it was on screen long enough.
    func commitDwell(force: Bool = false) {
        guard let card = currentCard else { return }
        if force || Date().timeIntervalSince(pageShownAt) >= ReadingState.readAfterSeconds {
            reading.markRead(card.id)
            reading.save()
        }
    }

    private func pageChanged(from old: Int) {
        guard old != page else { return }
        if cards.indices.contains(old),
           Date().timeIntervalSince(pageShownAt) >= ReadingState.readAfterSeconds {
            reading.markRead(cards[old].id)
        }
        pageShownAt = Date()
        if let card = currentCard { reading.lastCardID = card.id }
        reading.save()
    }
}

/// The bathroom-book principle: you never know what's on the next page. Cards are
/// dealt so the same category rarely appears twice in a row. Deterministic for a
/// given seed, so your place and order survive relaunches; new cards slot in.
enum ReadingOrder {
    static func arrange(_ cards: [Card], seed: UInt64, unreadFirst read: Set<String>?) -> [Card] {
        guard let read else { return deal(cards, seed: seed) }
        return deal(cards.filter { !read.contains($0.id) }, seed: seed)
             + deal(cards.filter { read.contains($0.id) }, seed: seed &+ 1)
    }

    private static func deal(_ cards: [Card], seed: UInt64) -> [Card] {
        var rng = SplitMix64(seed: seed)
        var groups = Dictionary(grouping: cards.sorted { $0.id < $1.id }, by: \.category)
            .mapValues { $0.shuffled(using: &rng) }
        var out: [Card] = []
        var last: String?
        while !groups.isEmpty {
            let keys = groups.keys.sorted()
            let options = keys.filter { $0 != last }.isEmpty ? keys : keys.filter { $0 != last }
            // Weighted by how many remain, so big categories spread across the whole run.
            let total = options.reduce(0) { $0 + groups[$1]!.count }
            var pick = Int(rng.next() % UInt64(total))
            var chosen = options[0]
            for k in options { let n = groups[k]!.count; if pick < n { chosen = k; break }; pick -= n }
            out.append(groups[chosen]!.removeFirst())
            if groups[chosen]!.isEmpty { groups[chosen] = nil }
            last = chosen
        }
        return out
    }
}

struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

// ==== LEGO END: 5 App Model (Navigation, Appearance, Instruments, Reading Order) ====
