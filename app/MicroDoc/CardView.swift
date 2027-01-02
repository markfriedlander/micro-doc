//  CardView.swift — one subject: a cover, then (for deep cards) story pages to the
//  right and an ending page. Swipe sideways through the pages; swipe up for the next
//  subject (ReaderView). Pages come from the Paginator, which reflows the text for
//  the current text size by measuring these same views. Structure per DESIGN_SYSTEM.md:
//  category/year → picture → headline → text → italic thought → rule → footer.

import SwiftUI

// ==== LEGO START: 7 Subject View (Cover, Story Pages, Ending, Header, Footer) ====

struct CardView: View {
    let card: Card
    /// The window's safe area (the vertical pager ignores it; pages pad themselves).
    let safeArea: EdgeInsets
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var p
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.legibilityWeight) private var legibility
    @Environment(\.fold) private var fold
    /// The sideways pager's own position, handed to the model once a swipe settles
    /// (same reason as the vertical pager in ReaderView).
    @State private var position: Int?
    @State private var scrollIdle = true

    var body: some View {
        GeometryReader { geo in
            let m = PageMetrics.of(geo.size, safeArea, typeSize, legibility, fold: fold)
            let pages = Paginator.pages(for: card, metrics: m, model: model)
            let bars = Paginator.bars(for: card, m, model: model)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(pages) { page in
                        PageView(card: card, page: page, count: pages.count, metrics: m, bars: bars, safeArea: safeArea)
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
                if (position ?? 0) != n { position = n }      // a jump / reset to cover
            }
            .onAppear { model.pageCounts[card.id] = pages.count }
            .onChange(of: m, initial: true) { old, new in
                model.pageMetrics = new
                guard old != new, let n = model.subPages[card.id], n > 0 else { return }
                let place = Paginator.samePlace(n, from: Paginator.pages(for: card, metrics: old, model: model), to: pages)
                if place != n { model.setSubPage(card.id, place); position = place }
            }
            .onChange(of: pages.count) { _, n in model.pageCounts[card.id] = n }
        }
        .background(p.background)
        // VoiceOver (rotor → Actions) and Voice Control ("Next page") can move without
        // swiping. The swipe gestures stay the main way for everyone else.
        // Only the subject on screen is read; neighbours the pager keeps loaded stay silent.
        .accessibilityHidden(model.currentCard?.id != card.id || Listener.shared.isResting)
    }
}

/// VoiceOver (rotor → Actions, swipe up or down) and Voice Control ("Next page"):
/// moving through the reader without the swipe gestures. Attached to each piece of
/// text, because VoiceOver offers the actions of the element it is on.
struct ReaderActions: ViewModifier {
    let model: AppModel
    func body(content: Content) -> some View {
        content
            // VoiceOver offers the LAST one added first (heard in the simulator, 2026-12-31): Next page, Next subject…
            .accessibilityAction(named: "Previous subject") { model.previous() }
            .accessibilityAction(named: "Previous page") { model.left() }
            .accessibilityAction(named: "Next subject") { model.next() }
            .accessibilityAction(named: "Next page") { model.right() }
    }
}

/// One screen of a subject. With `measuring`, the same page as the Paginator measures
/// it: pictures are blank boxes of the same size, the bars hold BACK and a page count,
/// and nothing scrolls or reports to the model.
struct PageView: View {
    let card: Card
    let page: SubjectPage
    let count: Int
    let metrics: PageMetrics
    let bars: Paginator.Bars
    let safeArea: EdgeInsets
    var measuring = false
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var p

