//  Pages.swift — turns one subject into screen-sized pages, like an e-book.
//  Writers think in beats (docs/FORMAT_V2.md): one idea per page at the default
//  text size. At larger sizes a beat that no longer fits continues on the next
//  page, breaking between sentences, so the vertical swipe stays free for "next
//  subject".
//
//  One source of truth for measuring (2026-12-21): a candidate page is measured by
//  laying out the very PageView the reader will draw (in its measuring form: the same
//  text, fonts, spacing, bars and picture boxes, with the pictures left blank). There
//  is no second description of the page to drift out of step, and no fudge margins.

import SwiftUI
import UIKit
import NaturalLanguage

// ==== LEGO START: 20 Paginator (Reflowing Pages) ====

/// One screen of a subject.
struct SubjectPage: Hashable, Identifiable {
    /// cover → (turn) → story beats → (meaning) → closing. The turn and the closing
    /// each get a page to themselves: a beat to turn the thought over (owner, 2026-12-07).
    enum Kind: Hashable { case cover, body, turn, beat, ending, closing }
    let index: Int
    let kind: Kind
    /// Small uppercase kicker for story pages ("THE PIGMENT").
    var label: String? = nil
    /// Beat picture (story pages), shown above the text on the beat's first page.
    var picture: Card.Picture? = nil
    var beatIndex: Int? = nil
    /// Markdown text for this page (inline only: *italics* and [links](MD000123)).
    var text: String = ""
    /// True when the text is the subject's meaning (set in italic serif).
    var isMeaning = false
    /// The closing line, on the last page only (alone on that page).
    var closing: String? = nil
    /// The cover's picture height, as a share of the page (chosen by the Paginator).
    var pictureShare: CGFloat = PageMetrics.coverShares[0]
    var id: Int { index }
}

/// Everything that changes how much fits on a page, and the page's fixed spacing.
struct PageMetrics: Hashable {
    let size: CGSize               // the page, inside the safe area
    let typeSize: DynamicTypeSize
    let bold: Bool
    /// Where the words must not go: the fold of a half-open iPhone Duo, across the text's width.
    var fold: ClosedRange<CGFloat>? = nil

    static let hPad: CGFloat = 24, topPad: CGFloat = 12, bottomPad: CGFloat = 8, gap: CGFloat = 14
    /// The bars: their least height, and the gap between the bottom hairline and the footer.
    static let headerMin: CGFloat = 28, footerMin: CGFloat = 32, footerGap: CGFloat = 10
    static let bodyLineSpacing: CGFloat = 7, meaningLineSpacing: CGFloat = 5
    /// Story pages: at least this much air above and below the text, which sits
    /// centred between header and footer (owner, 2026-12-03: "more air").
    static let airMin: CGFloat = 36
    /// Cover picture shares to try, largest first (the same steps the v1 card used).
    static let coverShares: [CGFloat] = [0.36, 0.29, 0.25]
    static let beatPictureShare: CGFloat = 0.30

    /// No iPhone page is this small. Once, for a reason not yet known, the reader was told
    /// so, and a card of 167 words became 170 pages (owner, 2026-12-27). Such a size is
    /// noted, for testing, and the last real one kept.
    private static var lastGood: CGSize?
    static func sane(_ size: CGSize, safeArea: EdgeInsets) -> CGSize {
        if size.width >= 200, size.height >= 300 { lastGood = size; return size }
        var odd = UserDefaults.standard.stringArray(forKey: "oddSizes") ?? []
        let what = "page \(Int(size.width))x\(Int(size.height)), safe area \(Int(safeArea.top))/\(Int(safeArea.bottom)), app \(UIApplication.shared.applicationState.rawValue)"
        if odd.last?.hasSuffix(what) != true {
            odd.append("\(Date().formatted(.iso8601)) \(what)")
            UserDefaults.standard.set(Array(odd.suffix(20)), forKey: "oddSizes")
        }
        return lastGood ?? size
    }

