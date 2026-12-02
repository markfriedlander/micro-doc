//  ReaderView.swift — opens straight onto a card; swipe sideways to move.
//  No feed, no autoplay. The library has an explicit end.

import SwiftUI
import SafariServices

// ==== LEGO START: 9 Reader (Pager, End Page, Sheets) ====

struct ReaderView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var model = model
        let scheme = resolvedScheme
        TabView(selection: $model.page) {
            ForEach(Array(model.cards.enumerated()), id: \.element.id) { i, card in
                CardView(card: card).tag(i)
            }
            EndPage(total: model.cards.count, read: model.readCount)
                .tag(model.cards.count)
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .background(Palette.of(scheme).background.ignoresSafeArea())
        .preferredColorScheme(model.appearance == .system ? nil : scheme)
        .environment(\.colorScheme, scheme)
        .modifier(DynamicTypeOverride(size: model.dynamicTypeOverride))
        .fullScreenCover(item: Binding(get: { model.browserURL.map(IdentifiedURL.init) },
                                       set: { model.browserURL = $0?.url })) { item in
            SourceBrowser(url: item.url).ignoresSafeArea()
        }
        .fullScreenCover(isPresented: Binding(get: { model.enlargedImageCardID != nil },
                                              set: { if !$0 { model.enlargedImageCardID = nil } })) {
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
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let p = Palette.of(scheme)
        VStack(alignment: .leading, spacing: 16) {
            Spacer()
            Text("That's the library, for now.")
                .font(Typeface.endTitle).foregroundStyle(p.headline)
            Text("\(read) of \(total) cards read. New cards arrive as you add packs.")
                .font(Typeface.body).foregroundStyle(p.body)
            Spacer()
            Rectangle().fill(p.hairline).frame(height: 1)
            Text("MICRO DOC").font(Typeface.label).tracking(1).foregroundStyle(p.secondary)
                .frame(minHeight: 32)
        }
        .padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 8)
        .background(p.background)
    }
}

// ==== LEGO END: 9 Reader (Pager, End Page, Sheets) ====

// ==== LEGO START: 10 Source Browser (In-App Safari) ====

/// Read further without leaving the app. SFSafariViewController has no editable
/// address bar, keeps transport security, and offers its own "Open in Safari".
struct SourceBrowser: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        let config = SFSafariViewController.Configuration()
        config.entersReaderIfAvailable = false
        let vc = SFSafariViewController(url: url, configuration: config)
        vc.dismissButtonStyle = .close
        return vc
    }
    func updateUIViewController(_ vc: SFSafariViewController, context: Context) {}
}

// ==== LEGO END: 10 Source Browser (In-App Safari) ====