    var body: some View {
        PageFrame(safeArea: safeArea) {
            PageHeader(card: card, pageIndex: page.index, count: count, wraps: bars.headerWraps, worstCase: measuring)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { note("header", $0) }
        } middle: {
            if measuring {
                middle
            } else {
                // The words between header and footer are laid out to fit (Paginator);
                // if a page still doesn't fit, that page scrolls, so nothing is ever cut
                // off (owner, 2026-12-17: never depend on it fitting).
                ViewThatFits(in: .vertical) {
                    middle
                    ScrollView { middle.padding(.bottom, metrics.gap) }
                        .scrollBounceBehavior(.basedOnSize)
                        .onAppear { model.pageScrolls.insert("\(card.id)#\(page.index)") }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { note("middle", $0) }
            }
        } footer: {
            PageFooter(card: card, wraps: bars.footerWraps, worstCase: measuring)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { note("footer", $0) }
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("page")).maxY } action: { maxY in
                    // Instrument: points of footer pushed past the page (should always be 0).
                    guard !measuring else { return }
                    let over = Int(max(0, maxY - (metrics.size.height + safeArea.top - PageMetrics.bottomPad)))
                    model.pageOverflow["\(card.id)#\(page.index)"] = over > 0 ? over : nil
                }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // VoiceOver reads the page on screen, top to bottom; the pages beside it stay
        // silent (the audit found it reading every page's header in a row, 2026-12-17).
        .accessibilityElement(children: .contain)
        .accessibilityHidden(page.index != (model.subPages[card.id] ?? 0) || Listener.shared.isResting)
        .coordinateSpace(.named("page"))
        .environment(\.openURL, OpenURLAction { url in
            let s = url.absoluteString
            if s.range(of: #"^MD\d{4,6}$"#, options: .regularExpression) != nil {
                model.jump(to: s); return .handled
            }
            return .systemAction
        })
    }

    /// Instrument (for testing): how tall each part of this page was drawn.
    private func note(_ part: String, _ h: CGFloat) {
        guard !measuring else { return }
        model.drawnParts["\(card.id)#\(page.index)", default: [:]][part] = Double(h)
    }

    /// Picture, headline and gist (cover), or label, picture and words (story pages).
    @ViewBuilder private var middle: some View {
        if metrics.isWide, page.kind == .cover || page.picture != nil {
            wide
        } else {
            tall.frame(maxWidth: metrics.columnWidth, alignment: .leading).frame(maxWidth: .infinity, alignment: metrics.isSplit ? .trailing : .center)
        }
    }

    /// A wide page: the picture on the left, the words on the right.
    private var wide: some View {
        SeeAndRead(metrics: metrics) {
            if !measuring {
                Group {
                    if page.kind == .cover { CardImage(card: card) } else if let pic = page.picture { PictureView(source: PictureSource(pic)) }
                }
                .contentShape(Rectangle())
                .onTapGesture(perform: enlarge)
                .accessibilityAddTraits(page.kind == .cover && card.image.file != nil ? .isButton : [])
                .accessibilityHint(page.kind == .cover && card.image.file != nil ? "Shows the image full screen" : "")
            }
        } read: {
            if page.kind == .cover { coverLine; if !page.text.isEmpty { text } } else { label; text }
        }
    }

    private func enlarge() {
        if page.kind == .cover {
            if CardImage.source(card, mode: model.pictureMode) != nil { model.enlargedBeat = nil; model.enlargedImageCardID = card.id }
        } else if let bi = page.beatIndex { model.enlargedBeat = bi; model.enlargedImageCardID = card.id }
    }

    @ViewBuilder private var label: some View {
        if page.kind == .beat, let label = page.label {
            Text(label.uppercased()).smallCaps(p, tracking: 1.5)
                .accessibilityLabel(label).accessibilityAddTraits(.isHeader)
                .modifier(ReaderActions(model: model))
        }
    }

    private var tall: some View {
        VStack(alignment: .leading, spacing: 0) {
            if page.kind == .cover {
                // With room to spare (an iPad held upright) the cover stands in the middle of it.
                if metrics.room > .phone { Spacer(minLength: 0) }
                // The cover reads top-down: picture, cover line, the gist.
                picture(height: metrics.pictureHeight(share: page.pictureShare)) {
                    CardImage(card: card)
                } tap: { enlarge() }
                .accessibilityAddTraits(card.image.file != nil ? .isButton : [])
                .accessibilityHint(card.image.file != nil ? "Shows the image full screen" : "")
                .padding(.top, metrics.gap)
                coverLine.padding(.top, metrics.gap)
                text.padding(.top, metrics.gap)
                Spacer(minLength: metrics.gap)
            } else {
                // Story pages: the words sit centred between header and footer, with air.
                Spacer(minLength: metrics.air)
                VStack(alignment: .leading, spacing: metrics.gap) {
                    label
                    if let pic = page.picture {
                        picture(height: metrics.pictureHeight(share: PageMetrics.beatPictureShare)) {
                            PictureView(source: PictureSource(pic))
                        } tap: { enlarge() }
                    }
                    text
                }
                Spacer(minLength: metrics.air)
            }
        }
    }

