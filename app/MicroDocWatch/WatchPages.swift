//  WatchPages.swift — cuts a card into pages for a small screen.

import SwiftUI
import UIKit

// ==== LEGO START: 53 Watch Pages (Whole Sentences, Even Pages) ====

struct WatchPage: Identifiable {
    enum Kind { case cover, headline, words, turn, meaning, closing }
    let id: Int, kind: Kind
    var label: String? = nil
    var words = AttributedString()
    /// Taller than the screen: one long sentence, or large letters. It scrolls.
    var scrolls = false
}

@MainActor
enum WatchPages {
    /// The words start just under the time, and stop where the round corners would cut into a line.
    static let side: CGFloat = 11, bottom: CGFloat = 18
    static func top(_ safe: EdgeInsets) -> CGFloat { max(0, safe.top - 12) }
    private static var cache: [String: [WatchPage]] = [:]
    static func forget() { cache = [:]; WatchCover.read.removeAllObjects() }

    /// As many whole sentences to a page as fit; a paragraph starts a page; its pages are as few as will hold it,
    /// and then as even as they can be.
    static func of(_ c: WatchCard, _ room: CGSize, _ type: DynamicTypeSize, bold: Bool) -> [WatchPage] {
        let key = "\(c.id)|\(Int(room.width))x\(Int(room.height))|\(type)|\(bold)"
        if let hit = cache[key] { return hit }
        var out = c.svg == nil ? [] : [WatchPage(id: 0, kind: .cover)]           // the drawing, alone (Mark, 2027-01-01)
        func add(_ text: String?, _ kind: WatchPage.Kind, label: String? = nil) {
            guard let text, !text.isEmpty else { return }
            let above = label == nil ? 0 : ceil(labelFont.lineHeight) + 6
            var first = true
            for para in text.components(separatedBy: "\n\n") {
                for (s, tall) in even(para, kind, room, above: first ? above : 0) {
                    let l = first ? label : nil
                    out.append(WatchPage(id: out.count, kind: kind, label: l, words: AttributedString(styled(s, kind)),
                                         scrolls: tall + (l == nil ? 0 : above) > room.height))
                    first = false
                }
            }
        }
        add(c.headline, .headline); add(c.body, .words); add(c.turn, .turn)
        for b in c.story ?? [] { add(b.text, .words, label: b.label) }
        add(c.meaning, .meaning); add(c.closing, .closing)
        if cache.count > 40 { cache = [:] }
        cache[key] = out
        return out
    }

    private static func even(_ para: String, _ kind: WatchPage.Kind, _ room: CGSize, above: CGFloat) -> [(String, CGFloat)] {
        let bits = Sentences.split(para).map { String(para[$0]) }
        guard !bits.isEmpty else { return [] }
        var best: [(pages: Int, tall: CGFloat, from: Int)] = [(0, 0, 0)]
        for j in 1...bits.count {
            var mine = (pages: Int.max, tall: CGFloat(0), from: j - 1)
            for i in stride(from: j - 1, through: 0, by: -1) {
                let h = height(bits[i..<j].joined(separator: " "), kind, room.width) + (i == 0 ? above : 0)
                if h > room.height, j - i > 1 { break }           // more sentences are only taller
                let n = best[i].pages + 1, t = max(best[i].tall, h)
                if n < mine.pages || (n == mine.pages && t < mine.tall) { mine = (n, t, i) }
            }
            best.append(mine)
        }
        var out: [(String, CGFloat)] = [], j = bits.count
        while j > 0 {
            let s = bits[best[j].from..<j].joined(separator: " ")
            out.insert((s, height(s, kind, room.width)), at: 0); j = best[j].from
        }
        return out
    }

    private static func height(_ s: String, _ kind: WatchPage.Kind, _ width: CGFloat) -> CGFloat {
        ceil(styled(s, kind).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                          options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil).height)
    }

    // MARK: Letters. Apple's text styles, so they follow the Watch's own text size. New York for the serif: the Watch has no Georgia.
    static var labelFont: UIFont { UIFontMetrics(forTextStyle: .caption2).scaledFont(for: .systemFont(ofSize: 10.5)) }
    static func font(_ kind: WatchPage.Kind, italic: Bool) -> UIFont {
        let reading = kind == .words || kind == .meaning
        let plain = UIFont.preferredFont(forTextStyle: reading ? .body : kind == .headline ? .title2 : .title3)
        var d = plain.fontDescriptor
        if kind != .words { d = d.withDesign(.serif) ?? d }
        if kind == .headline { d = d.withSymbolicTraits(.traitBold) ?? d }
        if italic { d = d.withSymbolicTraits(d.symbolicTraits.union(.traitItalic)) ?? d }
        return UIFont(descriptor: d, size: plain.pointSize + (reading ? 2 : 0))           // Apple's body was small for a wrist (Mark)
    }
    private static func styled(_ s: String, _ kind: WatchPage.Kind) -> NSAttributedString {
        let read = (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
        let out = NSMutableAttributedString(), space = NSMutableParagraphStyle()
        space.lineSpacing = 1.5
        for run in read.runs {
            let leaning = run.inlinePresentationIntent?.contains(.emphasized) == true
            out.append(NSAttributedString(string: String(read[run.range].characters),
                                          attributes: [.font: font(kind, italic: kind == .headline ? leaning : leaning != (kind != .words)), .paragraphStyle: space]))
        }
        return out
    }
}

// ==== LEGO END: 53 Watch Pages (Whole Sentences, Even Pages) ====
