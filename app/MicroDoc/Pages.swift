//  Pages.swift — turns one subject into screen-sized pages, like an e-book.
//  Writers think in beats (docs/FORMAT_V2.md): one idea per page at the default
//  text size. At larger sizes a beat that no longer fits continues on the next
//  page, breaking between sentences, so nothing ever scrolls and the vertical
//  swipe stays free for "next subject". Measured once per size with UIKit, in a
//  single pass, so the reader never sees a page adjust itself.

import SwiftUI
import UIKit
import NaturalLanguage

// ==== LEGO START: 20 Paginator (Reflowing Pages) ====

/// One screen of a subject.
struct SubjectPage: Hashable, Identifiable {
    enum Kind: Hashable { case cover, body, beat, ending }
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
    /// The closing line, on the last page only.
    var closing: String? = nil
    var id: Int { index }
}

/// Everything that changes how much fits on a page.
struct PageMetrics: Hashable {
    let size: CGSize               // the page, inside the safe area
    let typeSize: DynamicTypeSize
    let bold: Bool

    static let hPad: CGFloat = 24, topPad: CGFloat = 12, bottomPad: CGFloat = 8, gap: CGFloat = 14
    static let closingGap: CGFloat = 24, bodyLineSpacing: CGFloat = 7, safety: CGFloat = 8
    /// Story pages: at least this much air above and below the text, which sits
    /// centred between header and footer (owner, 2026-12-03: "more air").
    static let airMin: CGFloat = 36
    /// Cover picture shares to try, largest first (the same steps the v1 card used).
    static let coverShares: [CGFloat] = [0.36, 0.29, 0.25]
    static let beatPictureShare: CGFloat = 0.30

    var textWidth: CGFloat { max(100, size.width - 2 * Self.hPad) }
    var traits: UITraitCollection {
        UITraitCollection(traitsFrom: [UITraitCollection(preferredContentSizeCategory: typeSize.uiCategory),
                                       UITraitCollection(legibilityWeight: bold ? .bold : .regular)])
    }
    func pictureHeight(share: CGFloat) -> CGFloat { min(size.width * 0.75, size.height * share) }
}

enum Paginator {
    private static var cache: [String: [SubjectPage]] = [:]

    static func pages(for card: Card, metrics m: PageMetrics) -> [SubjectPage] {
        let key = "\(card.id)|\(card.revision ?? 1)|\(Int(m.size.width))x\(Int(m.size.height))|\(m.typeSize)|\(m.bold)"
        if let hit = cache[key] { return hit }
        let out = build(card, m)
        cache[key] = out
        return out
    }

    /// The cover picture share that leaves room for the cover line and at least the
    /// first sentence of the gist (the largest picture that still lets the cover read).
    static func coverShare(for card: Card, metrics m: PageMetrics) -> CGFloat {
        let f = Fonts(m)
        let head = f.height(coverLine(card, f), width: m.textWidth)
        let first = sentences(in: card.body).first ?? card.body
        let firstH = f.height(plain(first), font: f.body, spacing: PageMetrics.bodyLineSpacing, width: m.textWidth)
        let wholeH = Fonts.measureBlock(card.body, font: f.body, spacing: PageMetrics.bodyLineSpacing, width: m.textWidth)
        func room(_ share: CGFloat) -> CGFloat {
            m.size.height - f.chrome - m.pictureHeight(share: share) - head - 4 * PageMetrics.gap - PageMetrics.safety
        }
        // Prefer the largest picture that keeps the whole gist on the cover; failing
        // that, the largest that fits its first sentence.
        if let s = PageMetrics.coverShares.first(where: { room($0) >= wholeH }) { return s }
        return PageMetrics.coverShares.first(where: { room($0) >= firstH }) ?? PageMetrics.coverShares.last!
    }

