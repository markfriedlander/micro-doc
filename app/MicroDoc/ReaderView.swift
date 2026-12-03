//  ReaderView.swift — opens straight onto a subject. Swipe up for the next subject,
//  down for the previous one; sideways moves through a subject's own pages
//  (CardView). No feed, no autoplay. The library has an explicit end.

import SwiftUI
import SafariServices

// ==== LEGO START: 9 Reader (Pager, End Page, Sheets) ====

struct ReaderView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.scenePhase) private var scenePhase

    /// The vertical pager's own position. Changes are handed to the model only once a
    /// swipe has settled: updating reading state mid-swipe re-rendered the pages and
    /// could stop the scroll halfway between two subjects (owner, 2026-12-03).
    @State private var position: Int?
    @State private var scrollIdle = true

    var body: some View {
        @Bindable var model = model
        let scheme = resolvedScheme
        GeometryReader { outer in
            let safe = outer.safeAreaInsets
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
                // Programmatic moves (jumps, BACK, the antenna) drive the pager.
                if position != p { position = p }
            }
            .ignoresSafeArea()
        }
        .background(Palette.of(scheme).background.ignoresSafeArea())
        .preferredColorScheme(model.appearance == .system ? nil : scheme)
        .environment(\.colorScheme, scheme)
        .modifier(DynamicTypeOverride(size: model.dynamicTypeOverride))
        .fullScreenCover(item: Binding(get: { model.browserURL.map(IdentifiedURL.init) },
                                       set: { model.browserURL = $0?.url })) { item in
            SourceBrowser(url: item.url, reader: model.sourcesInReader,
                          style: model.sourcesDark ? (scheme == .dark ? .dark : .light) : .light)
                .ignoresSafeArea()
        }
        .fullScreenCover(isPresented: Binding(get: { model.enlargedImageCardID != nil },
                                              set: { if !$0 { model.closeImage() } })) {
            if let card = model.enlargedCard {
                ImageViewer(card: card)
                    .environment(model)
                    .environment(\.colorScheme, scheme)
            }
        }
        .sheet(item: $model.pendingImport) { preview in
            ImportView(preview: preview)
                .environment(model)
                .environment(\.colorScheme, scheme)
                .interactiveDismissDisabled()
        }
        .alert(model.importMessage ?? "", isPresented: Binding(get: { model.importMessage != nil },
                                                             set: { if !$0 { model.importMessage = nil } })) {
            Button("OK", role: .cancel) { model.importMessage = nil }
        }
        .onOpenURL { url in model.beginImport(url) }
        .sheet(item: $model.browse, onDismiss: { model.completePendingJump() }) { target in
            BrowseView(target: target)
                .environment(model)
                .environment(\.colorScheme, scheme)
        }
        .onChange(of: scheme, initial: true) { _, s in model.effectiveColorScheme = s }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { model.commitDwell() }
        }
        .statusBarHidden(false)
    }

    private var resolvedScheme: ColorScheme {
        switch model.appearance {
        case .system: return systemScheme
        case .light: return .light
        case .dark: return .dark
        }
    }
}

private struct DynamicTypeOverride: ViewModifier {
    let size: DynamicTypeSize?
    func body(content: Content) -> some View {
        if let size { content.dynamicTypeSize(size) } else { content }
    }
}

private struct IdentifiedURL: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

/// The explicit end of the library: no infinite anything.
struct EndPage: View {
    let total: Int
    let read: Int
    var safeArea = EdgeInsets()
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let p = Palette.of(scheme)
        VStack(alignment: .leading, spacing: 16) {
            Spacer()
            Text("That's the library, for now.")
                .font(Typeface.endTitle).foregroundStyle(p.headline)
            Text("\(read) of \(total) subjects read. New ones arrive as you add packs.")
                .font(Typeface.body).foregroundStyle(p.body)
            Spacer()
            Rectangle().fill(p.hairline).frame(height: 1)
            Text("MICRODOC").font(Typeface.label).tracking(1).foregroundStyle(p.secondary)
                .frame(minHeight: 32)
        }
        .padding(.horizontal, 24).padding(.top, safeArea.top + 12).padding(.bottom, safeArea.bottom + 8)
        .background(p.background)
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