    /// The one way from a window to a page: the whole window, less its safe area.
    static func of(_ window: CGSize, _ safe: EdgeInsets, _ type: DynamicTypeSize, _ legibility: LegibilityWeight?, fold: ClosedRange<CGFloat>? = nil) -> PageMetrics {
        let inner = CGSize(width: window.width - safe.leading - safe.trailing, height: window.height - safe.top - safe.bottom)
        return PageMetrics(size: sane(inner, safeArea: safe), typeSize: type, bold: legibility == .bold, fold: fold)
    }

    // MARK: The shape of the window (owner, 2027-01-01: one app for every screen, "less words per
    // page and more open space"). Never the device, only the room there is, so a folded phone, an
    // iPad beside another app and a Mac window being dragged all follow the same rules.

    /// Wider than tall, with room for two halves: what you look at on the left, what you read on the right.
    var isWide: Bool { size.width >= 600 && size.width > size.height }
    /// How much room: 0 a phone, 1 an open iPhone Duo, 2 an iPad or a large window.
    enum Room: Int, Comparable { case phone, open, large; static func < (a: Room, b: Room) -> Bool { a.rawValue < b.rawValue } }
    static func room(_ s: CGSize) -> Room { let least = min(s.width, s.height); return least >= 680 ? .large : least >= 560 ? .open : .phone }
    var room: Room { Self.room(size) }
    /// An iPad is read from further away: words a step larger, unless you chose one of the
    /// accessibility sizes yourself. Those are taken as they are.
    static func readingSize(_ t: DynamicTypeSize, _ room: Room) -> DynamicTypeSize {
        guard room == .large else { return t }
        switch t {
        case .xSmall: return .large
        case .small, .medium: return .xLarge
        case .large: return .xxLarge
        case .xLarge, .xxLarge: return .xxxLarge
        case .xxxLarge: return .accessibility1
        default: return t
        }
    }
    /// The large lines grow with the room.
    private func larger(_ phone: CGFloat, _ open: CGFloat, _ large: CGFloat) -> CGFloat { room == .large ? large : room == .open ? open : phone }
    var headlineFont: Font { .custom(Typeface.headlineName, size: larger(Typeface.headlineSize, typeSize.isAccessibilitySize ? 30 : 34, 38), relativeTo: .largeTitle) }
    var turnFont: Font { .custom(Typeface.turnName, size: larger(Typeface.headlineSize, 30, 33), relativeTo: .largeTitle) }
    var closingFont: Font { .custom(Typeface.turnName, size: larger(23, 27, 30), relativeTo: .title2) }

    var textWidth: CGFloat { max(100, size.width - 2 * Self.hPad) }
    /// Words alone on a page: a line no longer than is comfortable to read, about 34 times the letter size.
    var columnWidth: CGFloat { split.map { min($0.read, 34 * bodyPoints) } ?? min(textWidth, 34 * bodyPoints) }
    /// Half open, the fold parts the page: the picture on its left, all words on its right.
    /// Not at the accessibility sizes: half a page is too narrow for them, they keep the whole width.
    private var split: (see: CGFloat, gap: CGFloat, read: CGFloat)? {
        guard isWide, !typeSize.isAccessibilitySize, let fold else { return nil }
        let see = fold.lowerBound - Self.foldAir, read = textWidth - fold.upperBound - Self.foldAir
        return see >= 200 && read >= 200 ? (see, textWidth - see - read, read) : nil
    }
    var isSplit: Bool { split != nil }
    private static let foldAir: CGFloat = 20
    private var bodyPoints: CGFloat {
        UIFont.preferredFont(forTextStyle: .body, compatibleWith: UITraitCollection(preferredContentSizeCategory: typeSize.uiCategory)).pointSize
    }
    /// The two halves of a wide page. Very large words get more than half.
    private static let gapBetween: CGFloat = 44
    var halvesGap: CGFloat { split?.gap ?? Self.gapBetween }
    var readWidth: CGFloat { split?.read ?? min(columnWidth, (textWidth - Self.gapBetween) * (typeSize.isAccessibilitySize ? 0.58 : 0.5)) }
    var seeWidth: CGFloat { split?.see ?? textWidth - Self.gapBetween - readWidth }

