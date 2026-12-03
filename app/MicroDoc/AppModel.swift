//  AppModel.swift — single source of truth for what's on screen. Every human
//  action goes through here, so the antenna can do exactly what a thumb can.

import SwiftUI
import Observation

// ==== LEGO START: 5 App Model (Navigation, Appearance, Instruments, Reading Order) ====

enum AppearanceChoice: String, CaseIterable { case system, light, dark }

/// One stop in the vertical pager: a subject, or a finished subject coming back as
/// "What do you remember?" (its drawing and title, veiled until you tap).
enum DeckItem: Hashable {
    case subject(Card), recall(Card)
    var card: Card { switch self { case .subject(let c), .recall(let c): return c } }
    var isRecall: Bool { if case .recall = self { return true }; return false }
}
enum PictureMode: String, CaseIterable { case photos, drawings }

@MainActor
@Observable
final class AppModel {
    /// Cards in reading order (varied mix; see ReadingOrder).
    private(set) var cards: [Card] { didSet { cardIDs = Set(cards.map(\.id)); deck = cards.map(DeckItem.subject) } }
    /// What the vertical pager shows: the reading order, with returning subjects
    /// slipped in now and then. `page` indexes this.
    private(set) var deck: [DeckItem] = []
    /// Returning subjects you lifted the veil on this session (card IDs).
    var revealedRecalls: Set<String> = []
    private var recallsThisSession = 0
    private var subjectsSinceRecall = 0
    static let recallsPerSession = 2, subjectsBetweenRecalls = 6
    /// For links between subjects: a link to a subject you don't have isn't shown as one.
    private(set) var cardIDs: Set<String> = []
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
    /// When the full-screen picture is a story page's own picture: which beat.
    var enlargedBeat: Int?
    /// Which page of each subject is showing (the current subject only; leaving a
    /// subject returns it to its cover). Set by the sideways pager and the antenna.
    var subPages: [String: Int] = [:]
    /// Pages per subject at the current size and text size (from the Paginator).
    var pageCounts: [String: Int] = [:]
    /// Instrument: points of footer pushed off a page, keyed "ID#page" (should stay empty).
    var pageOverflow: [String: Int] = [:]
    /// Sources open in Safari's Reader view when a page supports it.
    var sourcesInReader: Bool = UserDefaults.standard.object(forKey: "sourcesInReader") as? Bool ?? true {
        didSet { UserDefaults.standard.set(sourcesInReader, forKey: "sourcesInReader") }
    }
    /// Sources follow MicroDoc's dark mode when the page supports it (off: always light).
    var sourcesDark: Bool = UserDefaults.standard.object(forKey: "sourcesDark") as? Bool ?? true {
        didSet { UserDefaults.standard.set(sourcesDark, forKey: "sourcesDark") }
    }
    /// Browse sheet (My Canon, a category, an era); nil when reading.
    var browse: BrowseTarget?
    /// Cards you jumped away from via browsing; BACK pops one.
    var returnStack: [String] = []

    /// While the owner is testing, read marks are recorded but do not change the order.
    static let orderPrefersUnread = false

