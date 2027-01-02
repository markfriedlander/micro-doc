//  CanonView.swift — My Canon (what you've read, by category) and the browse
//  lists you reach by tapping a card's category or year. Understated numbers,
//  no celebration, no pressure: a library you're building, not a score.

import SwiftUI
import UIKit

// ==== LEGO START: 14 My Canon & Browse (Index, Category, Era, Lists) ====

/// What the browse sheet is showing.
enum BrowseTarget: Hashable, Identifiable {
    case canon
    case category(String)
    case era(Int)            // from Card.centuryStart: 1900, or -400 for the 400s BCE
    case pack(String)        // installed pack key "<uuid>@<version>"
    case packs               // the list of installed packs
    case guide               // How MicroDoc works
    case ais                 // Your AIs
    case cloud               // iCloud: the switch and its state
    case drawings            // every drawing, in a new order each time

    var id: String {
        switch self {
        case .canon: return "canon"
        case .category(let c): return "cat:\(c)"
        case .era(let e): return "era:\(e)"
        case .pack(let k): return "pack:\(k)"
        case .packs: return "packs"
        case .guide: return "guide"
        case .ais: return "ais"
        case .cloud: return "cloud"
        case .drawings: return "drawings"
        }
    }

    static func eraLabel(_ start: Int) -> String {
        switch start {
        case 0: return "1st century CE"
        case -1: return "1st century BCE"
        default: return start < 0 ? "\(-start)s BCE" : "\(start)s"
        }
    }
}

struct BrowseView: View {
    let target: BrowseTarget
    @Environment(\.dynamicTypeSize) private var type
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var p
    @Environment(\.colorScheme) private var scheme
    @State private var path: [BrowseTarget] = []
    @State private var width: CGFloat = 0
    @State private var pickingFile = false
    @State private var commissioning = false
    @State private var openMaking: PackInTheMaking?
    @State private var startedPack: String?
    @State private var confirmFreshStart = false
    @State private var confirmListUnread: [String]? = nil