    /// A picture box of a fixed height; when measuring, the same box left blank.
    @ViewBuilder private func picture(height: CGFloat, @ViewBuilder _ content: () -> some View,
                                      tap: @escaping () -> Void) -> some View {
        if measuring {
            Color.clear.frame(maxWidth: .infinity).frame(height: height)
        } else {
            content()
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .contentShape(Rectangle())
                .onTapGesture(perform: tap)
        }
    }

    // MARK: Text

    /// The headline. Press and hold to mark the subject read or unread.
    private var coverLine: some View {
        Text(InlineMarkdown.plain(card.headline))
            .font(metrics.headlineFont)
            .foregroundStyle(p.headline)
            .lineSpacing(1).fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .modifier(ReadMark(model: model, id: card.id))
            .modifier(ReaderActions(model: model))      // after ReadMark: VoiceOver offers "Next page" first
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 0) {
            if page.kind == .turn {
                // The turn, alone: the question the story is about to answer.
                Text(InlineMarkdown.plain(page.text))
                    .font(metrics.turnFont).foregroundStyle(p.headline)
                    .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    .modifier(ReaderActions(model: model))
            } else if !page.text.isEmpty {
                PageParagraphs(text: page.text, isMeaning: page.isMeaning)
            }
            if let closing = page.closing {
                // The closing thought, alone on the last page: a beat to turn it over.
                Text(closing)
                    .font(metrics.closingFont).foregroundStyle(p.body)
                    .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                    .modifier(ReaderActions(model: model))
                if !measuring { MoreLikeThis(card: card) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The two halves of a wide page: what you look at, and beside it what you read, both in the
/// middle of the height. The picture takes the room there is and never asks for any, so only
/// the words decide whether a page fits.
struct SeeAndRead<See: View, Read: View>: View {
    let metrics: PageMetrics
    @ViewBuilder let see: See
    @ViewBuilder let read: Read
    var body: some View {
        HStack(spacing: metrics.halvesGap) {
            Color.clear.frame(minHeight: 80, idealHeight: 80, maxHeight: .infinity)
                .overlay { see }
                .frame(width: metrics.seeWidth)
            VStack(alignment: .leading, spacing: metrics.gap) { read }
                .frame(width: metrics.readWidth, alignment: .leading)
        }
        .padding(.vertical, metrics.gap)
        .frame(maxHeight: .infinity)
    }
}

/// The body or meaning text of a page, paragraph by paragraph. Drawn on the page and
/// measured by the Paginator, so both always agree.
struct PageParagraphs: View {
    let text: String
    let isMeaning: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var p
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.legibilityWeight) private var legibility

    var body: some View {
        let m = PageMetrics(size: .zero, typeSize: typeSize, bold: legibility == .bold)
        VStack(alignment: .leading, spacing: m.paragraphGap(meaning: isMeaning)) {
            ForEach(Array(text.components(separatedBy: "\n\n").enumerated()), id: \.offset) { _, para in
                Text(InlineMarkdown.attributed(para, palette: p, known: model.cardIDs))
                    .font(isMeaning ? Typeface.meaning : Typeface.body)
                    .foregroundStyle(p.body)
                    .lineSpacing(isMeaning ? PageMetrics.meaningLineSpacing : PageMetrics.bodyLineSpacing)
                    .fixedSize(horizontal: false, vertical: true)
                    .modifier(ReaderActions(model: model))
            }
        }
    }
}

/// "More like this": only when there are unread relatives. Tap it and they
/// come next; ignore it and swipe on as usual. Nothing is reordered unless asked.
struct MoreLikeThis: View {
    let card: Card
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var p

    var body: some View {
        let waiting = model.unreadRelativesAhead(of: card)
        if model.pulledFor.contains(card.id) {
            Text("COMING UP NEXT. SWIPE UP.").smallCaps(p)
                .accessibilityLabel("Coming up next. Swipe up.")
                .padding(.top, 36)
        } else if !waiting.isEmpty {
            Button {
                Motion.animate(.easeInOut(duration: 0.25)) { _ = model.moreLikeThis(card) }
                Announce.say("Coming up next. Swipe up.")
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text.onward("More like this").font(Typeface.body).foregroundStyle(p.headline)
                    if let name = model.constellationName(for: card) {
                        Text(name.uppercased()).smallCaps(p).accessibilityLabel(name)
                    }
                }
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 28)
            .accessibilityHint("Brings related subjects up next in your reading")
        }
    }
}

// MARK: Header and footer

/// Category and year are doors: tap either to browse. BACK appears after a jump; the
/// page count when a subject has more than one page. One rule at every size: one line
/// if it fits, otherwise the items stack and wrap (Paginator.bars decides). `worstCase`
/// shows BACK and a wide page count, for measuring.
struct PageHeader: View {
    let card: Card
    let pageIndex: Int
    let count: Int
    let wraps: Bool
    var worstCase = false
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if wraps {
                VStack(alignment: .leading, spacing: 4) {
                    categoryButton
                    yearItem
                    HStack(spacing: 0) { backAndCount }       // flush left, like SOURCES below (owner, 2027-01-01)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: 0) {
                    categoryButton
                    if card.date?.display.map({ !$0.isEmpty }) == true { Text(" / ").accessibilityHidden(true) }
                    yearItem
                    Spacer(minLength: 12)
                    backAndCount
                }
                .lineLimit(1)
                .frame(minHeight: PageMetrics.headerMin)
            }
        }
        .buttonStyle(.plain)
    }