    func pictureHeight(share: CGFloat) -> CGFloat { min((isWide ? seeWidth : min(size.width, columnWidth + 2 * Self.hPad)) * 0.75, size.height * share) }
    /// Between a picture, a headline and the words.
    var gap: CGFloat { room == .large ? 26 : room == .open ? 18 : Self.gap }
    /// Air above and below the words; less where there is little height to give: a phone
    /// on its side, or the largest words on a small screen.
    var air: CGFloat { size.height < 500 ? 20 : size.height < 680 && typeSize.isAccessibilitySize ? 14 : Self.airMin }

    /// One line of the body (or meaning) font at this text size, from the font itself.
    func lineHeight(meaning: Bool = false) -> CGFloat {
        let t = UITraitCollection(traitsFrom: [UITraitCollection(preferredContentSizeCategory: typeSize.uiCategory),
                                               UITraitCollection(legibilityWeight: bold ? .bold : .regular)])
        let f = meaning
            ? UIFontMetrics(forTextStyle: .body).scaledFont(for: UIFont(name: "Georgia-Italic", size: 19) ?? .systemFont(ofSize: 19), compatibleWith: t)
            : UIFont.preferredFont(forTextStyle: .body, compatibleWith: t)
        return ceil(f.lineHeight)
    }
    /// Space between paragraphs: a full line plus a little more air.
    func paragraphGap(meaning: Bool) -> CGFloat { lineHeight(meaning: meaning) + 24 }

    /// A cover keeps its summary only with this much room to spare. It began as a guard
    /// against the old measuring error; the owner kept it as design (2026-12-21:
    /// "negative space is a good thing").
    var coverSpare: CGFloat { isWide ? 8 : 8 + 2 * (lineHeight() + Self.bodyLineSpacing) }
}

extension EnvironmentValues {
    /// The fold of a half-open iPhone Duo (PageMetrics.fold), or nil: closed, flat, or any other device.
    @Entry var fold: ClosedRange<CGFloat>? = nil
}

extension GeometryProxy {
    /// Where iOS says the screen is folded, measured along the text; only while it is half open.
    func fold(_ page: EdgeInsets) -> ClosedRange<CGFloat>? {
        guard #available(iOS 27.1, *) else { return nil }
        guard let f = reservedRegions(kind: .division).first(where: { $0.isActive && $0.frame.height > $0.frame.width })?.frame else { return nil }
        let x = f.minX + safeAreaInsets.leading - page.leading - PageMetrics.hPad
        return x...(x + f.width)
    }
}

/// Measures a view by laying it out, offscreen, exactly as the reader would.
@MainActor
enum Measure {
    private static let host: UIHostingController<AnyView> = {
        let h = UIHostingController(rootView: AnyView(EmptyView()))
        h.sizingOptions = []
        return h
    }()

    private static func size(_ v: some View, proposal: CGSize, m: PageMetrics, model: AppModel) -> CGSize {
        host.rootView = AnyView(v
            .environment(model)
            .environment(\.dynamicTypeSize, m.typeSize)
            .environment(\.legibilityWeight, m.bold ? .bold : .regular))
        let s = host.sizeThatFits(in: proposal)
        host.rootView = AnyView(EmptyView())       // let go of the model between measurements
        return s
    }

    /// Height at a fixed width.
    static func height(_ v: some View, width: CGFloat, m: PageMetrics, model: AppModel) -> CGFloat {
        size(v.frame(width: width).fixedSize(horizontal: false, vertical: true),
             proposal: CGSize(width: width, height: .greatestFiniteMagnitude), m: m, model: model).height
    }

    /// Width the view needs on one line, at its ideal size.
    static func idealWidth(_ v: some View, m: PageMetrics, model: AppModel) -> CGFloat {
        size(v.fixedSize(), proposal: CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude),
             m: m, model: model).width
    }
}

