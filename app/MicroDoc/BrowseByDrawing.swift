//  BrowseByDrawing.swift — find a card by its picture (owner, 2026-12-28): a strip to
//  swipe in My Canon, and the whole library as a wall of drawings. New order every time.

import SwiftUI

// ==== LEGO START: 37 Browse by Drawing (Strip, Wall) ====

/// A drawing you can tap to go to its card.
private struct DrawingDoor: View {
    let card: Card
    @Environment(AppModel.self) private var model
    var body: some View {
        if let art = card.drawnPicture {
            Button { model.jump(to: card.id) } label: { SmallDrawing(file: art.file).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityLabel(card.headline)
                .accessibilityValue(art.description ?? "")
        }
    }
}

/// A few drawings to swipe through, in My Canon.
struct DrawingStrip: View {
    @Environment(AppModel.self) private var model
    @State private var cards: [Card] = []
    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 20) { ForEach(cards) { DrawingDoor(card: $0).frame(width: 168, height: 126) } }
        }
        .frame(height: 126)
        .scrollIndicators(.hidden)
        .contentMargins(.horizontal, 24, for: .scrollContent)
        .padding(.horizontal, -24)                       // to the edges of the page, so it looks like it goes on
        .accessibilityHidden(true)                       // VoiceOver gets the same drawings from the row below, without 30 stops here
        .onAppear { if cards.isEmpty { cards = Array(model.drawnCards.shuffled().prefix(30)) } }
    }
}

/// Every drawing in the library, only the drawings.
struct DrawingWall: View {
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var p
    @Environment(\.dynamicTypeSize) private var type
    @State private var cards: [Card] = []
    var body: some View {
        ScrollViewReader { reader in
            VStack(alignment: .leading, spacing: 0) {
                Text("By drawing.").pageTitle(p)
                    .padding(.top, 8).padding(.bottom, 20)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: type.isAccessibilitySize ? 300 : 150), spacing: 20)], spacing: 28) {
                    ForEach(cards) { DrawingDoor(card: $0).id($0.id) }
                }
            }
        }
        .onAppear { if cards.isEmpty { cards = model.drawnCards.shuffled() } }
    }
}

/// A drawing at a size for lists. Lets go of it when it scrolls away: a wall of hundreds
/// would otherwise fill the phone's memory.
struct SmallDrawing: View {
    let file: String
    @Environment(\.palette) private var p
    private enum Shown { case drawing(LineDrawing), picture(UIImage) }        // a picture: from an older pack
    @State private var shown: Shown?
    var body: some View {
        Color.clear.aspectRatio(4 / 3, contentMode: .fit)
            .overlay {
                switch shown {
                case .drawing(let d): DrawingView(drawing: d, ink: p.headline, aside: true)
                case .picture(let i): Image(uiImage: i).renderingMode(.template).resizable().scaledToFit().foregroundStyle(p.headline)
                case nil: EmptyView()
                }
            }
            .task {
                guard shown == nil, let url = PackStore.imageURLs[file] else { return }
                let small = await Task.detached { () -> Shown? in
                    if url.pathExtension == "svg" { return LineDrawing(file: url).map(Shown.drawing) }
                    guard let full = UIImage(contentsOfFile: url.path), full.size.width > 0 else { return nil }
                    return full.preparingThumbnail(of: CGSize(width: 520, height: 520 * full.size.height / full.size.width)).map(Shown.picture)
                }.value
                if !Task.isCancelled { set(small) }
            }
            .onDisappear { set(nil) }
    }
    private func set(_ new: Shown?) {
        shown = new
    }
}

extension AppModel {
    var drawnCards: [Card] { cards.filter { $0.drawnPicture.map { PackStore.imageURLs[$0.file] != nil } ?? false } }
}

// ==== LEGO END: 37 Browse by Drawing (Strip, Wall) ====
