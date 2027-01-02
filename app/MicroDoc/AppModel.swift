//  AppModel.swift — single source of truth for what's on screen. Every human
//  action goes through here, so a test can do exactly what a thumb can.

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
    private(set) var cards: [Card] { didSet { cardIDs = Set(cards.map(\.id)); deck = cards.map(DeckItem.subject); buildRelatives(); WatchLink.shared.cardsChanged() } }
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
    /// House-style Drawings or Photographs (the real thing), library-wide. Drawings until you choose (owner, 2026-12-31:
    /// every card has one, photographs are fewer); a choice once made is kept.
    var pictureMode: PictureMode = PictureMode(rawValue: UserDefaults.standard.string(forKey: "pictureMode") ?? "") ?? .drawings {
        didSet { UserDefaults.standard.set(pictureMode.rawValue, forKey: "pictureMode") }
    }
    /// Cards with a drawing of ours, as its own or as the card's main picture (the 28 early diagrams).
    var drawingCount: Int { cards.filter { $0.drawnPicture != nil }.count }
    /// Testing override for text size; nil = follow the system setting.
    var dynamicTypeOverride: DynamicTypeSize? {
        get { TextSize.shared.fixed } set { TextSize.shared.fixed = newValue }
    }
    var browserURL: URL?
    /// Image pages ("See") open without Reader, which would strip the picture.
    var browserAllowsReader = true
    /// The links page for this card (Sources, when there's more than one place to go).
    var linksCardID: String?
    var enlargedImageCardID: String?
    /// When the full-screen picture is a story page's own picture: which beat.
    var enlargedBeat: Int?
    /// Which page of each subject is showing (the current subject only; leaving a
    /// subject returns it to its cover). Set by the sideways pager, or by a test.
    var subPages: [String: Int] = [:]
    /// Pages per subject at the current size and text size (from the Paginator).
    var pageCounts: [String: Int] = [:]
    /// Instrument: points of footer pushed off a page, keyed "ID#page" (should stay empty).
    var pageOverflow: [String: Int] = [:]
    /// Pages that didn't fit as laid out and fell back to scrolling (the safety net).
    var pageScrolls: Set<String> = []
    /// Instrument: drawn heights of a page's parts, keyed "ID#page" ("header", "middle", "footer").
    var drawnParts: [String: [String: Double]] = [:]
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

    // Instruments (for testing; never shown to the reader).
    var effectiveColorScheme: ColorScheme = .light

    private var pageShownAt = Date()
    private var startedLocked = false
    /// Reading time: the last moment you turned a page (nil while the app is in the background).
    private var lastActivity: Date? = Date()


    /// What the rating request goes by, right now (RatingAsk.swift).
    func ratingFacts(inFront: Bool) -> RatingAsk.Facts {
        var store = RatingAsk.isStoreBuild, finished = reading.read.values.map(\.firstRead)
        let item = currentItem, pages = item.flatMap { pageCounts[$0.card.id] } ?? 1
        return RatingAsk.Facts(
            storeBuild: store, appInFront: inFront,
            onLastPage: welcomePage == nil && item != nil && item?.isRecall == false && pages > 1 && currentSubPage == pages - 1,
            somethingOpen: browse != nil || browserURL != nil || linksCardID != nil || enlargedImageCardID != nil
                || openMaking != nil || pendingImport != nil || importMessage != nil || Listener.shared.isPlaying,
            packBusy: !asking.isEmpty || making.contains { $0.stage == .lookingUp },
            voiceOver: UIAccessibility.isVoiceOverRunning,
            finished: finished,
            askedVersion: RatingAsk.askedVersion, version: RatingAsk.version)
    }

    // Import flow
    var making: [PackInTheMaking] = Making.all()
    /// The pack whose page is open over the reader.
    var openMaking: String?
    /// The room the reader's pages have now, and the text size, for testing.
    @ObservationIgnored var pageMetrics: PageMetrics? { didSet { if oldValue != pageMetrics { Listener.shared.pagesRecut() } } }
    /// The listening controls, over the page (press and hold LISTEN or PAUSE).
    var listeningControls = false
    /// Something you read or do lies over the page, so MicroDoc stops reading to you meanwhile.
    var isCovered: Bool {
        browse != nil || browserURL != nil || linksCardID != nil || openMaking != nil || pendingImport != nil || importMessage != nil || welcomePage != nil
    }
    private var arrivedMaking: String?
    let pageReader = PageReader()
    /// Questions out with an AI, by pack (DirectLine.swift).
    var asking: [String: Asking] = [:]
    /// Corrected cards waiting for you to leave the old one on screen.
    var held: [String: Card] = [:]
    var pendingImport: ImportPreview?
    /// The first-time lesson's page while it is up; nil from then on (Welcome.swift).
    var welcomePage: Int?
    var importMessage: String?
    /// The first card of a pack just added, offered with the message.
    var importedFirst: String?


    init() {
        PackStore.letGoOfOldCopy()
        PackStore.sweepOrphans()
        PackStore.pruneSuperseded()
        let library = PackStore.loadCards()
        var state = ReadingState.load()
        if state.orderSeed == nil { state.orderSeed = UInt64.random(in: 1...UInt64.max); state.save() }
        reading = state
        cards = ReadingOrder.arrange(library, seed: state.orderSeed!,
                                     unreadFirst: Self.orderPrefersUnread ? Set(state.read.keys) : nil)
        cardIDs = Set(cards.map(\.id))
        deck = cards.map(DeckItem.subject)
        buildRelatives()
        if let last = reading.lastCardID, let i = cards.firstIndex(where: { $0.id == last }) {
            page = i
        }
        if Welcome.isDue(state) { welcomePage = 0 }
        bringBackUpdated()
        listenForAnswers()
        CloudCopy.shared.start(self)
        Listener.shared.model = self
        WatchLink.shared.start(self)
        startedLocked = KeptFile.anyUnopened
        guard startedLocked else { return }
        NotificationCenter.default.addObserver(forName: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.readAgain() }
        }
    }

    /// iCloud can start MicroDoc in the background after the iPhone was restarted and before it is
    /// first unlocked, when nothing that is yours can be opened. Nothing was written over
    /// (KeptFile); here it is read after all, before you see the app.
    func readAgain() {
        guard startedLocked, UIApplication.shared.isProtectedDataAvailable else { return }
        PackStore.letGoOfOldCopy(); PackStore.sweepOrphans(); PackStore.pruneSuperseded()
        let library = PackStore.loadCards(), waiting = Making.all()
        var state = ReadingState.load()
        guard !KeptFile.isUnopened(ReadingState.fileURL) else { return }
        startedLocked = false
        if state.orderSeed == nil { state.orderSeed = UInt64.random(in: 1...UInt64.max); state.save() }
        let kept = UserDefaults.standard
        if let a = kept.string(forKey: "appearance").flatMap(AppearanceChoice.init) { appearance = a }
        if let m = kept.string(forKey: "pictureMode").flatMap(PictureMode.init) { pictureMode = m }
        if let r = kept.object(forKey: "sourcesInReader") as? Bool { sourcesInReader = r }
        if let d = kept.object(forKey: "sourcesDark") as? Bool { sourcesDark = d }
        reading = state; making = waiting
        pageShownAt = Date(); lastActivity = Date()      // what was on screen until now wasn't read
        cards = ReadingOrder.arrange(library, seed: state.orderSeed!, unreadFirst: Self.orderPrefersUnread ? Set(state.read.keys) : nil)
        if let last = state.lastCardID, let i = deck.firstIndex(where: { !$0.isRecall && $0.card.id == last }) { page = i }
        welcomePage = Welcome.isDue(state) ? 0 : nil
        bringBackUpdated()
        CloudCopy.shared.start(self)
    }

    /// Your marks, kept at once; and, if iCloud is on, for your other devices a little later. The Watch hears too.
    func saveReading() { reading.save(); CloudCopy.shared.soon(); WatchLink.shared.soon() }

    var currentItem: DeckItem? { deck.indices.contains(page) ? deck[page] : nil }
    var currentCard: Card? { currentItem?.card }
    var isAtEnd: Bool { page == deck.count }
    /// The opening of the subject you are on, to hear the voice with: whole sentences, at least 120 characters.
    var fewLines: String {
        let words = (currentCard ?? cards.first)?.body ?? ""
        let end = Sentences.split(words).first { words.distance(from: words.startIndex, to: $0.upperBound) >= 120 }?.upperBound ?? words.endIndex
        return String(words[..<end])
    }
    var readCount: Int { cards.filter { reading.read[$0.id] != nil }.count }
    var enlargedCard: Card? { cards.first { $0.id == enlargedImageCardID } }

    // MARK: Actions (thumb and test alike)

    func next() {
        if welcomePage != nil { return Motion.animate { endWelcome() } }
        if page < deck.count { Motion.animate { page += 1 } }
    }
    func previous() { if welcomePage == nil, page > 0 { Motion.animate { page -= 1 } } }
    /// Sideways within the current subject: right goes deeper, left comes back out.
    func right() {
        if let n = welcomePage { if n + 1 < Welcome.pages { Motion.animate { welcomePage = n + 1 } }; return }
        guard let c = currentCard else { return }
        let n = subPages[c.id] ?? 0
        if n + 1 < (pageCounts[c.id] ?? 1) { Motion.animate { setSubPage(c.id, n + 1) } }
    }
    func left() {
        if let n = welcomePage { if n > 0 { Motion.animate { welcomePage = n - 1 } }; return }
        guard let c = currentCard else { return }
        let n = subPages[c.id] ?? 0
        if n > 0 { Motion.animate { setSubPage(c.id, n - 1) } }
    }
    /// The Guide's "Show me the swipes again": the lesson, over the card you were reading.
    func showWelcome() { browse = nil; welcomePage = 0 }
    /// The lesson is over; it opens by itself only once. The first subject's time on screen starts now.
    func endWelcome() {
        guard welcomePage != nil else { return }
        welcomePage = nil; Welcome.done = true
        pageShownAt = Date(); lastActivity = Date()
        if let c = currentCard { reading.lastCardID = c.id; saveReading() }
    }
    var currentSubPage: Int { currentCard.map { subPages[$0.id] ?? 0 } ?? 0 }
    var currentPageCount: Int { currentCard.map { pageCounts[$0.id] ?? 1 } ?? 1 }

    /// Reaching a subject's last page is what "read" means for a multi-page subject.
    func setSubPage(_ id: String, _ n: Int) {
        guard subPages[id] ?? 0 != n else { return }
        subPages[id] = n
        noteActivity()
        let count = pageCounts[id] ?? 1
        if count > 1, n == count - 1, reading.read[id] == nil, !Listener.shared.withholdsMarks {
            reading.markRead(id); saveReading()
        }
        if id == currentCard?.id { Listener.shared.moved() }
    }
    func closeImage() { enlargedImageCardID = nil; enlargedBeat = nil }
    /// From the end page: back to the first subject (same order; nothing is reset).
    func startOver() { _ = go(to: deck.first?.card.id ?? "", animated: false) }
    /// Back in the foreground: start counting from now (time away never counts).
    func resumeActivity() { lastActivity = Date() }

    // MARK: Constellations & More like this

    /// Every subject's relatives (see Relatives, the one definition).
    private(set) var relatives: [String: Set<String>] = [:]
    /// Constellation id -> (name, member ids), merged across every installed pack.
    private(set) var constellationIndex: [String: (name: String, members: [String])] = [:]
    /// Subjects already pulled forward this session (so the line says it's done).
    var pulledFor: Set<String> = []

    private func buildRelatives() {
        let r = Relatives(cards)
        relatives = r.relatives
        constellationIndex = r.constellations
    }

    /// The constellation to name on a subject's closing page: of those it belongs to,
    /// the one with the most unread members still ahead (so the order a card lists them
    /// in never matters). Nil when none has anything ahead.
    func featuredConstellation(for c: Card) -> String? {
        let ahead = Set(unreadRelativesAhead(of: c))
        let ranked = (c.constellations ?? []).compactMap { k -> (String, Int)? in
            guard let e = constellationIndex[k.id] else { return nil }
            let n = e.members.filter(ahead.contains).count
            return n > 0 ? (k.id, n) : nil
        }
        return ranked.max { a, b in a.1 != b.1 ? a.1 < b.1 : a.0 > b.0 }?.0
    }

    func constellationName(for c: Card) -> String? {
        featuredConstellation(for: c).flatMap { constellationIndex[$0]?.name }
    }

    /// Unread relatives anywhere in your stream (what "More like this" can bring up
    /// next): those ahead first, in stream order, then any you've passed. Whether the
    /// line appears never depends on where a subject happens to sit in the stream
    /// (owner, 2026-12-10: it vanished on a subject dealt late).
    func unreadRelativesAhead(of c: Card) -> [String] {
        let mine = relatives[c.id] ?? []
        func pick(_ r: some Sequence<Int>) -> [String] {
            r.compactMap { i -> String? in
                guard case .subject(let x) = deck[i], x.id != c.id, mine.contains(x.id), reading.read[x.id] == nil else { return nil }
                return x.id
            }
        }
        let here = min(page, deck.count)
        return pick((here + 1)..<max(here + 1, deck.count)) + pick(0..<here)
    }

    /// "More like this": bring up to three unread relatives to just after this subject.
    /// Explicit and occasional: nothing is reordered unless you ask.
    @discardableResult
    func moreLikeThis(_ c: Card, count: Int = 3) -> Int {
        // Members of the named constellation first (so the line's name matches what
        // comes), then other relatives, each group in stream order.
        let members = Set(featuredConstellation(for: c).flatMap { constellationIndex[$0]?.members } ?? [])
        let ahead = unreadRelativesAhead(of: c)
        let ids = Array((ahead.filter(members.contains) + ahead.filter { !members.contains($0) }).prefix(count))
        guard !ids.isEmpty else { return 0 }
        let pick = Set(ids)
        var rest: [DeckItem] = [], moved: [DeckItem] = []
        var removedBefore = 0
        for (i, item) in deck.enumerated() {
            if i != page, case .subject(let x) = item, pick.contains(x.id) {
                moved.append(item); if i < page { removedBefore += 1 }
            } else { rest.append(item) }
        }
        moved.sort { a, b in ids.firstIndex(of: a.card.id)! < ids.firstIndex(of: b.card.id)! }
        // Subjects pulled from behind shift this one up; keep it on screen.
        let here = page - removedBefore
        rest.insert(contentsOf: moved, at: min(here + 1, rest.count))
        deck = rest
        page = here
        pulledFor.insert(c.id)
        noteActivity()
        return moved.count
    }

    // MARK: Reading time

    /// Called on every page turn (either direction) and when the app comes and goes.
    /// Adds the time since the last turn, capped, to today's total.
    func noteActivity(now: Date = Date(), ending: Bool = false) {
        if let last = lastActivity {
            let gap = min(max(0, now.timeIntervalSince(last)), ReadingState.longestCountedPause)
            var all = reading.readingSeconds ?? [:]
            if !Listener.shared.withholdsMarks { all[Self.dayKey(now), default: 0] += gap }
            reading.readingSeconds = all
        }
        lastActivity = ending ? nil : now
    }

    static func dayKey(_ d: Date) -> String {
        let f = DateFormatter(); f.calendar = Calendar.current; f.dateFormat = "yyyy-MM-dd"; return f.string(from: d)
    }

    /// (this week, since you began), in seconds. "This week" is the calendar week.
    var readingTime: (week: Double, total: Double) {
        let all = reading.readingSeconds ?? [:]
        let cal = Calendar.current
        let start = cal.dateInterval(of: .weekOfYear, for: Date())?.start ?? Date()
        let f = DateFormatter(); f.calendar = cal; f.dateFormat = "yyyy-MM-dd"
        let week = all.filter { (f.date(from: $0.key) ?? .distantPast) >= cal.startOfDay(for: start) }.values.reduce(0, +)
        return (week, all.values.reduce(0, +))
    }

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

    /// Swap in new versions of cards, in place, so nothing moves.
    func replace(_ new: [String: Card], except kept: Int?) {
        var d = deck
        for i in d.indices where i != kept {
            guard let c = new[d[i].card.id] else { continue }
            d[i] = d[i].isRecall ? .recall(c) : .subject(c)
        }
        cards = cards.map { new[$0.id] ?? $0 }      // this deals the deck afresh...
        deck = d                                    // ...so put back the one you're in
    }
    /// Slip subjects in after this one, one every few (and out of any later place).
    func dealAhead(_ some: [Card], every gap: Int) {
        let ids = Set(some.map(\.id)), start = min(page + 2, deck.count)
        deck = deck[..<start] + deck[start...].filter { $0.isRecall || !ids.contains($0.card.id) }
        for (i, c) in some.enumerated() { deck.insert(.subject(c), at: min(page + 2 + i * gap, deck.count)) }
    }

    /// Lifting the veil: no score, just the next, longer gap.
    func revealRecall(_ c: Card) {
        guard !revealedRecalls.contains(c.id) else { return }
        noteActivity()
        revealedRecalls.insert(c.id)
        reading.markReturned(c.id)
        saveReading()
    }
    func go(to id: String, animated: Bool = true) -> Bool {
        guard let i = deck.firstIndex(where: { !$0.isRecall && $0.card.id == id }) else { return false }
        if animated { Motion.animate { page = i } } else { page = i }
        return true
    }
    /// The Sources button: always the page with everything the card was checked against (owner,
    /// 2026-12-31: 94 cards with a single link used to skip it).
    @discardableResult
    func openSource(_ card: Card? = nil) -> Bool {
        guard let c = card ?? currentCard, !c.readerLinks.isEmpty else { return false }
        linksCardID = c.id
        return true
    }

    /// Read and See open in the in-app browser; Watch and Listen go to YouTube or Apple Music.
    func open(_ l: Card.Link) {
        guard let url = URL(string: l.url) else { return }
        noteActivity()
        switch l.kind {
        case "watch", "listen": UIApplication.shared.open(url)
        default:
            browserAllowsReader = l.kind != "see"
            browserURL = url
        }
    }
    func closeBrowser() { browserURL = nil }
    /// A link chosen on the Sources sheet, opened once the sheet has closed.
    var pendingLink: Card.Link?
    func openPendingLink() {
        guard let l = pendingLink else { return }
        pendingLink = nil
        open(l)
    }

    // MARK: Packs

    /// Something opened the app: a tap on the widget (a card), or a pack file.
    func receive(_ url: URL) {
        clearTheWay()
        if let id = WidgetShelf.cardID(in: url) { jump(to: id) } else { beginImport(url) }
    }
    /// Closes whatever lies over the reader, so that what was tapped outside MicroDoc isn't hidden behind it.
    private func clearTheWay() {
        openMaking = nil; linksCardID = nil; browserURL = nil
        if enlargedImageCardID != nil { closeImage() }
    }

    func beginImport(_ url: URL) {
        browse = nil
        importMessage = nil; importedFirst = nil
        if let old = pendingImport { PackStore.discard(old); pendingImport = nil }
        do { pendingImport = try PackStore.stage(url, against: cards) }
        catch { importMessage = error.localizedDescription }
    }

    func confirmImport(applyRevisions: Bool) {
        guard let p = pendingImport else { return }
        pendingImport = nil
        // A newer file of a pack you have, with the very same cards (only its pictures are new):
        // nothing in it needs checking again, and what is known about it stays.
        let sameCards = installedPack(p.manifest.pack_id.lowercased()) != nil && p.identical.count == p.cards.count
        do {
            try PackStore.commit(p, applyRevisions: applyRevisions)
            reloadLibrary()
            if sameCards, !p.alreadyInstalled { importMessage = "“\(p.manifest.title)” is up to date. Its cards are the same."; return }
            if !p.alreadyInstalled, packArrived(p) { return }   // its own page takes over
            importMessage = p.alreadyInstalled ? "“\(p.manifest.title)” is already in your library."
                : "Added \(p.newCards.count) new \(p.newCards.count == 1 ? "card" : "cards") from “\(p.manifest.title)”."
            importedFirst = p.cards.first { c in p.newCards.contains { $0.id == c.id } }?.id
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
        // The card on screen gets its time now; the page number is about to mean another one.
        if welcomePage == nil, case .subject(let c)? = currentItem { recordDwell(c) }
        pageShownAt = Date()
        cards = ReadingOrder.arrange(PackStore.loadCards(), seed: reading.orderSeed ?? 1,
                                     unreadFirst: Self.orderPrefersUnread ? Set(reading.read.keys) : nil)
        if let here, let i = deck.firstIndex(where: { !$0.isRecall && $0.card.id == here }) { page = i } else { page = min(page, deck.count) }
    }

    /// Packs came or went through iCloud. New versions of cards go in where they are; the one on
    /// screen waits until you leave it.
    func packsArrived() {
        let new = PackStore.loadCards(), old = Dictionary(cards.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        guard Set(new.map(\.id)) == cardIDs else { return reloadLibrary() }
        let changed = Dictionary(new.filter { Hash.content($0) != old[$0.id].map(Hash.content) }.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        guard !changed.isEmpty else { return }
        let open = currentItem.flatMap { $0.isRecall ? nil : $0.card.id }.flatMap { changed[$0] != nil ? $0 : nil }
        replace(changed, except: open == nil ? nil : page)
        if let open { held[open] = changed[open] }
    }

    /// A new device starts where the last one was.
    func start(at card: String, order: UInt64) {
        pageShownAt = Date()                             // the time so far belongs to another order
        reading.orderSeed = order; reading.lastCardID = card
        cards = ReadingOrder.arrange(PackStore.loadCards(), seed: order, unreadFirst: nil)
        if let i = deck.firstIndex(where: { !$0.isRecall && $0.card.id == card }) { page = i }
        saveReading()
    }

    // MARK: Commission

    func commissionPrompt(topic: String, count: Int, packID: UUID = UUID()) -> String {
        let t = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        return CommissionPrompt.build(topic: t, count: count, cards: cards,
                                      idStart: CommissionPrompt.reserveBlock(avoiding: Set(cards.map(\.id))),
                                      packID: packID, today: f.string(from: Date()))
    }

    // MARK: Packs in the making

    /// Copy the prompt and remember the pack, so it waits in My Canon until its file comes back.
    func startMaking(topic: String, count: Int) -> String {
        let id = UUID(), t = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        let prompt = commissionPrompt(topic: t, count: count, packID: id)
        updateMaking(PackInTheMaking(packID: id.uuidString.lowercased(), topic: t, count: count, prompt: prompt,
                                     started: Date(), stage: .beingWritten, quotes: nil))
        return prompt
    }

    func updateMaking(_ m: PackInTheMaking) {
        if let i = making.firstIndex(where: { $0.packID == m.packID }) { making[i] = m } else { making.append(m) }
        Making.save(making)
    }
    /// Off the waiting list. A pack that is already in the library stays there.
    func takeOffList(_ m: PackInTheMaking) {
        guard installedPack(m.packID) != nil else { return forgetWriting(m.packID) }
        var m = m; m.stage = .secondOpinion; m.shelved = true; updateMaking(m)
    }
    /// Who wrote and checked a pack you asked for; nil for the library's own.
    func standing(_ pack: InstalledPack) -> String? {
        let m = making.first { $0.packID == pack.packID.lowercased() }, record = PackRecord.load(pack.packID)
        guard pack.packID != Library.seedPackID else { return nil }
        guard m != nil || record != nil else { return "Added from a file. MicroDoc has no record of who wrote or checked it." }
        let c = credits(pack)
        let checked = c.checkedBy.isEmpty ? "Not checked by a second AI." : "Checked by \(c.checkedBy.formatted(.list(type: .and)))."
        let said = [c.writtenBy.map { "Written by \($0)." }, checked].compactMap { $0 }.joined(separator: " ")
        return c.saidByFile == true && record?.checks.isEmpty == true ? "Added from a file, which says: \(said.prefix(1).lowercased() + said.dropFirst())" : said
    }
    /// The names alone: from here, and from the file it came in.
    func credits(_ pack: InstalledPack) -> PackCredits {
        let record = PackRecord.load(pack.packID)
        var c = record?.credits ?? PackCredits()
        c.writtenBy = making.first { $0.packID == pack.packID.lowercased() }?.writtenBy ?? c.writtenBy
        for n in (record?.checks ?? []).compactMap(\.checkedBy) where !c.checkedBy.contains(n) { c.checkedBy.append(n) }
        return c
    }

    /// Take a pack out of the library. Your reading history stays, and should the pack come
    /// back, so do its read marks.
    func remove(_ pack: InstalledPack) {
        let id = pack.packID.lowercased()
        guard asking[id] == nil else { return }
        CloudCopy.shared.packRemoved(id)
        PackStore.remove(packID: pack.packID)
        forgetMaking(id)
        let gone = Set(pack.cardIDs)
        returnStack.removeAll(where: gone.contains); held = held.filter { !gone.contains($0.key) }
        reloadLibrary()
    }
    /// The same for one card, at the foot of its Sources page (owner, 2026-12-29: there, not on the card).
    func standing(ofCard id: String) -> String? { PackStore.addedPack[id].flatMap { standing($0) } }
    /// The pack's own page again, to have it checked.
    func reopen(_ pack: InstalledPack) -> PackInTheMaking? {
        let id = pack.packID.lowercased()
        var m = making.first { $0.packID == id } ?? PackInTheMaking(packID: id, topic: pack.title, count: pack.cardIDs.count, prompt: nil, started: .now, stage: .secondOpinion,
                                                                    quotes: PackRecord.load(pack.packID)?.quotes)
        if m.stage == .ready { m.stage = .secondOpinion }
        if m.stage == .secondOpinion { m.shelved = true; m.trouble = nil }
        updateMaking(m)
        return m
    }

    func forgetMaking(_ packID: String) {
        making.removeAll { $0.packID == packID }
        Making.save(making)
    }

    /// The same request, to be answered directly: the pack waits here while the AI writes.
    func startWriting(topic: String, count: Int) -> String {
        _ = startMaking(topic: topic, count: count)
        var m = making[making.count - 1]
        m.firstID = CommissionPrompt.reserveBlock(avoiding: Set(cards.map(\.id)))
        updateMaking(m)
        return m.packID
    }

    /// A pack was added. If you asked for it here, or its cards quote their sources, its
    /// page opens and the quotations are looked up.
    private func packArrived(_ p: ImportPreview) -> Bool {
        let id = p.manifest.pack_id.lowercased()
        let asked = making.first { $0.packID == id }
        // Written and checked before it was given to you: nothing to wait for.
        if asked == nil, let c = p.manifest.credits, !c.checkedBy.isEmpty {
            var record = PackRecord.load(p.manifest.pack_id) ?? PackRecord(packID: p.manifest.pack_id, title: p.manifest.title)
            record.credits = PackCredits(writtenBy: c.writtenBy.map { String($0.prefix(40)) }, checkedBy: c.checkedBy.prefix(4).map { String($0.prefix(40)) }, saidByFile: true)
            try? record.save()
            return false
        }
        let quotes = Making.installed(p.manifest.pack_id)?.cards.contains { c in
            (c["sources"] as? [[String: Any]] ?? []).contains { $0["quote"] != nil } } ?? false
        guard asked != nil || quotes else { return false }
        updateMaking(PackInTheMaking(packID: id, topic: p.manifest.title, count: p.cards.count, prompt: nil,
                                     started: asked?.started ?? Date(), stage: .lookingUp, quotes: nil,
                                     writtenBy: Self.writer(p.manifest.producer) ?? asked?.writtenBy))
        arrivedMaking = id
        return true
    }
    /// Once the import sheet has closed, the new pack's page takes its place.
    func openArrived() {
        guard let id = arrivedMaking else { return }
        arrivedMaking = nil; openMaking = id
    }

    /// The writer's name, if the pack gives one (older prompts put a note there instead).
    private static func writer(_ producer: String?) -> String? {
        guard let s = producer?.trimmingCharacters(in: .whitespaces), !s.isEmpty, s.count <= 40,
              s.range(of: "(?i)microdoc|micro doc|<|test", options: .regularExpression) == nil else { return nil }
        return s
    }

    /// Open the sources and look for every quotation, then wait for a second opinion.
    func lookUpQuotes(_ packID: String, progress: @escaping @Sendable (Int, Int) -> Void) async {
        guard var m = making.first(where: { $0.packID == packID }), let have = installedPack(packID) else { return }
        let check = await QuoteCheck.run(have.cards, reader: pageReader, progress: progress)
        guard !Task.isCancelled else { return }
        m.quotes = check; m.stage = .secondOpinion
        updateMaking(m)
        var record = PackRecord.load(have.pack.packID) ?? PackRecord(packID: have.pack.packID, title: have.pack.title)
        record.quotes = check
        try? record.save()
    }

    func installedPack(_ packID: String) -> (pack: InstalledPack, cards: [[String: Any]], raw: Data)? {
        // Pack ids are written in either case; the page remembers them in lower case.
        PackStore.installed().last { $0.packID.lowercased() == packID }.flatMap { Making.installed($0.packID) }
    }

    /// The second AI's reply: find the list in it, put in what holds up, keep the record.
    func takeAnswer(_ reply: String, for packID: String, arrived: (CheckAnswer) -> Void = { _ in },
                    progress: @Sendable (Int, Int) -> Void = { _, _ in }) async throws -> PackRecord.Check {
        guard let answer = CheckAnswer.find(in: reply) else {
            throw reply.contains("# Find the mistakes in these cards") ? AnswerError.ownPrompt : AnswerError.noList
        }
        guard let have = installedPack(packID) else { throw PackError.missing("cards.json") }
        if let other = answer.pack_id, UUID(uuidString: other) != nil, other.lowercased() != packID { throw AnswerError.otherPack }
        arrived(answer)
        let check = try await Making.apply(answer, to: have.pack.packID, library: cards, reader: pageReader, progress: progress)
        land(Set(check.results.filter { $0.outcome.isApplied }.map(\.correction.card)))
        if var m = making.first(where: { $0.packID == packID }) { m.stage = .ready; m.trouble = nil; updateMaking(m) }
        return check
    }

    enum AnswerError: LocalizedError {
        case noList, otherPack, ownPrompt
        var errorDescription: String? {
            switch self {
            case .noList: return "I couldn't find the list in what you pasted. Copy the AI's whole answer and try again."
            case .ownPrompt: return "That\u{2019}s still the text MicroDoc copied. Paste it into the other AI first, then copy its answer."
            case .otherPack: return "That answer is about a different pack."
            }
        }
    }

    // MARK: Browsing

    func cards(inCategory c: String) -> [Card] { cards.filter { $0.category == c }.sorted { $0.headline < $1.headline } }
    func cards(inEra e: Int) -> [Card] {
        cards.filter { $0.centuryStart == e }.sorted { ($0.date?.start ?? 0, $0.headline) < ($1.date?.start ?? 0, $1.headline) }
    }

    /// Jump from a browse list to a card, remembering where you were.
    /// The page changes only after the browse sheet has fully closed (see ReaderView
    /// onDismiss): changing a paging TabView's selection mid-dismissal makes it snap
    /// back to a stale page (reproduced 2026-11-30).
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
        endWelcome()          // you found your own way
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

    /// Start fresh: clears every read mark. Order and position are kept.
    func resetReading() {
        for id in Array(reading.read.keys) { reading.markUnread(id) }
        reading.startedFresh = Date().wholeSecond
        saveReading()
    }

    /// Set out fresh pictures for the widget: subjects you haven't read.
    func publishWidgetPictures() { WidgetPublisher.publish(cards: cards) { self.reading.read[$0] != nil } }

    /// Mark any set of cards read or unread (card, category, era, pack — or everything).
    func setRead(_ ids: [String], _ isRead: Bool) {
        for id in ids { isRead ? reading.markRead(id) : reading.markUnread(id) }
        saveReading()
    }

    func cards(inPack packKey: String) -> [Card] {
        guard let pack = PackStore.installed(packKey) else { return [] }
        let ids = Set(pack.cardIDs)
        return cards.filter { ids.contains($0.id) }.sorted { $0.headline < $1.headline }
    }

    /// Re-deal the varied order with a new seed (testing).
    func reshuffle() {
        let id = currentCard?.id
        reading.orderSeed = UInt64.random(in: 1...UInt64.max)
        cards = ReadingOrder.arrange(cards, seed: reading.orderSeed!, unreadFirst: nil)
        saveReading()
        if let id, let i = deck.firstIndex(where: { !$0.isRecall && $0.card.id == id }) { page = i } else { page = 0 }
    }

    /// Records the subject being left: a one-card subject on screen long enough is
    /// read; a deep one is seen (it becomes read when you reach its last page).
    func commitDwell(force: Bool = false) {
        noteActivity(ending: true)
        guard welcomePage == nil, let card = currentCard else { saveReading(); return }
        recordDwell(card, force: force)
        saveReading()
    }

    private func recordDwell(_ card: Card, force: Bool = false) {
        guard !Listener.shared.withholdsMarks else { return }       // heard on the way to sleep
        let dwell = Date().timeIntervalSince(pageShownAt)
        if !card.isDeep {
            // A one-card subject (cover + its closing thought) is read after a few
            // seconds on the cover, or by reaching the closing.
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
            // Seen once is enough for "Updated".
            if Date().timeIntervalSince(pageShownAt) >= ReadingState.seenAfterSeconds { reading.setUpdated(c.id, false) }
            letGo(c.id)
        }
        noteActivity()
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
        saveReading()
        Listener.shared.moved(forward: page > old)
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

    /// Related subjects (Relatives: linked either way, or in the same constellation)
    /// are dealt well apart, about a sitting's worth of subjects, so each one comes
    /// back to mind when the next appears. Best effort: a large constellation can't
    /// always be spread this far.
    static let constellationGap = 15
    static func spreadConstellations(_ order: [Card]) -> [Card] {
        let rel = Relatives(order).relatives
        var out = order
        func linked(_ a: Card, _ b: Card) -> Bool { rel[a.id]?.contains(b.id) == true }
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
        // Shuffle each category in a fixed (sorted) order: a Dictionary's own order changes
        // from launch to launch, which made the whole order reshuffle on every launch
        // (found by the accessibility audit, 2026-12-17).
        var groups = Dictionary(grouping: cards.sorted { $0.id < $1.id }, by: \.category)
        for k in groups.keys.sorted() { groups[k] = groups[k]!.shuffled(using: &rng) }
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

/// What "related" means, defined once and used everywhere (More like this, the
/// constellation named under it, and the spacing of the reading order): two subjects
/// are related if either card names the other, or if they share a constellation.
/// Links to subjects you don't have are ignored, and so is a card naming itself.
struct Relatives {
    let relatives: [String: Set<String>]
    /// Constellation id -> (name, member ids; the hub first), across every installed pack.
    let constellations: [String: (name: String, members: [String])]

    init(_ cards: [Card]) {
        let ids = Set(cards.map(\.id))
        var rel: [String: Set<String>] = [:]
        var cons: [String: (name: String, members: [String])] = [:]
        for c in cards {
            for r in c.related ?? [] where ids.contains(r.id) && r.id != c.id {
                rel[c.id, default: []].insert(r.id); rel[r.id, default: []].insert(c.id)
            }
            for k in c.constellations ?? [] {
                var e = cons[k.id] ?? (k.name, [])
                if k.hub == true { e.members.insert(c.id, at: 0) } else { e.members.append(c.id) }
                cons[k.id] = e
            }
        }
        for (_, e) in cons {
            for a in e.members { for b in e.members where a != b { rel[a, default: []].insert(b) } }
        }
        relatives = rel
        constellations = cons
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