@MainActor
enum Paginator {
    private static var cache: [String: [SubjectPage]] = [:]
    private static var barsCache: [String: Bars] = [:]

    /// One rule for the header and footer at every text size: one line if it fits,
    /// otherwise stack the items and let each wrap. Decided once, by laying out the
    /// one-line bar with room for BACK and a page count, and used for both measuring
    /// and drawing, so the bars never change with your place in the reader.
    struct Bars: Hashable { let headerWraps: Bool; let footerWraps: Bool }
    static func bars(for card: Card, _ m: PageMetrics, model: AppModel) -> Bars {
        let key = "\(card.id)|\(Int(m.size.width))|\(m.typeSize)|\(m.bold)"
        if let hit = barsCache[key] { return hit }
        let p = Palette.paper
        let head = Measure.idealWidth(PageHeader(card: card, pageIndex: 0, count: 2, wraps: false, worstCase: true).smallCaps(p),
                                      m: m, model: model)
        let foot = Measure.idealWidth(PageFooter(card: card, wraps: false, worstCase: true).smallCaps(p), m: m, model: model)
        let b = Bars(headerWraps: head > m.textWidth, footerWraps: foot > m.textWidth)
        barsCache[key] = b
        return b
    }

    static func pages(for card: Card, metrics m: PageMetrics, model: AppModel) -> [SubjectPage] {
        let key = "\(card.id)|\(card.revision ?? 1)|\(Int(m.size.width))x\(Int(m.size.height))|\(m.typeSize)|\(m.bold)"
        if let hit = cache[key] { return hit }
        let out = build(card, m, model)
        cache[key] = out
        return out
    }

    /// Height of a candidate page, laid out as the reader draws it.
    static func pageHeight(_ card: Card, _ page: SubjectPage, _ m: PageMetrics, _ model: AppModel) -> CGFloat {
        Measure.height(PageView(card: card, page: page, count: 2, metrics: m, bars: bars(for: card, m, model: model),
                                safeArea: EdgeInsets(), measuring: true),
                       width: m.size.width, m: m, model: model)
    }
    /// Instrument: the planned heights of a page's header, middle and footer.
    static func partHeights(_ card: Card, _ page: SubjectPage, _ m: PageMetrics, _ model: AppModel) -> [String: Double] {
        let b = bars(for: card, m, model: model), w = m.textWidth, p = Palette.paper
        let view = PageView(card: card, page: page, count: 2, metrics: m, bars: b, safeArea: EdgeInsets(), measuring: true)
        return ["header": Double(Measure.height(PageHeader(card: card, pageIndex: 0, count: 2, wraps: b.headerWraps, worstCase: true).smallCaps(p), width: w, m: m, model: model)),
                "footer": Double(Measure.height(PageFooter(card: card, wraps: b.footerWraps, worstCase: true).smallCaps(p), width: w, m: m, model: model)),
                "page": Double(Measure.height(view, width: m.size.width, m: m, model: model))]
    }
    private static func fits(_ card: Card, _ page: SubjectPage, _ m: PageMetrics, _ model: AppModel, spare: CGFloat = 0) -> Bool {
        // No leeway: the plan and the page lay out alike to the pixel (a third of a point
        // here), so a page even one pixel over doesn't fit (2026-12-21: a 0.5 pt allowance
        // let 860.33 pass for 860, and the page fell back to scrolling).
        pageHeight(card, page, m, model) + spare <= m.size.height + 0.001
    }