    private var categoryButton: some View {
        Button(card.category.uppercased()) { model.browse = .category(card.category) }
            .hitTarget()
            .accessibilityLabel(card.category)
            .accessibilityShowsLargeContentViewer()
            .accessibilityHint("Browse \(card.category)")
    }

    @ViewBuilder private var yearItem: some View {
        if let d = card.date?.display, !d.isEmpty {
            if let era = card.centuryStart {
                Button(d.uppercased()) { model.browse = .era(era) }
                    .hitTarget()
                    .accessibilityLabel(d)
                    .accessibilityShowsLargeContentViewer()
                    .accessibilityHint("Browse the \(BrowseTarget.eraLabel(era))")
            } else {
                Text(d.uppercased())
            }
        }
    }

    @ViewBuilder private var backAndCount: some View {
        let shownCount = count > 1 || worstCase
        if worstCase || !model.returnStack.isEmpty {
            Button("‹ BACK") { model.back() }.hitTarget()
                .accessibilityLabel("Back to previous card")
                .accessibilityInputLabels(["Back"])
                .padding(.trailing, shownCount ? 14 : 0)
        }
        // A corrected card you had read says so once, on its cover, where the count goes.
        let updated = pageIndex == 0 && model.reading.updated?.contains(card.id) == true
        if shownCount || updated {
            ZStack {
                if worstCase { Text("888 / 888"); Text("UPDATED") }
                else { Text(updated ? "UPDATED" : "\(pageIndex + 1) / \(count)") }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel((updated ? "Updated. " : "") + "Page \(pageIndex + 1) of \(count)")
            .accessibilityShowsLargeContentViewer()
        }
    }
}

/// MICRODOC / number (to My Canon), Listen and Sources. `worstCase` always shows SOURCES.
struct PageFooter: View {
    let card: Card
    let wraps: Bool
    var worstCase = false
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if wraps {
                VStack(alignment: .leading, spacing: 4) { canonButton; ListenButton(alignment: .leading); sourcesButton }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: 12) { canonButton; Spacer(minLength: 0); ListenButton(); Spacer(minLength: 0); sourcesButton }
                    .lineLimit(1)
                    .frame(minHeight: PageMetrics.footerMin)   // comfortable tap target without visual chrome
            }
        }
        .buttonStyle(.plain)
    }

    private var canonButton: some View {
        Button("MICRODOC / \(card.number)") { model.browse = .canon }
            .hitTarget()
            .accessibilityLabel("MicroDoc \(card.number), My Canon")
            .accessibilityInputLabels(["MicroDoc", "My Canon"])
            .accessibilityShowsLargeContentViewer()
    }

    @ViewBuilder private var sourcesButton: some View {
        if worstCase || !card.readerLinks.isEmpty {
            Button("SOURCES") { model.openSource(card) }.hitTarget()
                .accessibilityLabel("Sources")
                .accessibilityShowsLargeContentViewer()
        }
    }
}

// ==== LEGO END: 7 Subject View (Cover, Story Pages, Ending, Header, Footer) ====

