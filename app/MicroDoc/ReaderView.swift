//  ReaderView.swift — opens straight onto a subject. Swipe up for the next subject,
//  down for the previous one; sideways moves through a subject's own pages
//  (CardView). No feed, and nothing plays unless you ask (Listener). The library has an explicit end.

import StoreKit
import SwiftUI
import SafariServices

// ==== LEGO START: 9 Reader (Pager, End Page, Sheets) ====

struct ReaderView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var deviceType

    /// The vertical pager's own position. Changes are handed to the model only once a
    /// swipe has settled: updating reading state mid-swipe re-rendered the pages and
    /// could stop the scroll halfway between two subjects (owner, 2026-12-03).
    @State private var position: Int?
    @State private var scrollIdle = true

    var body: some View {
        @Bindable var model = model
        let scheme = resolvedScheme
        // The one palette, chosen here and handed to every screen and sheet.
        let palette = Palette.of(scheme, contrast)
        GeometryReader { outer in
            let safe = outer.pageInsets
            ScrollView(.vertical) {
                LazyVStack(spacing: 0) {
                    ForEach(0...model.deck.count, id: \.self) { i in
                        Group {
                            if i < model.deck.count {
                                switch model.deck[i] {
                                case .subject(let c): CardView(card: c, safeArea: safe)
                                case .recall(let c): RecallView(card: c, safeArea: safe)
                                }
                            } else {
                                EndPage(total: model.cards.count, read: model.readCount, safeArea: safe)
                            }
                        }
                        .containerRelativeFrame([.horizontal, .vertical])
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollIndicators(.hidden)
            .scrollPosition(id: $position)
            .onScrollPhaseChange { _, phase in
                scrollIdle = phase == .idle
                if scrollIdle, let p = position, p != model.page { model.page = p }
            }
            .onChange(of: position) { _, p in
                if scrollIdle, let p, p != model.page { model.page = p }
            }
            .onChange(of: model.page, initial: true) { _, p in
                // Programmatic moves (jumps, BACK, tests) drive the pager.
                if position != p { position = p }
            }
            .ignoresSafeArea()
            .modifier(ListeningRest())
            .modifier(WelcomeOver(safeArea: safe))
            .modifier(ReadingSize(room: PageMetrics.room(outer.size)))
            .environment(\.fold, outer.fold(safe))
            .background { ArrowKeys() }
        }
        .background(palette.background.ignoresSafeArea())
        .preferredColorScheme(model.appearance == .system ? nil : scheme)
        .environment(\.colorScheme, scheme)
        .environment(\.palette, palette)
        .modifier(AppTextSize())
        .onChange(of: deviceType, initial: true) { _, t in TextSize.shared.device = t }
        .fullScreenCover(item: Binding(get: { model.browserURL.map(IdentifiedURL.init) },
                                       set: { model.browserURL = $0?.url })) { item in
            SourceBrowser(url: item.url, reader: model.sourcesInReader && model.browserAllowsReader,
                          style: model.sourcesDark ? (scheme == .dark ? .dark : .light) : .light)
                .ignoresSafeArea()
        }
        .fullScreenCover(isPresented: Binding(get: { model.enlargedImageCardID != nil },
                                              set: { if !$0 { model.closeImage() } })) {
            if let card = model.enlargedCard {
                ImageViewer(card: card)
                    .modifier(AppTextSize())
                    .environment(model)
                    .environment(\.colorScheme, scheme)
                    .environment(\.palette, palette)
            }
        }
        .popUp(isPresented: Binding(get: { model.linksCardID != nil }, set: { if !$0 { model.linksCardID = nil } }),
               onDismiss: { model.openPendingLink() }) {
            if let c = model.cards.first(where: { $0.id == model.linksCardID }) {
                LinksView(card: c).environment(model).environment(\.colorScheme, scheme).environment(\.palette, palette)
            }
        }
        .popUp(isPresented: Binding(get: { model.openMaking != nil }, set: { if !$0 { model.openMaking = nil } })) {
            if let id = model.openMaking {
                MakingView(packID: id).environment(model).environment(\.colorScheme, scheme).environment(\.palette, palette)
            }
        }
        .popUp(item: $model.pendingImport, onDismiss: { model.openArrived() }) { preview in
            ImportView(preview: preview)
                .environment(model)
                .environment(\.colorScheme, scheme)
                .environment(\.palette, palette)
                .interactiveDismissDisabled()
        }
        .alert(model.importMessage ?? "", isPresented: Binding(get: { model.importMessage != nil },
                                                             set: { if !$0 { model.importMessage = nil } })) {
            if let first = model.importedFirst {
                Button("Start reading") { model.importMessage = nil; model.importedFirst = nil; model.jump(to: first) }
                Button("Later", role: .cancel) { model.importMessage = nil; model.importedFirst = nil }
            } else {
                Button("OK", role: .cancel) { model.importMessage = nil }
            }
        }
        .onOpenURL { url in model.receive(url) }
        .popUp(item: $model.browse, onDismiss: { model.completePendingJump() }) { target in
            BrowseView(target: target)
                .environment(model)
                .environment(\.colorScheme, scheme)
                .environment(\.palette, palette)
        }
        .onChange(of: scheme, initial: true) { _, s in model.effectiveColorScheme = s }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { model.commitDwell(); model.publishWidgetPictures(); CloudCopy.shared.leaving() }
            if phase == .active { model.readAgain(); model.resumeActivity(); CloudCopy.shared.opened(); Task { await model.resumeAsking() } }
        }
        .sheet(isPresented: $model.listeningControls) {
            ListeningSheet().modifier(AppTextSize()).environment(model).environment(\.colorScheme, scheme).environment(\.palette, palette)
        }
        .onChange(of: model.isCovered) { _, now in Listener.shared.covered(now) }
        .statusBarHidden(false)
        .modifier(RatingWhenDue())
    }

    private var resolvedScheme: ColorScheme {
        switch model.appearance {
        case .system: return systemScheme
        case .light: return .light
        case .dark: return .dark
        }
    }
}

/// The cards' words: a step larger where there is an iPad's room, and as set in My Canon.
private struct ReadingSize: ViewModifier {
    let room: PageMetrics.Room
    func body(content: Content) -> some View {
        content.dynamicTypeSize(TextSize.shared.reading())
            .onChange(of: room, initial: true) { _, r in TextSize.shared.room = r }
    }
}

/// With a keyboard (a Mac, an iPad) the arrow keys turn the pages as the swipes do: right for the
/// next page, down for the next subject. The space bar starts and pauses the reading aloud.
private struct ArrowKeys: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        Group {
            key(.rightArrow) { model.right() }
            key(.leftArrow) { model.left() }
            key(.downArrow) { model.next() }
            key(.upArrow) { model.previous() }
            key(.space) { Listener.shared.toggle() }
        }
        .opacity(0).accessibilityHidden(true)
    }
    private func key(_ k: KeyEquivalent, _ turn: @escaping () -> Void) -> some View {
        Button("", action: turn).keyboardShortcut(k, modifiers: [])
    }
}

