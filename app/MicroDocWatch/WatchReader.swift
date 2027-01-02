//  WatchReader.swift — the screens: subjects one above the other, a subject's pages side by side.

import SwiftUI
import WatchKit

// ==== LEGO START: 54 Watch Reader (Swipes, the Crown, Cover and Pages) ====

struct WatchReader: View {
    private let library = WatchLibrary.shared
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var still
    /// Known before the first drawing: set just after it, the page stayed blank (seen in the simulator, 2027-01-01).
    @State private var position: Int? = WatchLibrary.shared.at

    var body: some View {
        GeometryReader { geo in
            let safe = geo.safeAreaInsets
            if library.isWelcoming {
                WatchWelcome(first: library.cards.indices.contains(library.at) ? library.cards[library.at] : nil, safe: safe)
            } else {
                ScrollView(.vertical) {
                    LazyVStack(spacing: 0) {
                        ForEach(library.cards.indices, id: \.self) { i in
                            WatchSubject(card: library.cards[i], safe: safe, onScreen: i == library.at)
                                .containerRelativeFrame([.horizontal, .vertical])
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.paging)
                .scrollIndicators(.hidden)
                .scrollPosition(id: $position)
                .ignoresSafeArea()
            }
        }
        .background(.black)
        .environment(\.palette, .darkHigh)
        .onChange(of: position) { _, p in if let p { library.moved(to: p) } }
        .onChange(of: phase) { _, now in library.looked(now == .active) }
        .onChange(of: library.at) { _, at in if position != at { withAnimation(still ? nil : .default) { position = at } } }
        #if DEBUG       // what VoiceOver's actions do, for a look at it: -act "Next page,Next subject"
        .task {
            for a in (UserDefaults.standard.string(forKey: "act") ?? "").split(separator: ",") {
                try? await Task.sleep(for: .seconds(2)); Moves.all.first { $0.name == a }?.go()
            }
        }
        #endif
    }
}

/// The Crown goes the up-and-down way only (Mark, 2027-01-01): to the next subject or the previous one, after it has
/// scrolled a long page to its end. One turn, one subject: a spin doesn't run through ten of them.
/// How far to turn is right as it is (Mark, 2027-01-01: "whatever you did, this is good"). It had felt stiff while the
/// page sometimes lost the Crown; the distance itself never changed.
struct Crown: ViewModifier {
    /// Is this the page on screen? It holds the Crown, from deepest inside: any strip that scrolls around it, or
    /// inside it, would take the Crown for itself (seen in the simulator, 2027-01-01).
    let onScreen: Bool
    /// What a turn does, if not that: forward is more than 0.
    var act: ((Int) -> Void)? = nil
    @State private var turned = 0.0
    @State private var gathered = 0.0
    @State private var last = Date.distantPast
    @State private var deafUntil = Date.distantPast
    @FocusState private var mine: Bool

    func body(content: Content) -> some View {
        content
            .focusable(onScreen)
            .focused($mine)
            .focusEffectDisabled()
            .digitalCrownRotation($turned, from: -1_000_000, through: 1_000_000, by: nil, sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: false)
            .onChange(of: turned) { old, new in turn(new - old) }
            // While the app opens or a swipe settles, the strips take it back. Asking once more wasn't always enough
            // (the lesson's third page, 2027-01-01), so it asks until it has it, and then not again.
            // A moment before each: asked for at once, it was taken back hundreds of times a second.
            .task(id: onScreen && !mine) {
                guard onScreen, !mine else { return }
                while true {
                    try? await Task.sleep(for: .milliseconds(300))
                    if Task.isCancelled { return }
                    mine = true
                }
            }
    }

    private func turn(_ d: Double) {
        let now = Date(), library = WatchLibrary.shared
        defer { last = now }
        if act == nil, let scroll = library.longPage(), scroll(d * 60) { gathered = 0; deafUntil = now + 0.4; return }
        if now.timeIntervalSince(last) > 0.5 { gathered = 0 }
        guard now > deafUntil else { return }
        gathered += d
        guard abs(gathered) >= 0.5 else { return }
        let way = gathered > 0 ? 1 : -1, to = library.at + way
        gathered = 0; deafUntil = now + 0.45
        if let act { return act(way) }
        guard library.cards.indices.contains(to) else { return }
        WKInterfaceDevice.current().play(.click)
        library.moved(to: to)
    }
}

/// The swipes as actions, for VoiceOver and the rest: the same four, with the same names, as on the phone.
struct Moves: ViewModifier {
    @MainActor static let all: [(name: String, go: () -> Void)] = [
        ("Next page", { page(1) }), ("Previous page", { page(-1) }), ("Next subject", { subject(1) }), ("Previous subject", { subject(-1) })]
    @MainActor private static func page(_ by: Int) { if WatchLibrary.shared.turn(by) { arrived() } }
    @MainActor private static func subject(_ by: Int) { let l = WatchLibrary.shared, was = l.at; l.moved(to: was + by); if l.at != was { arrived() } }
    /// Once the page has come to rest, VoiceOver begins on the new one.
    @MainActor private static func arrived() { Task { try? await Task.sleep(for: .milliseconds(600)); AccessibilityNotification.ScreenChanged().post() } }

    func body(content: Content) -> some View {
        content.accessibilityActions { ForEach(Self.all, id: \.name) { m in Button(m.name, action: m.go) } }
    }
}

struct WatchSubject: View {
    let card: WatchCard, safe: EdgeInsets, onScreen: Bool
    private let library = WatchLibrary.shared
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.legibilityWeight) private var weight
    @State private var position: Int?
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        // The screen's own size, not a GeometryReader's: its first answer was about three quarters as wide, and the
        // story opened on page 4 instead of 6 (seen in the simulator, 2027-01-01). The app always fills the screen.
        let screen = WKInterfaceDevice.current().screenBounds.size
        Group {
            let room = CGSize(width: screen.width - 2 * WatchPages.side, height: screen.height - WatchPages.top(safe) - WatchPages.bottom)
            let pages = WatchPages.of(card, room, type, bold: weight == .bold)
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(pages) { page in
                        WatchPageView(card: card, page: page, count: pages.count, room: room, safe: safe)
                            .frame(width: screen.width, height: screen.height, alignment: .top)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollIndicators(.hidden)
            .scrollPosition(id: $position)
            .onChange(of: position) { _, n in
                guard let n, onScreen else { return }
                library.turned(card.id, to: n)
                if n == pages.count - 1 { library.finished(card.id) }
            }
            .onChange(of: library.pages[card.id]) { _, n in if let n, onScreen, n != position ?? 0 { withAnimation(still ? nil : .default) { position = n } } }
            .onChange(of: card.id) { position = 0 }         // another story took this place in the order
            .onChange(of: pages.count) { old, new in        // the letters changed size: about the same place
                if let n = position, n > 0 { position = min(new - 1, n * new / max(1, old)) }
            }
            .onChange(of: pages.count, initial: true) { _, n in library.counts[card.id] = n }
            .onAppear {
                let n = min(library.pages[card.id] ?? 0, pages.count - 1)
                if n > 0 { position = n }
            }
        }
        .accessibilityHidden(!onScreen)
    }
}

struct WatchPageView: View {
    let card: WatchCard, page: WatchPage, count: Int?, room: CGSize, safe: EdgeInsets
    @Environment(\.palette) private var p