// ==== LEGO START: 8 Card Image (Original, Template Diagram, Missing Slot, Full Screen) ====

/// What a picture is: its file, whether it is a drawing, and what it shows.
struct PictureSource {
    let file: String
    let isDrawing: Bool
    let label: String?
    init(file: String, isDrawing: Bool, label: String?) { self.file = file; self.isDrawing = isDrawing; self.label = label }
    init(_ pic: Card.Picture) { self.init(file: pic.file, isDrawing: pic.isDrawing, label: pic.description) }
}

/// A picture as MicroDoc shows it, everywhere: drawings and diagrams take the theme's
/// ink; photographs and works keep their own colours, inside a thin frame the colour of
/// the page's rules (owner, 2026-12-21, after the Faraday ring's scanned edge). Contain,
/// never crop. No frame on drawings, on a picture with a see-through background (it would
/// box a cut-out shape), or where `framed` is false (the zoomable full-screen view).
struct PictureView: View {
    let source: PictureSource
    var fallbackLabel: String? = nil
    var framed = true
    @Environment(\.palette) private var p

    var body: some View {
        if let d = Library.drawing(named: source.file) {
            DrawingView(drawing: d, ink: p.headline)
                .accessibilityLabel(source.label ?? fallbackLabel ?? "Drawing")
        } else if let ui = Library.image(named: source.file) {
            Group {
                if source.isDrawing {
                    Image(uiImage: ui).renderingMode(.template).resizable().scaledToFit().foregroundStyle(p.headline)
                } else {
                    Image(uiImage: ui).resizable().scaledToFit().accessibilityIgnoresInvertColors()
                        .overlay {
                            if framed && !Self.seeThrough(ui, file: source.file) {
                                Rectangle().strokeBorder(p.hairline, lineWidth: 1).accessibilityHidden(true)
                            }
                        }
                }
            }
            .accessibilityLabel(source.label ?? fallbackLabel ?? (source.isDrawing ? "Drawing" : "Picture"))
        }
    }

    private static var seeThroughCache: [String: Bool] = [:]
    /// Whether any corner of the picture is see-through (checked once per file).
    private static func seeThrough(_ ui: UIImage, file: String) -> Bool {
        if let hit = seeThroughCache[file] { return hit }
        var result = false
        if let cg = ui.cgImage, ![.none, .noneSkipFirst, .noneSkipLast].contains(cg.alphaInfo) {
            let w = cg.width, h = cg.height
            var px = [UInt8](repeating: 0, count: 4)
            for (x, y) in [(0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)] {
                guard let corner = cg.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)),
                      let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
                ctx.clear(CGRect(x: 0, y: 0, width: 1, height: 1))
                ctx.draw(corner, in: CGRect(x: 0, y: 0, width: 1, height: 1))
                if px[3] < 250 { result = true; break }
            }
        }
        seeThroughCache[file] = result
        return result
    }
}

/// A subject's own picture: the photograph or the house drawing (by the Pictures
/// setting, or the drawing first when `preferDrawing`), or a quiet ruled space.
struct CardImage: View {
    let card: Card
    var preferDrawing = false
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var p

    /// What to show for this card in the given Pictures mode.
    static func source(_ card: Card, mode: PictureMode) -> PictureSource? {
        if mode == .drawings, let d = card.drawing { return PictureSource(file: d.file, isDrawing: true, label: d.description) }
        if let f = card.image.file {
            return PictureSource(file: f, isDrawing: card.image.render == "template", label: card.image.description)
        }
        if let d = card.drawing { return PictureSource(file: d.file, isDrawing: true, label: d.description) }
        return nil
    }