private struct IdentifiedURL: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

/// The explicit end of the library: no infinite anything. Says plainly where you
/// are and offers the way back to the beginning.
struct EndPage: View {
    let total: Int
    let read: Int
    var safeArea = EdgeInsets()
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var p

    var body: some View {
        PageFrame(safeArea: safeArea) {
            HStack { Text("END OF THE LIBRARY"); Spacer() }
                .frame(minHeight: PageMetrics.headerMin)
        } middle: {
            // The page scrolls only when it can't fit (the largest text sizes).
            ViewThatFits(in: .vertical) {
                content
                ScrollView { content }
            }
        } footer: {
            Button("MICRODOC") { model.browse = .canon }
                .buttonStyle(.plain).frame(minHeight: PageMetrics.footerMin).hitTarget()
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel("MicroDoc, My Canon").accessibilityInputLabels(["MicroDoc", "My Canon"])
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(p.background)
    }

    private var content: some View {
        words.frame(maxWidth: 560, alignment: .leading).frame(maxWidth: .infinity)
    }
    private var words: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer()
            Text("You\u{2019}ve reached the end of the library.")
                .pageTitle(p)
                .fixedSize(horizontal: false, vertical: true)
            Text("\(read) of \(total) subjects read. The library is finite on purpose; new subjects arrive with updates and packs.")
                .font(Typeface.body).foregroundStyle(p.body)
                .fixedSize(horizontal: false, vertical: true)
            Button { model.startOver() } label: {
                Text.onward("Start again from the beginning")
                    .font(Typeface.body).foregroundStyle(p.headline)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 10)
            }
            .hitTarget()
            .buttonStyle(.plain)
            Text("Or swipe down to go back.").smallNote(p)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
    }
}

/// Waits out a quiet stay on a subject's last page, looks again, and only then notes the
/// request and makes it. Turning a page or opening anything cancels the wait.
private struct RatingWhenDue: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview

    private struct Moment: Equatable { let page: Int, due: Bool }
    private var due: Bool { RatingAsk.verdict(model.ratingFacts(inFront: scenePhase == .active)) == .ask }

    func body(content: Content) -> some View {
        content.task(id: Moment(page: model.page, due: due)) {
            guard due else { return }
            try? await Task.sleep(for: .seconds(RatingAsk.quietSeconds))
            guard !Task.isCancelled, due else { return }
            RatingAsk.askedVersion = RatingAsk.version
            requestReview()
        }
    }
}

// ==== LEGO END: 9 Reader (Pager, End Page, Sheets) ====

// ==== LEGO START: 10 Source Browser (In-App Safari) ====

/// Read further without leaving the app. SFSafariViewController has no editable
/// address bar, keeps transport security, and offers its own "Open in Safari".
/// By default it opens in Reader when the page supports it (clean text that follows
/// your text size) and in MicroDoc's light or dark look; both can be switched off in
/// My Canon, and Reader can be left for any one page with Safari's own button.
struct SourceBrowser: UIViewControllerRepresentable {
    let url: URL
    var reader = true
    var style: UIUserInterfaceStyle = .unspecified
    func makeUIViewController(context: Context) -> SFSafariViewController {
        let config = SFSafariViewController.Configuration()
        config.entersReaderIfAvailable = reader
        let vc = SFSafariViewController(url: url, configuration: config)
        vc.dismissButtonStyle = .close
        vc.overrideUserInterfaceStyle = style
        return vc
    }
    func updateUIViewController(_ vc: SFSafariViewController, context: Context) {}
}

// ==== LEGO END: 10 Source Browser (In-App Safari) ====