    var body: some View {
        NavigationStack(path: $path) {
            page(target, p)
                .navigationDestination(for: BrowseTarget.self) { page($0, p) }
        }
        .tint(p.secondary)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.microdocPack]) { result in
            if case .success(let url) = result { model.beginImport(url) }
        }
    }

    /// In My Canon, and on the Packs page beside the packs you can save and remove (owner, 2027-01-01).
    private func addFromFile(_ p: Palette) -> some View {
        Button { pickingFile = true } label: { row(p) { Text("Add cards from a file…"); Spacer() }.contentShape(Rectangle()) }
            .buttonStyle(.plain)
    }

    @ViewBuilder
    private func page(_ t: BrowseTarget, _ p: Palette) -> some View {
        if t == .guide {
            GuideView()
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") { model.browse = nil }
                            .smallCaps(p).textCase(.uppercase)
                    }
                }
        } else {
        ScrollViewReader { scroller in
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                switch t {
                case .canon: canon(p)
                case .category(let c): list(title: c, cards: model.cards(inCategory: c), showYear: true, p)
                case .era(let e): list(title: BrowseTarget.eraLabel(e), cards: model.cards(inEra: e), showYear: false, p)
                case .packs: packsList(p)
                case .guide: EmptyView()
                case .ais: YourAIsView()
                case .cloud: CloudView()
                case .drawings: DrawingWall()
                case .pack(let k):
                    let pack = PackStore.installed(k)
                    list(title: pack?.title ?? "Pack", cards: model.cards(inPack: k), showYear: true, about: pack.flatMap(model.standing), added: pack.flatMap { $0.packID == Library.seedPackID ? nil : $0 }, p) {
                        openMaking = pack.flatMap(model.reopen)
                    }
                    .popUp(item: $openMaking) { m in
                        MakingView(packID: m.packID).environment(model).environment(\.colorScheme, scheme).environment(\.palette, p)
                    }
                }
            }
            .pageColumn(t == .canon || t == .drawings ? .infinity : 640)
            .padding(.horizontal, 24).padding(.bottom, 32)
        }
        // Another text size moves everything: the slider stays where you can reach it.
        .onChange(of: TextSize.shared.steps) { scroller.scrollTo("text size", anchor: .center) }
        }
        .background(p.background.ignoresSafeArea())
        .softTop(p)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Done") { model.browse = nil }
                    .smallCaps(p).textCase(.uppercase)
            }
        }
        }
    }

    /// "2 h 40 m", "12 m", or "under a minute".
    static func duration(_ seconds: Double) -> String {
        let m = Int(seconds / 60)
        if m < 1 { return "under a minute" }
        return m >= 60 ? "\(m / 60) h \(m % 60) m" : "\(m) m"
    }

    static func standing(_ s: PackInTheMaking.Stage) -> String {
        switch s {
        case .beingWritten, .writing: return "being written"
        case .lookingUp: return "looking things up"
        case .secondOpinion: return "second opinion"
        case .outForChecking: return "out for checking"
        case .asking: return "being checked"
        case .ready: return "ready"
        }
    }

    // MARK: My Canon

    /// On a wide screen your numbers stand on the left, the categories on the right.
    @ViewBuilder
    private func canon(_ p: Palette) -> some View {
        if width >= 680, !type.isAccessibilitySize {
            HStack(alignment: .top, spacing: 54) {
                VStack(alignment: .leading, spacing: 0) { canonNumbers(p); canonRest(p) }.frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 0) { canonCategories(p) }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .pageColumn(1100)           // in the middle of a wide Mac window
        } else {
            VStack(alignment: .leading, spacing: 0) { canonNumbers(p); canonCategories(p); canonRest(p) }.pageColumn()
        }
    }

    @ViewBuilder
    private func canonNumbers(_ p: Palette) -> some View {
        let s = model.canonStats
        Text("My Canon.").pageTitle(p).padding(.top, 8).padding(.bottom, 16)
        row(p) { Text("\(s.cardsRead) \(s.cardsRead == 1 ? "card" : "cards") read") ; Spacer(); Text("of \(s.cards)").foregroundStyle(p.secondary) }.accessibilityElement(children: .combine)
        row(p) { Text("\(s.subjectsExplored) \(s.subjectsExplored == 1 ? "subject" : "subjects") explored"); Spacer(); Text("of \(s.subjects)").foregroundStyle(p.secondary) }.accessibilityElement(children: .combine)
        if s.cardsSeen > 0 {
            row(p) { Text("\(s.cardsSeen) seen but not finished"); Spacer() }
        }
        let t = model.readingTime
        row(p) {
            let big = type.isAccessibilitySize      // the largest text: one under the other
            let box = big ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout())
            box {
                Text("Time reading")
                if !big { Spacer() }
                Text("\(Self.duration(t.week)) this week · \(Self.duration(t.total)) since you began")
                    .foregroundStyle(p.secondary).multilineTextAlignment(big ? .leading : .trailing)
            }
        }
        .accessibilityElement(children: .combine)

        sectionLabel("By drawing", p)
        DrawingStrip().padding(.top, 8)
        Button { path.append(.drawings) } label: {
            row(p) { Text("Browse by drawing"); Spacer(); Text.onward().foregroundStyle(p.secondary) }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)

    }

    @ViewBuilder
    private func canonCategories(_ p: Palette) -> some View {
        let s = model.canonStats
        sectionLabel("By category", p)
        ForEach(s.categories, id: \.name) { c in
            Button { path.append(.category(c.name)) } label: {
                VStack(alignment: .leading, spacing: 8) {
                    HStack { Text(c.name).foregroundStyle(p.body); Spacer(); Text("\(c.read) / \(c.total)").foregroundStyle(p.secondary) }
                    ProgressBar(fraction: c.total == 0 ? 0 : Double(c.read) / Double(c.total), p: p)
                }
                .padding(.vertical, 12)
                .underline(p)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func canonRest(_ p: Palette) -> some View {
        let s = model.canonStats
        if !s.recent.isEmpty {
            sectionLabel("Recently read", p)
            ForEach(s.recent) { card in cardRow(card, p) }
        }
        Text("Read means you reached the end: the last page of a subject's story, or a few seconds on a one-page card. Seen means you saw its first page.")
            .smallNote(p).padding(.top, 20)

        Button { path.append(.guide) } label: {
            row(p) { Text("How MicroDoc works"); Spacer(); Text.onward().foregroundStyle(p.secondary) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).padding(.top, 8)

        sectionLabel("Library", p)
        let packs = Set(PackStore.installed().map(\.packID))     // each pack once, however many versions
        Button { path.append(.packs) } label: {
            row(p) {
                Text("\(model.cards.count) cards from \(packs.count) \(packs.count == 1 ? "pack" : "packs")")
                Spacer(); Text.onward().foregroundStyle(p.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)

        if CloudCopy.isOffered {
            Button { path.append(.cloud) } label: {
                row(p) { Text("iCloud"); Spacer(); Text.onward(CloudCopy.shared.isOn ? "on" : "off").foregroundStyle(p.secondary) }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }

        sectionLabel("Text size", p)
        TextSizeSlider().id("text size")

        sectionLabel("Listening", p)
        ListeningControls(sample: model.fewLines)

        sectionLabel("Pictures", p)
        Picker("Pictures", selection: Binding(get: { model.pictureMode }, set: { model.pictureMode = $0 })) {
            Text("Drawings").tag(PictureMode.drawings)
            Text("Photographs").tag(PictureMode.photos)
        }
        .modifier(Segments()).padding(.vertical, 8)
        Text(model.pictureMode == .drawings
             ? (model.drawingCount == model.cards.count
                ? "A line drawing for every subject, made for MicroDoc."
                : "A line drawing for \(model.drawingCount) of your \(model.cards.count) subjects; the others show what they have.")
             : "The real thing where there's one to show: artworks, places and people. The drawing otherwise.")
            .smallNote(p)
        sectionLabel("Sources", p)
        Toggle(isOn: Binding(get: { model.sourcesInReader }, set: { model.sourcesInReader = $0 })) {
            Text("Open in Reader when possible").foregroundStyle(p.body)
        }
        .tint(p.secondary).padding(.vertical, 6)
        Toggle(isOn: Binding(get: { model.sourcesDark }, set: { model.sourcesDark = $0 })) {
            Text("Match dark mode when possible").foregroundStyle(p.body)
        }
        .tint(p.secondary).padding(.vertical, 6)
        Text("Turn either off if a source page looks wrong (missing pictures, odd colours). In Reader you can also leave it for one page with Safari's own button.")
            .smallNote(p)
        let unfinished = model.making.filter(\.isUnfinished)
        if !unfinished.isEmpty {
            sectionLabel("In the making", p)
            ForEach(unfinished) { m in
                Button { openMaking = m } label: {
                    row(p) { Text(m.topic); Spacer(); Text.onward(Self.standing(m.stage)).foregroundStyle(p.secondary) }
                }
                .buttonStyle(.plain)
                .contextMenu { Button("Remove from this list") { model.takeOffList(m) } }
                .accessibilityAction(named: "Remove from this list") { model.takeOffList(m) }
            }
        }
        sectionLabel("Add to your library", p)
        addFromFile(p)
        Button { commissioning = true } label: {
            row(p) { Text("Commission a pack…"); Spacer() }
        }
        .buttonStyle(.plain)
        Button { path.append(.ais) } label: {
            row(p) { Text("Your AIs"); Spacer(); Text.onward(AI.allCases.filter(\.isReady).map(\.rawValue).joined(separator: ", ")).foregroundStyle(p.secondary) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        Button { confirmFreshStart = true } label: {
            row(p) { Text("Start fresh (mark everything unread)").foregroundStyle(p.secondary); Spacer() }
        }
        .buttonStyle(.plain)
        .confirmationDialog("Mark all \(model.cards.count) cards as unread?", isPresented: $confirmFreshStart, titleVisibility: .visible) {
            Button("Mark everything unread", role: .destructive) { model.resetReading() }
        } message: { Text("Your past reading is kept in your history; only the read marks are cleared.") }
        .popUp(item: $openMaking) { m in
            MakingView(packID: m.packID).environment(model).environment(\.colorScheme, scheme).environment(\.palette, p)
        }
        .popUp(isPresented: $commissioning, onDismiss: {
            openMaking = model.making.first { $0.packID == startedPack }; startedPack = nil
        }) {
            CommissionView { startedPack = $0 }.environment(model).environment(\.colorScheme, scheme).environment(\.palette, p)
        }
    }


    @ViewBuilder
    private func packsList(_ p: Palette) -> some View {
        Text("Packs").pageTitle(p).padding(.top, 8).padding(.bottom, 12)
        addFromFile(p)
        Text("Tap a pack you added to save its file or remove it.").smallNote(p).padding(.top, 8).padding(.bottom, 16)
        ForEach(PackStore.installed().reversed()) { pack in
            Button { path.append(.pack(pack.id)) } label: {
                row(p) { Text(pack.title); Spacer(); Text("\(pack.cardIDs.count)").foregroundStyle(p.secondary) }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Lists

    @ViewBuilder
    private func list(title: String, cards: [Card], showYear: Bool, about: String? = nil, added: InstalledPack? = nil, _ p: Palette, ask: @escaping () -> Void = {}) -> some View {
        Text(title).pageTitle(p).padding(.top, 8)
        Text("\(cards.filter { model.reading.read[$0.id] != nil }.count) of \(cards.count) read")
            .smallCaps(p).textCase(.uppercase)
            .padding(.top, 4).padding(.bottom, 12)
        if let about {
            Text(about).font(Typeface.body).foregroundStyle(p.body).padding(.bottom, 4)
            Button(action: ask) { row(p) { Text("Ask an AI to check it"); Spacer(); Text.onward().foregroundStyle(p.secondary) }.contentShape(Rectangle()) }
                .buttonStyle(.plain)
        }
        if let added { PackOut(pack: added) { if path.isEmpty { model.browse = nil } else { path.removeLast() } } }
        ForEach(cards) { card in cardRow(card, p, showYear: showYear) }
        let readIDs = cards.map(\.id).filter { model.reading.read[$0] != nil }
        HStack(spacing: 24) {
            if !readIDs.isEmpty {
                Button("Mark all unread") { confirmListUnread = readIDs }
            }
            if readIDs.count < cards.count {
                Button("Mark all read") { model.setRead(cards.map(\.id), true) }
            }
        }
        .smallCaps(p).textCase(.uppercase)
        .buttonStyle(.plain).padding(.top, 20)
        .confirmationDialog("Mark \(confirmListUnread?.count ?? 0) cards as unread?",
                            isPresented: Binding(get: { confirmListUnread != nil }, set: { if !$0 { confirmListUnread = nil } }),
                            titleVisibility: .visible) {
            Button("Mark unread") { if let ids = confirmListUnread { model.setRead(ids, false) }; confirmListUnread = nil }
        }
        Text("Tip: press and hold any card to mark just that one.")
            .smallNote(p).padding(.top, 8)
    }

    private func cardRow(_ card: Card, _ p: Palette, showYear: Bool = false) -> some View {
        Button { model.jump(to: card.id) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Circle().fill(model.reading.read[card.id] != nil ? p.secondary : .clear)
                    .overlay(Circle().stroke(p.secondary, lineWidth: 1))
                    .frame(width: 7, height: 7)
                    .accessibilityLabel(model.reading.read[card.id] != nil ? "Read" : "Unread")
                VStack(alignment: .leading, spacing: 3) {
                    Text(card.headline).font(Typeface.body).foregroundStyle(p.body)
                    Text([card.subject.title, showYear ? card.date?.display : card.category].compactMap { $0 }.joined(separator: " · "))
                        .smallNote(p)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 12)
            .underline(p)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(ReadMark(model: model, id: card.id))
    }

    private func row<C: View>(_ p: Palette, @ViewBuilder _ c: () -> C) -> some View {
        HStack { c() }.font(Typeface.body).foregroundStyle(p.body)
            .padding(.vertical, 12)
            .underline(p)
            .contentShape(Rectangle())      // the gap in the middle answers a finger too
    }

    private func sectionLabel(_ s: String, _ p: Palette) -> some View {
        Text(s.uppercased()).smallCaps(p)
            .accessibilityLabel(s).accessibilityAddTraits(.isHeader)
            .padding(.top, 28).padding(.bottom, 4)
    }
}

struct ProgressBar: View {
    let fraction: Double
    let p: Palette
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rectangle().fill(p.hairline.opacity(0.5))
                Rectangle().fill(p.secondary).frame(width: g.size.width * fraction)
            }
        }
        .frame(height: 2)
        .accessibilityHidden(true)
    }
}

// ==== LEGO END: 14 My Canon & Browse (Index, Category, Era, Lists) ====