    // Instruments (read by the antenna; never shown to the reader).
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
        cardIDs = Set(cards.map(\.id))
        deck = cards.map(DeckItem.subject)
        if let last = reading.lastCardID, let i = cards.firstIndex(where: { $0.id == last }) {
            page = i
        }
    }

    var currentItem: DeckItem? { deck.indices.contains(page) ? deck[page] : nil }
    var currentCard: Card? { currentItem?.card }
    var isAtEnd: Bool { page == deck.count }
    var readCount: Int { cards.filter { reading.read[$0.id] != nil }.count }
    var enlargedCard: Card? { cards.first { $0.id == enlargedImageCardID } }

    // MARK: Actions (thumb and antenna alike)

    func next() { if page < deck.count { withAnimation { page += 1 } } }
    func previous() { if page > 0 { withAnimation { page -= 1 } } }
    /// Sideways within the current subject: right goes deeper, left comes back out.
    func right() {
        guard let c = currentCard else { return }
        let n = subPages[c.id] ?? 0
        if n + 1 < (pageCounts[c.id] ?? 1) { withAnimation { setSubPage(c.id, n + 1) } }
    }
    func left() {
        guard let c = currentCard else { return }
        let n = subPages[c.id] ?? 0
        if n > 0 { withAnimation { setSubPage(c.id, n - 1) } }
    }
    var currentSubPage: Int { currentCard.map { subPages[$0.id] ?? 0 } ?? 0 }
    var currentPageCount: Int { currentCard.map { pageCounts[$0.id] ?? 1 } ?? 1 }

    /// Reaching a subject's last page is what "read" means for a multi-page subject.
    func setSubPage(_ id: String, _ n: Int) {
        guard subPages[id] ?? 0 != n else { return }
        subPages[id] = n
        let count = pageCounts[id] ?? 1
        if count > 1, n == count - 1, reading.read[id] == nil {
            reading.markRead(id); reading.save()
        }
    }
    func closeImage() { enlargedImageCardID = nil; enlargedBeat = nil }

    // MARK: What do you remember?

    /// Finished subjects due to come back, most overdue first.
    func dueRecalls(now: Date = Date()) -> [Card] {
        let gaps = ReadingState.recallGapsDays
        let due: [(Card, Double)] = cards.compactMap { c in
            guard let mark = reading.read[c.id] else { return nil }
            let r = reading.recall?[c.id]
            let gap = gaps[min(r?.step ?? 0, gaps.count - 1)] * 86_400
            let over = now.timeIntervalSince(r?.last ?? mark.lastRead) - gap
            return over >= 0 ? (c, over) : nil
        }
        return due.sorted { $0.1 > $1.1 }.map(\.0)
    }

    /// Every few subjects, at most twice a sitting, a finished subject comes back two
    /// stops ahead (never one you're near, never one already waiting).
    private func maybeSlipInRecall() {
        subjectsSinceRecall += 1
        guard recallsThisSession < Self.recallsPerSession, subjectsSinceRecall >= Self.subjectsBetweenRecalls else { return }
        let waiting = Set(deck.filter(\.isRecall).map(\.card.id))
        let nearby = Set(deck[max(0, page - 3)..<min(deck.count, page + 4)].map(\.card.id))
        guard let c = dueRecalls().first(where: { !waiting.contains($0.id) && !nearby.contains($0.id) }) else { return }
        insertRecall(c, at: page + 2)
    }

    func insertRecall(_ c: Card, at index: Int) {
        deck.insert(.recall(c), at: min(max(index, page + 1), deck.count))
        recallsThisSession += 1
        subjectsSinceRecall = 0
    }

    /// Lifting the veil: no score, just the next, longer gap.
    func revealRecall(_ c: Card) {
        guard !revealedRecalls.contains(c.id) else { return }
        revealedRecalls.insert(c.id)
        var all = reading.recall ?? [:]
        all[c.id] = .init(step: (all[c.id]?.step ?? 0) + 1, last: Date())
        reading.recall = all
        reading.save()
    }
    func go(to id: String, animated: Bool = true) -> Bool {
        guard let i = deck.firstIndex(where: { !$0.isRecall && $0.card.id == id }) else { return false }
        if animated { withAnimation { page = i } } else { page = i }
        return true
    }
    func openSource(_ card: Card? = nil) -> Bool {
        guard let url = (card ?? currentCard)?.sourceURL else { return false }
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
        if let here, let i = deck.firstIndex(where: { !$0.isRecall && $0.card.id == here }) { page = i }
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
        let cards: Int, cardsRead: Int, cardsSeen: Int, subjects: Int, subjectsExplored: Int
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
        let seen = reading.seen ?? [:]
        return CanonStats(cards: cards.count, cardsRead: cards.filter { read[$0.id] != nil }.count,
                          cardsSeen: cards.filter { read[$0.id] == nil && seen[$0.id] != nil }.count,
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
        if let id, let i = deck.firstIndex(where: { !$0.isRecall && $0.card.id == id }) { page = i } else { page = 0 }
    }

    /// Records the subject being left: a one-page subject on screen long enough is
    /// read; a longer one is seen (it becomes read when you reach its last page).
    func commitDwell(force: Bool = false) {
        guard let card = currentCard else { return }
        recordDwell(card, force: force)
        reading.save()
    }

    private func recordDwell(_ card: Card, force: Bool = false) {
        let dwell = Date().timeIntervalSince(pageShownAt)
        if (pageCounts[card.id] ?? 1) <= 1 {
            if force || dwell >= ReadingState.readAfterSeconds { reading.markRead(card.id) }
            else if dwell >= ReadingState.seenAfterSeconds { reading.markSeen(card.id) }
        } else if force || dwell >= ReadingState.seenAfterSeconds {
            reading.markSeen(card.id)
        }
    }

    private func pageChanged(from old: Int) {
        guard old != page else { return }
        if deck.indices.contains(old), case .subject(let c) = deck[old] {
            recordDwell(c)
        }
        // Swipe back to the subject you just left and you're on the page you left;
        // a subject you come back to later opens on its cover. (Runs only after a swipe
        // has settled, so it never disturbs one in progress.)
        // BACK returns you to the page you jumped away from, too.
        let near = Set([page - 1, page, page + 1].filter { deck.indices.contains($0) }.map { deck[$0].card.id })
            .union(returnStack)
        subPages = subPages.filter { near.contains($0.key) }
        if page > old { maybeSlipInRecall() }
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
        guard let read else { return spreadConstellations(deal(cards, seed: seed)) }
        return spreadConstellations(deal(cards.filter { !read.contains($0.id) }, seed: seed)
             + deal(cards.filter { read.contains($0.id) }, seed: seed &+ 1))
    }

    /// Members of a constellation are dealt well apart (about a sitting's worth of
    /// subjects), so each one comes back to mind when the next appears.
    static let constellationGap = 15
    static func spreadConstellations(_ order: [Card]) -> [Card] {
        var out = order
        func linked(_ a: Card, _ b: Card) -> Bool {
            (a.related ?? []).contains { $0.id == b.id } || (b.related ?? []).contains { $0.id == a.id }
        }
        func clashes(_ c: Card, at k: Int, ignoring skip: Int) -> Bool {
            let lo = max(0, k - constellationGap), hi = min(out.count - 1, k + constellationGap)
            guard lo <= hi else { return false }
            return (lo...hi).contains { $0 != k && $0 != skip && linked(out[$0], c) }
        }
        var i = 0
        while i < out.count {
            if clashes(out[i], at: i, ignoring: i) {
                // Swap it with the nearest later subject that clashes with nothing in either spot.
                if let k = ((i + 1)..<out.count).first(where: { k in
                    !clashes(out[i], at: k, ignoring: k) && !clashes(out[k], at: i, ignoring: i) && !linked(out[i], out[k])
                }) { out.swapAt(i, k) }
            }
            i += 1
        }
        return out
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