    private static func build(_ card: Card, _ m: PageMetrics) -> [SubjectPage] {
        let f = Fonts(m)
        let W = m.textWidth
        var pages: [SubjectPage] = []
        func add(_ p: SubjectPage) { pages.append(p) }

        // Room for text on a story page: header + footer, with air above and below.
        let fullRoom = m.size.height - f.chrome - 2 * PageMetrics.airMin - PageMetrics.safety
        // Cover: picture + cover line, then the gist.
        let share = coverShare(for: card, metrics: m)
        let coverRoom = m.size.height - f.chrome - m.pictureHeight(share: share)
            - f.height(coverLine(card, f), width: W) - 4 * PageMetrics.gap - PageMetrics.safety

        let deep = card.isDeep
        let closingH = PageMetrics.closingGap + f.height(plain(card.closing), font: f.closing, spacing: 3, width: W)

        // 1. The gist (cover, flowing onto body pages if needed).
        let gist = flow(card.body, font: f.body, spacing: PageMetrics.bodyLineSpacing, width: W,
                        first: coverRoom, rest: fullRoom)
        for (i, chunk) in gist.enumerated() {
            add(SubjectPage(index: pages.count, kind: i == 0 ? .cover : .body, text: chunk))
        }

        // 2. Story beats: each starts its own page.
        let labelH = f.lineHeight(f.label) + PageMetrics.gap
        for (bi, beat) in (card.story ?? []).enumerated() {
            let picH = beat.picture != nil ? m.pictureHeight(share: PageMetrics.beatPictureShare) + PageMetrics.gap : 0
            let chunks = flow(beat.text, font: f.body, spacing: PageMetrics.bodyLineSpacing, width: W,
                              first: fullRoom - labelH - picH, rest: fullRoom - labelH)
            for (i, chunk) in chunks.enumerated() {
                add(SubjectPage(index: pages.count, kind: .beat, label: beat.label,
                                picture: i == 0 ? beat.picture : nil, beatIndex: bi, text: chunk))
            }
        }

        // 3. The ending: meaning + closing on a final page (deep cards), or the
        //    closing under the last text page when it fits (v1 cards).
        if deep {
            if let meaning = card.meaning, !meaning.isEmpty {
                let chunks = flow(meaning, font: f.meaning, spacing: 5, width: W,
                                  first: fullRoom - closingH, rest: fullRoom - closingH)
                for chunk in chunks {
                    add(SubjectPage(index: pages.count, kind: .ending, text: chunk, isMeaning: true))
                }
                pages[pages.count - 1].closing = card.closing
            } else {
                add(SubjectPage(index: pages.count, kind: .ending, closing: card.closing))
            }
        } else {
            let last = pages[pages.count - 1]
            let room = last.kind == .cover ? coverRoom : fullRoom
            let used = Fonts.measureBlock(last.text, font: f.body, spacing: PageMetrics.bodyLineSpacing, width: W)
            if used + closingH <= room { pages[pages.count - 1].closing = card.closing }
            else { add(SubjectPage(index: pages.count, kind: .ending, closing: card.closing)) }
        }
        return pages
    }

