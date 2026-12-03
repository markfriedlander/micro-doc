//  CardView.swift — one subject: a cover, then (for deep cards) story pages to the
//  right and an ending page. Swipe sideways through the pages; swipe up for the next
//  subject (ReaderView). Pages come from the Paginator, which reflows the text for
//  the current text size, so a page never scrolls. Structure per DESIGN_SYSTEM.md:
//  category/year → picture → headline → text → italic thought → rule → footer.

import SwiftUI

// ==== LEGO START: 7 Subject View (Cover, Story Pages, Ending, Header, Footer) ====

struct CardView: View {
    let card: Card
    /// The window's safe area (the vertical pager ignores it; pages pad themselves).
    let safeArea: EdgeInsets
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.legibilityWeight) private var legibility
    /// The sideways pager's own position, handed to the model once a swipe settles
    /// (same reason as the vertical pager in ReaderView).
    @State private var position: Int?
    @State private var scrollIdle = true

    var body: some View {
        let p = Palette.of(scheme)
        GeometryReader { geo in
            let inner = CGSize(width: geo.size.width, height: geo.size.height - safeArea.top - safeArea.bottom)
            let m = PageMetrics(size: inner, typeSize: typeSize, bold: legibility == .bold)
            let pages = Paginator.pages(for: card, metrics: m)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(pages) { page in
                        PageView(card: card, page: page, count: pages.count, metrics: m, safeArea: safeArea)
                            .frame(width: geo.size.width, height: geo.size.height)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollIndicators(.hidden)
            .scrollPosition(id: $position)
            .onScrollPhaseChange { _, phase in
                scrollIdle = phase == .idle
                if scrollIdle, let n = position { model.setSubPage(card.id, n) }
            }
            .onChange(of: position) { _, n in
                if scrollIdle, let n { model.setSubPage(card.id, n) }
            }
            .onChange(of: model.subPages[card.id] ?? 0, initial: true) { _, n in
                if (position ?? 0) != n { position = n }      // antenna / reset to cover
            }
            .onAppear { model.pageCounts[card.id] = pages.count }
            .onChange(of: pages.count) { _, n in model.pageCounts[card.id] = n }
        }
        .background(p.background)
    }
}

