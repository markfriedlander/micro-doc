//  CardView.swift — one card, one screen. Structure per DESIGN_SYSTEM.md:
//  category/year → image → headline → body → italic thought → rule → footer.
//  Header, image, headline and footer stay put. If a card is ever a little too
//  long, only the body + closing scroll, fading softly into the paper at the edges.

import SwiftUI

// ==== LEGO START: 7 Card View (Header, Image, Headline, Body, Footer) ====

struct CardView: View {
    let card: Card
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize

    /// The image gives up to two modest steps before the text area scrolls. All
    /// variants are measured in ONE layout pass (ViewThatFits), so the reader never
    /// sees the card adjust itself (the earlier step-by-step approach flickered).
    private static let imageShares: [CGFloat] = [0.36, 0.29, 0.25]
    @State private var scroll = ScrollMetrics()

    var body: some View {
        let p = Palette.of(scheme)
        GeometryReader { geo in
            ViewThatFits(in: .vertical) {
                ForEach(Self.imageShares, id: \.self) { share in
                    layout(p, geo.size, imageShare: share, scrolling: false)
                        .onAppear {
                            model.overflowingCards.remove(card.id)
                            model.overflowPoints[card.id] = nil
                        }
                }
                layout(p, geo.size, imageShare: Self.imageShares.last!, scrolling: true)
                    .frame(height: geo.size.height)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(p.background)
    }

    private func layout(_ p: Palette, _ size: CGSize, imageShare: CGFloat, scrolling: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            header(p)

            CardImage(card: card, palette: p)
                .frame(maxWidth: .infinity)
                .frame(height: min(size.width * 0.75, size.height * imageShare))
                .contentShape(Rectangle())
                .onTapGesture { if CardImage.source(card, mode: model.pictureMode) != nil { model.enlargedImageCardID = card.id } }
                .accessibilityAddTraits(card.image.file != nil ? .isButton : [])
                .accessibilityHint(card.image.file != nil ? "Shows the image full screen" : "")

            Text(card.headline)
                .font(Typeface.headline).foregroundStyle(p.headline)
                .lineSpacing(1).fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .contextMenu {
                    if model.reading.read[card.id] != nil {
                        Button("Mark as unread") { model.setRead([card.id], false) }
                    } else {
                        Button("Mark as read") { model.setRead([card.id], true) }
                    }
                }

            if scrolling {
                scrollingText(p)
            } else {
                textStack(p)
                Spacer(minLength: 8)
            }

            VStack(spacing: 10) {
                Rectangle().fill(p.hairline).frame(height: 1)
                footer(p)
            }
        }
    }

    // MARK: Text (body + closing)

    private func textStack(_ p: Palette) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(Self.markdown(card.body))
                .font(Typeface.body).foregroundStyle(p.body)
                .lineSpacing(7).fixedSize(horizontal: false, vertical: true)
            Text(card.closing)
                .font(Typeface.closing).foregroundStyle(p.body)
                .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 24)          // room to breathe before the closing thought
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Only for cards a little too long: the text scrolls under soft edge fades.
    private func scrollingText(_ p: Palette) -> some View {
        ScrollView(.vertical) {
            textStack(p).padding(.bottom, 10)
        }
        .scrollIndicators(.hidden)
        .onScrollGeometryChange(for: ScrollMetrics.self) { g in
            ScrollMetrics(offset: g.contentOffset.y, content: g.contentSize.height, visible: g.containerSize.height)
        } action: { _, m in
            scroll = m
            model.overflowingCards.insert(card.id)        // instrument: this card scrolls at this size
            model.overflowPoints[card.id] = Int(max(0, m.content - m.visible))
        }
        .mask(fadeMask)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// Soft fades at whichever edge has more text beyond it (no animation on
    /// appearance, so nothing seems to "draw in").
    private var fadeMask: some View {
        let fade: CGFloat = 26
        return VStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                .frame(height: scroll.offset > 1 ? fade : 0)
            Rectangle().fill(.black)
            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: (scroll.content == 0 || scroll.moreBelow) ? fade : 0)
        }
    }

    /// Category and year are doors: tap either to browse. BACK appears after a jump.
    private func header(_ p: Palette) -> some View {
        HStack(spacing: 0) {
            Button(card.category.uppercased()) { model.browse = .category(card.category) }
                .accessibilityHint("Browse \(card.category)")
            if let d = card.date?.display, !d.isEmpty {
                Text(" / ")
                if let era = card.centuryStart {
                    Button(d.uppercased()) { model.browse = .era(era) }
                        .accessibilityHint("Browse the \(BrowseTarget.eraLabel(era))")
                } else {
                    Text(d.uppercased())
                }
            }
            Spacer()
            if !model.returnStack.isEmpty {
                Button("‹ BACK") { model.back() }.accessibilityLabel("Back to previous card")
            }
        }
        .font(Typeface.label).tracking(1).foregroundStyle(p.secondary)
        .buttonStyle(.plain)
        .frame(minHeight: 28)
    }

    private func footer(_ p: Palette) -> some View {
        HStack(spacing: 20) {
            Button("MICRO DOC / \(card.number)") { model.browse = .canon }
                .accessibilityLabel("My Canon")
            Spacer()
            if let x = card.primaryExperience, let url = URL(string: x.url) {
                Button(x.type == "youtube" ? "Watch" : "Listen") { openURL(url) }
                    .accessibilityLabel(x.label ?? "Open link")
            }
            if card.sourceURL != nil {
                Button("Source") { _ = model.openSource() }
            }
        }
        .font(Typeface.label).tracking(1).textCase(.uppercase)
        .foregroundStyle(p.secondary)
        .buttonStyle(.plain)
        .frame(minHeight: 32)   // comfortable tap target without visual chrome
    }

    /// Body text allows *italics* for titles only.
    static func markdown(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(s)
    }
}