    /// Split markdown text into chunks that fit: the first chunk in `first` points,
    /// the rest in `rest`. Breaks between sentences (between words only if a single
    /// sentence is taller than a whole page). Paragraphs stay paragraphs.
    static func flow(_ text: String, font: UIFont, spacing: CGFloat, width: CGFloat,
                     first: CGFloat, rest: CGFloat) -> [String] {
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
        func height(_ chunk: [Unit]) -> CGFloat { Fonts.measureBlock(render(chunk), font: font, spacing: spacing, width: width) }
        var chunks: [[Unit]] = []
        var current: [Unit] = []
        func room() -> CGFloat { max(chunks.isEmpty ? first : rest, 20) }
        for u in units {
            if height(current + [u]) <= room() { current.append(u); continue }
            if !current.isEmpty { chunks.append(current); current = [] }
            if height([u]) <= room() { current = [u]; continue }
            // A single sentence taller than a page (enormous text): split by words.
            var line: [Unit] = []
            for (i, w) in u.text.split(separator: " ").map(String.init).enumerated() {
                let wu: Unit = (w, i == 0 && u.newParagraph)
                if height(line + [wu]) <= room() { line.append(wu) }
                else { if !line.isEmpty { chunks.append(line) }; line = [(w, false)] }
            }
            current = line
        }
        if !current.isEmpty || chunks.isEmpty { chunks.append(current) }

        // Balance the last two pages, so a beat that spills over never leaves one
        // stranded line: move sentences forward while the pages grow more even.
        if chunks.count >= 2 {
            var prev = chunks[chunks.count - 2], last = chunks[chunks.count - 1]
            while prev.count > 1 {
                let moved = prev[prev.count - 1]
                let newPrev = Array(prev.dropLast())
                // The old first sentence of the last page keeps its own paragraph flag; when
                // it continued a paragraph, it now joins the moved sentence with a space.
                let newLast = [moved] + last
                // Compare how full each page is (the earlier page may also hold a picture).
                let prevRoom = max(chunks.count == 2 ? first : rest, 20), lastRoom = max(rest, 20)
                guard height(newLast) <= lastRoom,
                      height(newLast) / lastRoom <= height(newPrev) / prevRoom else { break }
                prev = newPrev; last = newLast
            }
            chunks[chunks.count - 2] = prev; chunks[chunks.count - 1] = last
        }
        return chunks.map(render)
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

    /// Markdown → the plain text that will actually be drawn (for measuring).
    static func plain(_ md: String) -> String {
        guard let a = try? AttributedString(markdown: md, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else { return md }
        return String(a.characters)
    }

    /// Headline (bold serif) followed by the turn (italic serif), as one paragraph.
    static func coverLine(_ card: Card, _ f: Fonts) -> NSAttributedString {
        let s = NSMutableAttributedString(string: plain(card.headline), attributes: [.font: f.headline])
        if let t = card.turn, !t.isEmpty {
            s.append(NSAttributedString(string: " " + plain(t), attributes: [.font: f.turn]))
        }
        let ps = NSMutableParagraphStyle(); ps.lineSpacing = 1
        s.addAttribute(.paragraphStyle, value: ps, range: NSRange(location: 0, length: s.length))
        return s
    }
}

/// UIKit twins of the SwiftUI fonts in Theme, scaled for the page's text size.
struct Fonts {
    let headline, turn, body, closing, meaning, label: UIFont
    let chrome: CGFloat            // header + footer + paddings

    init(_ m: PageMetrics) {
        let t = m.traits
        func scaled(_ name: String, _ size: CGFloat, _ style: UIFont.TextStyle) -> UIFont {
            UIFontMetrics(forTextStyle: style).scaledFont(for: UIFont(name: name, size: size) ?? .systemFont(ofSize: size), compatibleWith: t)
        }
        headline = scaled(Typeface.headlineName, Typeface.headlineSize, .largeTitle)
        turn = scaled(Typeface.turnName, Typeface.headlineSize, .largeTitle)
        body = UIFont.preferredFont(forTextStyle: .body, compatibleWith: t)
        closing = scaled("Georgia-Italic", 16, .callout)
        meaning = scaled("Georgia-Italic", 19, .body)
        label = UIFont.preferredFont(forTextStyle: .caption2, compatibleWith: t)
        let labelLine = label.lineHeight + 4
        let header = max(28, labelLine)
        let footer = 10 + 1 + max(32, labelLine)          // spacing + hairline + buttons
        chrome = PageMetrics.topPad + header + footer + PageMetrics.bottomPad
    }

    func lineHeight(_ f: UIFont) -> CGFloat { ceil(f.lineHeight) }

    func height(_ s: NSAttributedString, width: CGFloat) -> CGFloat {
        ceil(s.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                            options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil).height)
    }
    func height(_ s: String, font: UIFont, spacing: CGFloat, width: CGFloat) -> CGFloat {
        Self.measure(s, font: font, spacing: spacing, width: width)
    }
    /// Space between paragraphs: a full line plus a little more air.
    static func paraGap(_ f: UIFont) -> CGFloat { ceil(f.lineHeight) + 24 }

    /// Height of markdown text drawn as separate paragraphs (split on blank lines).
    static func measureBlock(_ md: String, font: UIFont, spacing: CGFloat, width: CGFloat) -> CGFloat {
        let paras = md.components(separatedBy: "\n\n")
        return paras.map { measure(Paginator.plain($0), font: font, spacing: spacing, width: width) }.reduce(0, +)
            + CGFloat(max(0, paras.count - 1)) * paraGap(font)
    }

    static func measure(_ s: String, font: UIFont, spacing: CGFloat, width: CGFloat) -> CGFloat {
        let ps = NSMutableParagraphStyle(); ps.lineSpacing = spacing
        let a = NSAttributedString(string: s, attributes: [.font: font, .paragraphStyle: ps])
        return ceil(a.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                   options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil).height)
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