/// One screen of a subject.
struct PageView: View {
    let card: Card
    let page: SubjectPage
    let count: Int
    let metrics: PageMetrics
    let safeArea: EdgeInsets
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.openURL) private var openURL

    var body: some View {
        let p = Palette.of(scheme)
        VStack(alignment: .leading, spacing: 0) {
            header(p)
            if page.kind == .cover {
                // The cover reads top-down: picture, cover line, the gist.
                CardImage(card: card, palette: p)
                    .frame(maxWidth: .infinity)
                    .frame(height: metrics.pictureHeight(share: Paginator.coverShare(for: card, metrics: metrics)))
                    .contentShape(Rectangle())
                    .onTapGesture { if CardImage.source(card, mode: model.pictureMode) != nil { model.enlargedBeat = nil; model.enlargedImageCardID = card.id } }
                    .accessibilityAddTraits(card.image.file != nil ? .isButton : [])
                    .accessibilityHint(card.image.file != nil ? "Shows the image full screen" : "")
                    .padding(.top, PageMetrics.gap)
                coverLine(p).padding(.top, PageMetrics.gap)
                text(p).padding(.top, PageMetrics.gap)
                Spacer(minLength: PageMetrics.gap)
            } else {
                // Story pages: the words sit centred between header and footer, with air.
                Spacer(minLength: PageMetrics.airMin)
                VStack(alignment: .leading, spacing: PageMetrics.gap) {
                    if page.kind == .beat, let label = page.label {
                        Text(label.uppercased()).font(Typeface.label).tracking(1.5).foregroundStyle(p.secondary)
                    }
                    if let pic = page.picture, let bi = page.beatIndex {
                        BeatPicture(picture: pic, palette: p)
                            .frame(maxWidth: .infinity)
                            .frame(height: metrics.pictureHeight(share: PageMetrics.beatPictureShare))
                            .contentShape(Rectangle())
                            .onTapGesture { model.enlargedBeat = bi; model.enlargedImageCardID = card.id }
                    }
                    text(p)
                }
                Spacer(minLength: PageMetrics.airMin)
            }
            VStack(spacing: 10) {
                Rectangle().fill(p.hairline).frame(height: 1)
                footer(p)
            }
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("page")).maxY } action: { maxY in
                // Instrument: points of footer pushed past the page (should always be 0).
                let over = Int(max(0, maxY - (metrics.size.height + safeArea.top - PageMetrics.bottomPad)))
                model.pageOverflow["\(card.id)#\(page.index)"] = over > 0 ? over : nil
            }
        }
        .padding(.horizontal, PageMetrics.hPad)
        .padding(.top, safeArea.top + PageMetrics.topPad)
        .padding(.bottom, safeArea.bottom + PageMetrics.bottomPad)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .coordinateSpace(.named("page"))
        .environment(\.openURL, OpenURLAction { url in
            let s = url.absoluteString
            if s.range(of: #"^MD\d{4,6}$"#, options: .regularExpression) != nil {
                model.jump(to: s); return .handled
            }
            return .systemAction
        })
    }

    // MARK: Text

    /// Headline (bold) and turn (italic) as one line of thought. Press and hold to
    /// mark the subject read or unread.
    private func coverLine(_ p: Palette) -> some View {
        var line = AttributedString(Paginator.plain(card.headline))
        line.font = Typeface.headline
        if let t = card.turn, !t.isEmpty {
            var turn = AttributedString(" " + Paginator.plain(t))
            turn.font = Typeface.turn
            line += turn
        }
        return Text(line)
            .foregroundStyle(p.headline)
            .lineSpacing(1).fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .contextMenu {
                if model.reading.read[card.id] != nil {
                    Button("Mark as unread") { model.setRead([card.id], false) }
                } else {
                    Button("Mark as read") { model.setRead([card.id], true) }
                }
            }
    }

    private func text(_ p: Palette) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if !page.text.isEmpty {
                let f = Fonts(metrics)
                VStack(alignment: .leading, spacing: Fonts.paraGap(page.isMeaning ? f.meaning : f.body)) {
                    ForEach(Array(page.text.components(separatedBy: "\n\n").enumerated()), id: \.offset) { _, para in
                        Text(Self.markdown(para, palette: p, known: model.cardIDs))
                            .font(page.isMeaning ? Typeface.meaning : Typeface.body)
                            .foregroundStyle(p.body)
                            .lineSpacing(page.isMeaning ? 5 : PageMetrics.bodyLineSpacing)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if let closing = page.closing {
                Text(closing)
                    .font(Typeface.closing).foregroundStyle(p.body)
                    .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                    .padding(.top, page.text.isEmpty ? 0 : PageMetrics.closingGap)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Header and footer

    /// Category and year are doors: tap either to browse. BACK appears after a jump;
    /// the page count appears when a subject has more than one page.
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
            Spacer(minLength: 12)
            if !model.returnStack.isEmpty {
                Button("‹ BACK") { model.back() }.accessibilityLabel("Back to previous card")
                    .padding(.trailing, count > 1 ? 14 : 0)
            }
            if count > 1 {
                Text("\(page.index + 1) / \(count)")
                    .accessibilityLabel("Page \(page.index + 1) of \(count)")
            }
        }
        .font(Typeface.label).tracking(1).foregroundStyle(p.secondary)
        .buttonStyle(.plain)
        .lineLimit(1)
        .frame(minHeight: 28)
    }

    private func footer(_ p: Palette) -> some View {
        HStack(spacing: 20) {
            Button("MICRODOC / \(card.number)") { model.browse = .canon }
                .accessibilityLabel("My Canon")
            Spacer()
            if let x = card.primaryExperience, let url = URL(string: x.url) {
                Button(x.type == "youtube" ? "Watch" : "Listen") { openURL(url) }
                    .accessibilityLabel(x.label ?? "Open link")
            }
            if card.sourceURL != nil {
                Button("Source") { _ = model.openSource(card) }
            }
        }
        .font(Typeface.label).tracking(1).textCase(.uppercase)
        .foregroundStyle(p.secondary)
        .buttonStyle(.plain)
        .lineLimit(1)
        .frame(minHeight: 32)   // comfortable tap target without visual chrome
    }

    /// Inline markdown: *italics* for titles, and [links](MD000123) to other subjects
    /// (underlined, in the text colour; a link to a subject you don't have is dropped).
    static func markdown(_ s: String, palette p: Palette, known: Set<String>) -> AttributedString {
        guard var a = try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
        else { return AttributedString(s) }
        for run in a.runs {
            guard let url = run.link else { continue }
            if known.contains(url.absoluteString) {
                a[run.range].underlineStyle = .single
                a[run.range].foregroundColor = p.body
            } else {
                a[run.range].link = nil
            }
        }
        return a
    }
}

extension CardView {
    /// Plain inline markdown (*italics*), for the Guide and other simple text.
    static func markdown(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(s)
    }
}

/// A beat's own picture: drawings take the theme's ink; photographs keep their colour.
struct BeatPicture: View {
    let picture: Card.Picture
    let palette: Palette
    var body: some View {
        if let ui = Library.image(named: picture.file) {
            if picture.isDrawing {
                Image(uiImage: ui).renderingMode(.template).resizable().scaledToFit()
                    .foregroundStyle(palette.headline)
                    .accessibilityLabel(picture.description ?? "Drawing")
            } else {
                Image(uiImage: ui).resizable().scaledToFit()
                    .accessibilityLabel(picture.description ?? "Picture")
            }
        }
    }
}

// ==== LEGO END: 7 Subject View (Cover, Story Pages, Ending, Header, Footer) ====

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

    /// A story page's own picture, when that's what was tapped.
    private var beatPicture: Card.Picture? {
        guard let bi = model.enlargedBeat, let story = card.story, story.indices.contains(bi) else { return nil }
        return story[bi].picture
    }
    private var shown: (file: String, template: Bool, label: String?)? {
        if let pic = beatPicture { return (pic.file, pic.isDrawing, pic.description) }
        return CardImage.source(card, mode: model.pictureMode)
    }

    var body: some View {
        let p = Palette.of(scheme)
        ZStack(alignment: .bottom) {
            p.background.ignoresSafeArea()
            if let src = shown, let ui = Library.image(named: src.file) {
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
                        if scale > 1 { lastOffset = offset } else if v.translation.height > 120 { model.closeImage() }
                    })
                .onTapGesture(count: 2) {
                    withAnimation(.easeOut(duration: 0.25)) {
                        if scale > 1 { scale = 1; offset = .zero } else { scale = 2 }
                        lastScale = scale; lastOffset = offset
                    }
                }
                .accessibilityLabel(card.image.description ?? card.subject.title)
            }
            if let pic = beatPicture {
                VStack(alignment: .leading, spacing: 4) {
                    if let d = pic.description { Text(pic.isDrawing ? d + " · Drawing for MicroDoc" : d).foregroundStyle(p.body) }
                    let credit = [pic.credit, pic.license].compactMap { $0 }.joined(separator: " · ")
                    if !credit.isEmpty { Text(credit).foregroundStyle(p.secondary) }
                }
                .font(Typeface.label)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24).padding(.bottom, 12)
            } else if model.pictureMode == .drawings, let d = card.drawing {
                Text([d.description, "Drawing for MicroDoc"].compactMap { $0 }.joined(separator: " · "))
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
            Button("Done") { model.closeImage() }
                .font(Typeface.label).tracking(1).textCase(.uppercase)
                .foregroundStyle(p.secondary).buttonStyle(.plain)
                .padding(.horizontal, 24).padding(.top, 12).frame(minHeight: 44)
        }
    }
}

// ==== LEGO END: 8 Card Image (Original, Template Diagram, Missing Slot, Full Screen) ====