struct ScrollMetrics: Equatable {
    var offset: CGFloat = 0, content: CGFloat = 0, visible: CGFloat = 0
    var overflows: Bool { content > visible + 4 }   // ignore sub-line rounding
    var moreAbove: Bool { overflows && offset > 1 }
    var moreBelow: Bool { overflows && offset + visible < content - 1 }
}

// ==== LEGO END: 7 Card View (Header, Image, Headline, Body, Footer) ====

// ==== LEGO START: 8 Card Image (Original, Template Diagram, Missing Slot, Full Screen) ====

struct CardImage: View {
    let card: Card
    let palette: Palette
    @Environment(AppModel.self) private var model

    /// What to show for this card in the current Pictures mode.
    static func source(_ card: Card, mode: PictureMode) -> (file: String, template: Bool, label: String?)? {
        if mode == .drawings, let d = card.drawing { return (d.file, true, d.description) }
        if let f = card.image.file { return (f, card.image.render == "template", card.image.description) }
        if let d = card.drawing { return (d.file, true, d.description) }
        return nil
    }

    var body: some View {
        if let src = Self.source(card, mode: model.pictureMode), let ui = Library.image(named: src.file) {
            if src.template {
                // Drawings and diagrams adapt their ink to the theme.
                Image(uiImage: ui).renderingMode(.template).resizable().scaledToFit()
                    .foregroundStyle(palette.headline)
                    .accessibilityLabel(src.label ?? "Drawing")
            } else {
                // Works keep their own colours in both modes; contain, never crop.
                Image(uiImage: ui).resizable().scaledToFit()
                    .accessibilityLabel(src.label ?? card.subject.title)
            }
        } else {
            // Text-only card: a quiet ruled space, never a substitute picture.
            Rectangle().fill(.clear)
                .overlay(Rectangle().stroke(palette.hairline, style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
                .overlay(
                    Text(card.subject.title.uppercased())
                        .font(Typeface.label).tracking(1.5).foregroundStyle(palette.secondary)
                        .multilineTextAlignment(.center).padding()
                )
                .accessibilityHidden(true)
        }
    }
}

/// Tap an image to see it full screen at its stored resolution; pinch to zoom,
/// double-tap to toggle 2×, tap Done (or swipe down) to return. Credit underneath.
struct ImageViewer: View {
    let card: Card
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    var body: some View {
        let p = Palette.of(scheme)
        ZStack(alignment: .bottom) {
            p.background.ignoresSafeArea()
            if let src = CardImage.source(card, mode: model.pictureMode), let ui = Library.image(named: src.file) {
                Group {
                    if src.template {
                        Image(uiImage: ui).renderingMode(.template).resizable().scaledToFit().foregroundStyle(p.headline)
                    } else {
                        Image(uiImage: ui).resizable().scaledToFit()
                    }
                }
                .scaleEffect(scale).offset(offset)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .gesture(MagnificationGesture()
                    .onChanged { scale = max(1, min(6, lastScale * $0)) }
                    .onEnded { _ in lastScale = scale; if scale == 1 { offset = .zero; lastOffset = .zero } })
                .simultaneousGesture(DragGesture()
                    .onChanged { v in
                        if scale > 1 { offset = CGSize(width: lastOffset.width + v.translation.width,
                                                       height: lastOffset.height + v.translation.height) }
                    }
                    .onEnded { v in
                        if scale > 1 { lastOffset = offset } else if v.translation.height > 120 { model.enlargedImageCardID = nil }
                    })
                .onTapGesture(count: 2) {
                    withAnimation(.easeOut(duration: 0.25)) {
                        if scale > 1 { scale = 1; offset = .zero } else { scale = 2 }
                        lastScale = scale; lastOffset = offset
                    }
                }
                .accessibilityLabel(card.image.description ?? card.subject.title)
            }
            if model.pictureMode == .drawings, let d = card.drawing {
                Text([d.description, "Drawing for Micro Doc"].compactMap { $0 }.joined(separator: " · "))
                    .font(Typeface.label).foregroundStyle(p.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24).padding(.bottom, 12)
            } else {
            VStack(alignment: .leading, spacing: 4) {
                if let d = card.image.description, !(card.image.credit ?? "").contains(d) {
                    Text(d).foregroundStyle(p.body)
                }
                Text([card.image.credit, card.image.license].compactMap { $0 }.joined(separator: " · "))
                    .foregroundStyle(p.secondary)
            }
            .font(Typeface.label)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24).padding(.bottom, 12)
            }
        }
        .overlay(alignment: .topTrailing) {
            Button("Done") { model.enlargedImageCardID = nil }
                .font(Typeface.label).tracking(1).textCase(.uppercase)
                .foregroundStyle(p.secondary).buttonStyle(.plain)
                .padding(.horizontal, 24).padding(.top, 12).frame(minHeight: 44)
        }
    }
}

// ==== LEGO END: 8 Card Image (Original, Template Diagram, Missing Slot, Full Screen) ====