    /// The cover: picture, headline, and the whole summary if it fits with room to spare.
    /// If it doesn't, the summary moves, whole, to its own page right after the cover and
    /// the cover keeps the largest picture that fits beside the headline (owner,
    /// 2026-12-17: simpler than splitting the summary).
    private static func coverPlan(_ card: Card, _ m: PageMetrics, _ model: AppModel) -> SubjectPage {
        func cover(_ share: CGFloat, _ text: String) -> SubjectPage {
            SubjectPage(index: 0, kind: .cover, text: text, pictureShare: share)
        }
        // On a wide page the picture has its own half: its size takes nothing from the words.
        let shares = m.isWide ? [PageMetrics.coverShares[0]] : PageMetrics.coverShares
        for s in shares where fits(card, cover(s, card.body), m, model, spare: m.coverSpare) {
            return cover(s, card.body)
        }
        // The largest words on a small screen (a closed iPhone Duo): a small picture before a page that scrolls.
        let s = (shares + (m.typeSize.isAccessibilitySize ? [0.18, 0.12] : [])).first { fits(card, cover($0, ""), m, model) } ?? shares.last!
        return cover(s, "")
    }

    private static func build(_ card: Card, _ m: PageMetrics, _ model: AppModel) -> [SubjectPage] {
        var pages: [SubjectPage] = []
        func add(_ p: SubjectPage) { pages.append(p) }

        // 1. The cover; the summary stays on it, or moves whole to the next page(s).
        let cover = coverPlan(card, m, model)
        add(cover)
        if cover.text.isEmpty {
            let chunks = flow(card.body, meaning: false, m, model) { chunk, _ in
                fits(card, SubjectPage(index: 1, kind: .body, text: chunk), m, model)
            }
            for chunk in chunks { add(SubjectPage(index: pages.count, kind: .body, text: chunk)) }
        }

        // 2. The turn: the question the story answers, alone on its page.
        if let t = card.turn, !t.isEmpty {
            add(SubjectPage(index: pages.count, kind: .turn, text: t))
        }

        // 3. Story beats: each starts its own page; the picture is on the first.
        for (bi, beat) in (card.story ?? []).enumerated() {
            let chunks = flow(beat.text, meaning: false, m, model) { chunk, first in
                fits(card, SubjectPage(index: 1, kind: .beat, label: beat.label, picture: first ? beat.picture : nil,
                                       beatIndex: bi, text: chunk), m, model)
            }
            for (i, chunk) in chunks.enumerated() {
                add(SubjectPage(index: pages.count, kind: .beat, label: beat.label,
                                picture: i == 0 ? beat.picture : nil, beatIndex: bi, text: chunk))
            }
        }

        // 4. What it adds up to.
        if let meaning = card.meaning, !meaning.isEmpty {
            let chunks = flow(meaning, meaning: true, m, model) { chunk, _ in
                fits(card, SubjectPage(index: 1, kind: .ending, text: chunk, isMeaning: true), m, model)
            }
            for chunk in chunks { add(SubjectPage(index: pages.count, kind: .ending, text: chunk, isMeaning: true)) }
        }

        // 5. The closing thought, alone on the last page.
        add(SubjectPage(index: pages.count, kind: .closing, closing: card.closing))
        return pages
    }