    var body: some View {
        ZStack(alignment: .topLeading) {
            Text(count.map { "\(page.id + 1) / \($0)" } ?? "").font(.system(size: 11)).monospacedDigit().foregroundStyle(p.secondary)
                .frame(height: safe.top, alignment: .center).padding(.leading, 24)
                .accessibilityLabel("Page \(page.id + 1) of \(count ?? 1)")
            Group {
                // A page that scrolls goes on past the bottom edge, so a cut line says there is more.
                if page.scrolls { LongPage(key: "\(card.id)#\(page.id)", height: room.height + WatchPages.bottom) { words.padding(.bottom, 2 * WatchPages.bottom) } } else { words.frame(height: room.height) }
            }
            .frame(width: room.width)
            .padding(.top, WatchPages.top(safe)).padding(.horizontal, WatchPages.side)
        }
        .accessibilityHidden(!onScreen)
    }

    private var onScreen: Bool {
        let l = WatchLibrary.shared
        return !l.isWelcoming && l.cards[l.at].id == card.id && (l.pages[card.id] ?? 0) == page.id
    }
    private var words: some View { told.modifier(Moves()).modifier(Crown(onScreen: onScreen)) }

    @ViewBuilder private var told: some View {
        if page.kind == .cover { WatchCover(card: card, room: room) } else {
            VStack(alignment: .leading, spacing: 6) {
                if let l = page.label {
                    Text(l.uppercased()).font(Font(WatchPages.labelFont)).tracking(1).foregroundStyle(p.secondary).accessibilityAddTraits(.isHeader)
                }
                Text(page.words).lineSpacing(1.5).foregroundStyle(p.headline).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }
}

/// A page too tall for the screen. It scrolls; at its end, pulling on goes to the next subject, and at its
/// beginning, pulling back goes to the previous one. Only from rest: a long fling stops at the end first.
struct LongPage<Words: View>: View {
    let key: String, height: CGFloat
    @ViewBuilder let words: Words
    private enum End { case top, bottom }
    @State private var resting: End? = .top
    @State private var place = CGRect.zero
    private let pull: CGFloat = 20

    var body: some View {
        ScrollViewReader { to in
            ScrollView {
                words.id("words").background(GeometryReader { g in
                    Color.clear.onChange(of: g.frame(in: .named("long")), initial: true) { _, r in moved(r); listen(to, r) }
                })
            }
            .coordinateSpace(name: "long")
            .frame(height: height)
        }
        .onDisappear { WatchLibrary.shared.longPages[key] = nil }
        .task(id: place) {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            resting = place.maxY <= height + 1 ? .bottom : place.minY >= -1 ? .top : nil
        }
    }

    /// The Crown moves this page by so many points, until it is at that end.
    private func listen(_ to: ScrollViewProxy, _ r: CGRect) {
        let rest = r.height - height
        WatchLibrary.shared.longPages[key] = rest <= 0 ? nil : { by in
            let now = -r.minY, new = min(rest, max(0, now + by))
            guard abs(new - now) > 0.5 else { return false }
            to.scrollTo("words", anchor: UnitPoint(x: 0, y: new / rest)); return true
        }
    }

    private func moved(_ r: CGRect) {
        place = r
        let library = WatchLibrary.shared
        if resting == .bottom, height - r.maxY > pull { resting = nil; library.moved(to: library.at + 1) }
        else if resting == .top, r.minY > pull { resting = nil; library.moved(to: library.at - 1) }
    }
}

struct WatchCover: View {
    let card: WatchCard, room: CGSize
    @Environment(\.palette) private var p
    static let read = NSCache<NSString, Read>()
    final class Read {
        let art: LineDrawing?, ink: CGRect, caption: String?
        init(_ svg: String) { let (d, c) = WatchCard.apart(svg); art = LineDrawing(d); ink = art?.inked() ?? .zero; caption = c }
    }
    private var drawing: Read {
        if let hit = Self.read.object(forKey: card.id as NSString) { return hit }
        let new = Read(card.svg ?? ""); Self.read.countLimit = 12; Self.read.setObject(new, forKey: card.id as NSString); return new
    }

    var body: some View {
        let drawing = drawing
        VStack(spacing: 10) {
            Canvas { c, size in
                guard let art = drawing.art else { return }
                let ink = drawing.ink, k = min(size.width / ink.width, size.height / ink.height)
                let at = CGPoint(x: (size.width - ink.width * k) / 2 - (ink.minX - art.box.minX) * k, y: (size.height - ink.height * k) / 2 - (ink.minY - art.box.minY) * k)
                let pen = p.headline.resolve(in: c.environment).cgColor
                c.withCGContext { art.draw(in: $0, CGRect(origin: at, size: CGSize(width: art.box.width * k, height: art.box.height * k)), ink: pen) }
            }
            // As wide as the glass where it is widest; a tall drawing keeps clear of the round corners.
            .aspectRatio(drawing.ink.height > 0 ? drawing.ink.width / drawing.ink.height : 1, contentMode: .fit)
            .padding(.horizontal, 4 - WatchPages.side)
            .accessibilityElement().accessibilityAddTraits(.isImage).accessibilityLabel("\(card.title). \(card.art ?? "")")
            if let t = drawing.caption {
                Text(t).font(.system(size: 11, design: .monospaced)).tracking(1.6).foregroundStyle(p.secondary).lineLimit(1).minimumScaleFactor(0.6)
            }
        }
        .frame(width: room.width, height: room.height)
        .accessibilityElement(children: .combine)
    }
}

// ==== LEGO END: 54 Watch Reader (Swipes, the Crown, Cover and Pages) ====