    var body: some View {
        if let src = Self.source(card, mode: preferDrawing ? .drawings : model.pictureMode), Library.hasImage(named: src.file) {
            PictureView(source: src, fallbackLabel: card.subject.title)
        } else {
            // Text-only card: a quiet ruled space, never a substitute picture.
            Rectangle().fill(.clear)
                .overlay(Rectangle().stroke(p.hairline, style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
                .overlay(
                    Text(card.subject.title.uppercased()).smallCaps(p, tracking: 1.5)
                        .multilineTextAlignment(.center).padding()
                )
                .accessibilityHidden(true)
        }
    }
}

/// Tap an image to see it full screen (a drawing is drawn again at every size); pinch to zoom,
/// double-tap to toggle 2×, tap Done (or swipe down) to return. Credit underneath.
struct ImageViewer: View {
    let card: Card
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var p
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    @State private var tall: CGFloat = 0          // the picture's height for each point of width
    @State private var wordsHeight: CGFloat = 0

    /// A story page's own picture, when that's what was tapped.
    private var beatPicture: Card.Picture? {
        guard let bi = model.enlargedBeat, let story = card.story, story.indices.contains(bi) else { return nil }
        return story[bi].picture
    }
    private var shown: PictureSource? {
        if let pic = beatPicture { return PictureSource(pic) }
        return CardImage.source(card, mode: model.pictureMode)
    }

    /// A tall picture, or large text: in the middle of the screen the picture would reach under its own words.
    private func collide(_ s: CGSize) -> Bool {
        let drawn = min(s.height, s.width * tall)
        return wordsHeight > 0 && (s.height + drawn) / 2 > s.height - wordsHeight
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                if collide(geo.size) {
                    // The words get their own part of the screen, which scrolls if it must, below the picture.
                    VStack(spacing: 12) {
                        picture.padding(.top, 60)
                        ScrollView { words }.scrollBounceBehavior(.basedOnSize)
                            .frame(height: min(wordsHeight, geo.size.height * 0.38))
                            .background(p.background)
                    }
                } else {
                    picture
                    words
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
        }
        .background(p.background.ignoresSafeArea())
        .overlay(alignment: .topTrailing) {
            Button("Done") { model.closeImage() }
                .smallCaps(p).textCase(.uppercase).buttonStyle(RoomyButton())
                .padding(.horizontal, 24).padding(.top, 6)
        }
    }

    private var words: some View {
        caption
            .font(Typeface.label)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24).padding(.bottom, 12)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { wordsHeight = $0 }
    }

    @ViewBuilder private var picture: some View {
            if let src = shown {
                Group {
                    if let d = Library.drawing(named: src.file) {
                        ZoomedDrawing(drawing: d, ink: p.headline, label: src.label ?? card.subject.title, zoom: scale, shift: offset)
                            .onAppear { tall = 1 / d.aspect }
                    } else {
                        PictureView(source: src, fallbackLabel: card.subject.title, framed: false)
                            .onGeometryChange(for: CGFloat.self) { $0.size.width > 0 ? $0.size.height / $0.size.width : 0 } action: { tall = $0 }
                            .scaleEffect(scale).offset(offset)
                    }
                }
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
                        Motion.animate(.easeOut(duration: 0.25)) {
                            if scale > 1 { scale = 1; offset = .zero } else { scale = 2 }
                            lastScale = scale; lastOffset = offset
                        }
                    }
            }
    }

    /// What the picture shows, and whose it is.
    @ViewBuilder private var caption: some View {
        if let pic = beatPicture {
            VStack(alignment: .leading, spacing: 4) {
                if let d = pic.description { Text(pic.isDrawing ? d + " · Drawing for MicroDoc" : d).foregroundStyle(p.body)
                    .accessibilityLabel(pic.isDrawing ? "Drawing for MicroDoc" : d).accessibilityHidden(!pic.isDrawing) }
                let credit = [pic.credit, pic.license].compactMap { $0 }.joined(separator: " · ")
                if !credit.isEmpty { Text(credit).foregroundStyle(p.secondary) }
            }
        } else if let d = card.drawing, shown?.file == d.file {       // what is showing, in either mode: never words about a picture we don't keep
            Text([d.description, "Drawing for MicroDoc"].compactMap { $0 }.joined(separator: " · "))
                .foregroundStyle(p.secondary).accessibilityLabel("Drawing for MicroDoc")
        } else {
            VStack(alignment: .leading, spacing: 4) {
                if let d = card.image.description, !(card.image.credit ?? "").contains(d) {
                    Text(d).foregroundStyle(p.body).accessibilityHidden(d == shown?.label)   // the picture itself says it
                }
                Text([card.image.credit, card.image.license].compactMap { $0 }.joined(separator: " · "))
                    .foregroundStyle(p.secondary)
            }
        }
    }
}

// ==== LEGO END: 8 Card Image (Original, Template Diagram, Missing Slot, Full Screen) ====
