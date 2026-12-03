//  CanonView.swift — My Canon (what you've read, by category) and the browse
//  lists you reach by tapping a card's category or year. Understated numbers,
//  no celebration, no pressure: a library you're building, not a score.

import SwiftUI

// ==== LEGO START: 14 My Canon & Browse (Index, Category, Era, Lists) ====

/// What the browse sheet is showing.
enum BrowseTarget: Hashable, Identifiable {
    case canon
    case category(String)
    case era(Int)            // century start, e.g. 1900, or -400 for 400s BCE
    case pack(String)        // installed pack key "<uuid>@<version>"
    case packs               // the list of installed packs
    case guide               // How MicroDoc works

    var id: String {
        switch self {
        case .canon: return "canon"
        case .category(let c): return "cat:\(c)"
        case .era(let e): return "era:\(e)"
        case .pack(let k): return "pack:\(k)"
        case .packs: return "packs"
        case .guide: return "guide"
        }
    }

    static func eraLabel(_ start: Int) -> String {
        start < 0 ? "\(-start)s BCE" : "\(start)s"
    }
}

struct BrowseView: View {
    let target: BrowseTarget
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var path: [BrowseTarget] = []
    @State private var pickingFile = false
    @State private var commissioning = false
    @State private var confirmFreshStart = false
    @State private var confirmListUnread: [String]? = nil

    var body: some View {
        let p = Palette.of(scheme)
        NavigationStack(path: $path) {
            page(target, p)
                .navigationDestination(for: BrowseTarget.self) { page($0, p) }
        }
        .tint(p.secondary)
    }