    /// Split markdown text into pages: `fits(chunk, isFirstPage)` says whether a page
    /// holding that chunk fits. Breaks between sentences (between words only if a single
    /// sentence is taller than a whole page). Paragraphs stay paragraphs.
    static func flow(_ text: String, meaning: Bool, _ m: PageMetrics, _ model: AppModel,
                     fits: (String, Bool) -> Bool) -> [String] {
        typealias Unit = (text: String, newParagraph: Bool)
        let paragraphs = text.components(separatedBy: "\n\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var units: [Unit] = []
        for p in paragraphs {
            for (i, s) in sentences(in: p).enumerated() { units.append((s, i == 0)) }
        }
        func render(_ chunk: [Unit]) -> String {
            chunk.enumerated().map { i, u in i == 0 ? u.text : (u.newParagraph ? "\n\n" : " ") + u.text }.joined()
        }
        // Most text fits one page at the usual sizes: one measurement settles it.
        if fits(render(units), true) { return [render(units)] }

        // Not even one word fits a page of its own: splitting would give every word a page.
        // Keep the text whole; the page scrolls.
        let word = String(units.first?.text.split(separator: " ").first ?? "")
        guard fits(word, false) else { return [render(units)] }

        var chunks: [[Unit]] = []
        var current: [Unit] = []
        func ok(_ c: [Unit]) -> Bool { fits(render(c), chunks.isEmpty) }
        for u in units {
            if ok(current + [u]) { current.append(u); continue }
            if !current.isEmpty { chunks.append(current); current = [] }
            if ok([u]) { current = [u]; continue }
            // A single sentence taller than a page (enormous text): split by words.
            var line: [Unit] = []
            for (i, w) in u.text.split(separator: " ").map(String.init).enumerated() {
                let wu: Unit = (w, i == 0 && u.newParagraph)
                if line.isEmpty || ok(line + [wu]) { line.append(wu) }
                else { chunks.append(line); line = [(w, false)] }
            }
            current = line
        }
        if !current.isEmpty || chunks.isEmpty { chunks.append(current) }

        // Balance the last two pages, so a beat that spills over never leaves one
        // stranded line: move sentences forward while the last page stays no fuller
        // than the one before it.
        if chunks.count >= 2 {
            let textWidth = m.columnWidth
            func textHeight(_ c: [Unit]) -> CGFloat {
                Measure.height(PageParagraphs(text: render(c), isMeaning: meaning), width: textWidth, m: m, model: model)
            }
            var prev = chunks[chunks.count - 2], last = chunks[chunks.count - 1]
            while prev.count > 1 {
                // The old first sentence of the last page keeps its own paragraph flag; when
                // it continued a paragraph, it now joins the moved sentence with a space.
                let newPrev = Array(prev.dropLast()), newLast = [prev[prev.count - 1]] + last
                guard fits(render(newLast), false), textHeight(newLast) <= textHeight(newPrev) else { break }
                prev = newPrev; last = newLast
            }
            chunks[chunks.count - 2] = prev; chunks[chunks.count - 1] = last
        }
        return chunks.map(render)
    }

    /// The same place after the pages were cut anew (the phone was turned, unfolded, the text size
    /// changed): the page that now holds the first words of the one you were on.
    static func samePlace(_ n: Int, from old: [SubjectPage], to new: [SubjectPage]) -> Int {
        guard old.indices.contains(n) else { return min(n, max(0, new.count - 1)) }
        let here = old[n]
        func same(_ p: SubjectPage) -> Bool { p.kind == here.kind && p.beatIndex == here.beatIndex }
        let before = old[..<n].filter(same).map(\.text.count).reduce(0, +)
        var at = 0, found: Int?
        for p in new where same(p) { if at <= before { found = p.index }; at += p.text.count }
        return found ?? 0          // the summary went back to the cover
    }

    static func sentences(in text: String) -> [String] {
        let t = NLTokenizer(unit: .sentence)
        t.string = text
        var out: [String] = []
        t.enumerateTokens(in: text.startIndex..<text.endIndex) { r, _ in
            let s = text[r].trimmingCharacters(in: .whitespacesAndNewlines)
            if !s.isEmpty { out.append(s) }
            return true
        }
        return out.isEmpty ? [text] : out
    }
}

extension DynamicTypeSize {
    var uiCategory: UIContentSizeCategory {
        switch self {
        case .xSmall: return .extraSmall
        case .small: return .small
        case .medium: return .medium
        case .large: return .large
        case .xLarge: return .extraLarge
        case .xxLarge: return .extraExtraLarge
        case .xxxLarge: return .extraExtraExtraLarge
        case .accessibility1: return .accessibilityMedium
        case .accessibility2: return .accessibilityLarge
        case .accessibility3: return .accessibilityExtraLarge
        case .accessibility4: return .accessibilityExtraExtraLarge
        case .accessibility5: return .accessibilityExtraExtraExtraLarge
        @unknown default: return .large
        }
    }
}

// ==== LEGO END: 20 Paginator (Reflowing Pages) ====