    @ViewBuilder
    private func page(_ t: BrowseTarget, _ p: Palette) -> some View {
        if t == .guide {
            GuideView()
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") { model.browse = nil }
                            .font(Typeface.label).tracking(1).textCase(.uppercase).foregroundStyle(p.secondary)
                    }
                }
        } else {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                switch t {
                case .canon: canon(p)
                case .category(let c): list(title: c, cards: model.cards(inCategory: c), showYear: true, p)
                case .era(let e): list(title: BrowseTarget.eraLabel(e), cards: model.cards(inEra: e), showYear: false, p)
                case .packs: packsList(p)
                case .guide: EmptyView()
                case .pack(let k):
                    list(title: PackStore.installed().first { $0.id == k }?.title ?? "Pack", cards: model.cards(inPack: k), showYear: true, p)
                }
            }
            .padding(.horizontal, 24).padding(.bottom, 32)
        }
        .background(p.background.ignoresSafeArea())
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Done") { model.browse = nil }
                    .font(Typeface.label).tracking(1).textCase(.uppercase).foregroundStyle(p.secondary)
            }
        }
        .toolbarBackground(p.background, for: .navigationBar)
        }
    }

    // MARK: My Canon

    @ViewBuilder
    private func canon(_ p: Palette) -> some View {
        let s = model.canonStats
        Text("My Canon.").font(Typeface.endTitle).foregroundStyle(p.headline).padding(.top, 8).padding(.bottom, 16)
        row(p) { Text("\(s.cardsRead) \(s.cardsRead == 1 ? "card" : "cards") read") ; Spacer(); Text("of \(s.cards)").foregroundStyle(p.secondary) }
        row(p) { Text("\(s.subjectsExplored) \(s.subjectsExplored == 1 ? "subject" : "subjects") explored"); Spacer(); Text("of \(s.subjects)").foregroundStyle(p.secondary) }
        if s.cardsSeen > 0 {
            row(p) { Text("\(s.cardsSeen) seen but not finished"); Spacer() }
        }

        sectionLabel("By category", p)
        ForEach(s.categories, id: \.name) { c in
            Button { path.append(.category(c.name)) } label: {
                VStack(alignment: .leading, spacing: 8) {
                    HStack { Text(c.name).foregroundStyle(p.body); Spacer(); Text("\(c.read) / \(c.total)").foregroundStyle(p.secondary) }
                    ProgressBar(fraction: c.total == 0 ? 0 : Double(c.read) / Double(c.total), p: p)
                }
                .padding(.vertical, 12)
                .overlay(alignment: .bottom) { Rectangle().fill(p.hairline).frame(height: 1) }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }

        if !s.recent.isEmpty {
            sectionLabel("Recently read", p)
            ForEach(s.recent) { card in cardRow(card, p) }
        }
        Text("Read means you reached the end: the last page of a subject's story, or a few seconds on a one-page card. Seen means you saw its first page.")
            .font(Typeface.label).foregroundStyle(p.secondary).padding(.top, 20)

        Button { path.append(.guide) } label: {
            row(p) { Text("How MicroDoc works"); Spacer(); Text("›").foregroundStyle(p.secondary) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).padding(.top, 8)

        sectionLabel("Library", p)
        let packs = Set(PackStore.installed().map(\.packID))     // each pack once, however many versions
        Button { path.append(.packs) } label: {
            row(p) {
                Text("\(model.cards.count) cards from \(packs.count) \(packs.count == 1 ? "pack" : "packs")")
                Spacer(); Text("›").foregroundStyle(p.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)

        sectionLabel("Pictures", p)
        Picker("Pictures", selection: Binding(get: { model.pictureMode }, set: { model.pictureMode = $0 })) {
            Text("Photographs").tag(PictureMode.photos)
            Text("Drawings").tag(PictureMode.drawings)
        }
        .pickerStyle(.segmented).padding(.vertical, 8)
        Text(model.pictureMode == .drawings
             ? "House-style drawings where a card has one (\(model.drawingCount) of \(model.cards.count) so far); the photograph otherwise."
             : "The real thing: artworks, covers, places and people.")
            .font(Typeface.label).foregroundStyle(p.secondary)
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
            .font(Typeface.label).foregroundStyle(p.secondary)
        sectionLabel("Add to your library", p)
        Button { pickingFile = true } label: {
            row(p) { Text("Add cards from a file…"); Spacer() }
        }
        .buttonStyle(.plain)
        .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.microdocPack]) { result in
            if case .success(let url) = result { model.beginImport(url) }
        }
        Button { commissioning = true } label: {
            row(p) { Text("Commission a pack…"); Spacer() }
        }
        .buttonStyle(.plain)
        Button { confirmFreshStart = true } label: {
            row(p) { Text("Start fresh (mark everything unread)").foregroundStyle(p.secondary); Spacer() }
        }
        .buttonStyle(.plain)
        .confirmationDialog("Mark all \(model.cards.count) cards as unread?", isPresented: $confirmFreshStart, titleVisibility: .visible) {
            Button("Mark everything unread", role: .destructive) { model.resetReading() }
        } message: { Text("Your past reading is kept in your history; only the read marks are cleared.") }
        .sheet(isPresented: $commissioning) {
            CommissionView().environment(model).environment(\.colorScheme, scheme)
        }
    }

    @ViewBuilder
    private func packsList(_ p: Palette) -> some View {
        Text("Packs").font(Typeface.endTitle).foregroundStyle(p.headline).padding(.top, 8).padding(.bottom, 12)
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
    private func list(title: String, cards: [Card], showYear: Bool, _ p: Palette) -> some View {
        Text(title).font(Typeface.endTitle).foregroundStyle(p.headline).padding(.top, 8)
        Text("\(cards.filter { model.reading.read[$0.id] != nil }.count) of \(cards.count) read")
            .font(Typeface.label).tracking(1).textCase(.uppercase).foregroundStyle(p.secondary)
            .padding(.top, 4).padding(.bottom, 12)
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
        .font(Typeface.label).tracking(1).textCase(.uppercase).foregroundStyle(p.secondary)
        .buttonStyle(.plain).padding(.top, 20)
        .confirmationDialog("Mark \(confirmListUnread?.count ?? 0) cards as unread?",
                            isPresented: Binding(get: { confirmListUnread != nil }, set: { if !$0 { confirmListUnread = nil } }),
                            titleVisibility: .visible) {
            Button("Mark unread") { if let ids = confirmListUnread { model.setRead(ids, false) }; confirmListUnread = nil }
        }
        Text("Tip: press and hold any card to mark just that one.")
            .font(Typeface.label).foregroundStyle(p.secondary).padding(.top, 8)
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
                        .font(Typeface.label).foregroundStyle(p.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 12)
            .overlay(alignment: .bottom) { Rectangle().fill(p.hairline).frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            if model.reading.read[card.id] != nil {
                Button("Mark as unread") { model.setRead([card.id], false) }
            } else {
                Button("Mark as read") { model.setRead([card.id], true) }
            }
        }
    }

    private func row<C: View>(_ p: Palette, @ViewBuilder _ c: () -> C) -> some View {
        HStack { c() }.font(Typeface.body).foregroundStyle(p.body)
            .padding(.vertical, 12)
            .overlay(alignment: .bottom) { Rectangle().fill(p.hairline).frame(height: 1) }
    }

    private func sectionLabel(_ s: String, _ p: Palette) -> some View {
        Text(s).font(Typeface.label).tracking(1).textCase(.uppercase).foregroundStyle(p.secondary)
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
