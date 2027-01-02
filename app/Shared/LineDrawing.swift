import CoreGraphics
import CoreText
import Foundation
import os
import SwiftUI

// ==== LEGO START: 35 Line Drawings (SVG Text, Drawn Live) ====

/// A drawing described in words (SVG), read once and then drawn live, straight to the screen
/// at whatever size it has there (owner, 2026-12-31). It knows the plain shapes the library's
/// drawings are made of (path, line, polyline, polygon, circle, ellipse, rect, text, g) and
/// nothing that could reach outside: no links, scripts or images.
final class LineDrawing: @unchecked Sendable {          // never changes once it is read
    fileprivate struct Style {
        var fill = true, stroke = false, width = 1.0, opacity = 1.0, fillOpacity = 1.0, strokeOpacity = 1.0
        var cap = CGLineCap.butt, join = CGLineJoin.miter, dash: [CGFloat] = [], evenOdd = false
        var size = 16.0, anchor = "start", spacing = 0.0, bold = false
    }
    fileprivate enum Mark { case shape(CGPath, Style, CGAffineTransform), words(String, Style, CTLine, CGAffineTransform) }        // the line's left end

    /// The part of the plane the drawing fills.
    let box: CGRect
    private let marks: [Mark]
    /// Width for each point of height.
    var aspect: CGFloat { box.width / box.height }

    /// The drawing inside an AI's answer or a file, without anything around it; nil if it can't be one.
    static func text(in svg: String) -> String? {
        guard svg.utf8.count < 200_000, let start = svg.range(of: "<svg"), let end = svg.range(of: "</svg>", options: .backwards), start.lowerBound < end.lowerBound else { return nil }
        let text = String(svg[start.lowerBound..<end.upperBound])
        return text.contains("<!DOCTYPE") || text.contains("<!ENTITY") ? nil : text
    }

    convenience init?(file: URL) {
        guard let d = try? Data(contentsOf: file) else { return nil }
        self.init(String(decoding: d, as: UTF8.self))
    }
    /// Nil when the words aren't a drawing.
    init?(_ svg: String) {
        guard let text = Self.text(in: svg), let head = text.range(of: #"viewBox\s*=\s*["'][^"']+"#, options: .regularExpression) else { return nil }
        let b = Reading.numbers(String(text[head].drop { $0 != "\"" && $0 != "'" }))
        guard b.count == 4, b[2] > 0, b[3] > 0, b[3] / b[2] < 3, b[2] / b[3] < 5 else { return nil }
        let reading = Reading(), parser = XMLParser(data: Data(text.utf8))
        parser.delegate = reading; parser.shouldResolveExternalEntities = false
        guard parser.parse(), !reading.marks.isEmpty else { return nil }
        box = CGRect(x: b[0], y: b[1], width: b[2], height: b[3]); marks = Self.evenCaption(reading.marks, in: box)
    }

    /// Every caption in the same letters on the same line (Mark, 2026-12-31, choosing between two
    /// pictures): the lowest words of a drawing, when they stand alone in the middle near its
    /// bottom edge. Sizes are for a page 200 wide. Words that belong to a part of the picture stay
    /// where they are, and so does a caption whose new line would run into the drawing.
    private static func evenCaption(_ given: [Mark], in box: CGRect) -> [Mark] {
        let k = box.width / 200, floor = box.maxY - box.height * 0.2
        let low = given.indices.filter { if case .words(_, _, _, let at) = given[$0] { return at.ty > floor }; return false }
        guard low.count == 1, case .words(let text, let old, _, let at) = given[low[0]], old.anchor == "middle", at.b == 0, at.c == 0, at.a == 1, at.d == 1,
              case let middle = at.tx + Reading.width(Reading.line(text, old)) / 2, abs(middle - box.midX) <= 12 * k,
              !text.contains("\u{a0}") else { return given }
        var s = old; s.size = 7.5 * k; s.spacing = 2 * k; s.bold = false
        var line = Reading.line(text, s), wide = Reading.width(line) - s.spacing
        if wide > box.width * 0.95 {                 // a long one: smaller, to fit
            let fit = box.width * 0.95 / wide; s.size *= fit; s.spacing *= fit
            line = Reading.line(text, s); wide = Reading.width(line) - s.spacing
        }
        func place(_ y: CGFloat) -> CGAffineTransform { CGAffineTransform(translationX: box.midX - wide / 2, y: y) }
        let y = box.maxY - 8 * k, room = CGRect(x: box.midX - wide / 2, y: y - 5.6 * k, width: wide, height: 5.6 * k).insetBy(dx: -2 * k, dy: -2.5 * k)
        let free = !given.contains { mark in
            guard case .shape(let p, let s, let placed) = mark else { return false }
            var t = placed
            guard let ink = (s.stroke ? p.copy(strokingWithWidth: s.width, lineCap: s.cap, lineJoin: s.join, miterLimit: 4) : p).copy(using: &t), ink.boundingBox.intersects(room) else { return false }
            return ink.intersects(CGPath(rect: room, transform: nil)) || (s.fill && p.copy(using: &t)?.intersects(CGPath(rect: room, transform: nil)) == true)
        }
        var marks = given
        marks[low[0]] = .words(text, s, line, free ? place(y) : place(at.ty))
        return marks
    }

    /// Where there is ink: the drawing without the empty room around it. A small screen shows only this part.
    func inked() -> CGRect {
        let all = marks.reduce(CGRect.null) { all, mark in
            switch mark {
            case let .shape(p, s, t): let b = p.boundingBoxOfPath; return b.isNull ? all : all.union(b.insetBy(dx: s.stroke ? -s.width / 2 : 0, dy: s.stroke ? -s.width / 2 : 0).applying(t))
            case let .words(_, s, line, t): return all.union(CGRect(x: 0, y: -s.size * 0.8, width: Reading.width(line), height: s.size).applying(t))
            }
        }.intersection(box)
        return all.isNull || all.width < 1 || all.height < 1 ? box : all
    }


    /// Draws it into `rect` of a page whose y grows downward, in one ink.
    func draw(in ctx: CGContext, _ rect: CGRect, ink: CGColor) {
        ctx.saveGState(); defer { ctx.restoreGState() }
        ctx.translateBy(x: rect.minX, y: rect.minY)
        ctx.scaleBy(x: rect.width / box.width, y: rect.height / box.height)
        ctx.translateBy(x: -box.minX, y: -box.minY)
        func shade(_ by: CGFloat) -> CGColor { ink.copy(alpha: ink.alpha * min(1, max(0, by))) ?? ink }
        for mark in marks {
            ctx.saveGState(); defer { ctx.restoreGState() }
            switch mark {
            case let .shape(p, s, t):
                ctx.concatenate(t)
                if s.fill {
                    ctx.setFillColor(shade(s.opacity * s.fillOpacity))
                    ctx.addPath(p); ctx.fillPath(using: s.evenOdd ? .evenOdd : .winding)
                }
                if s.stroke, s.width > 0 {
                    ctx.setStrokeColor(shade(s.opacity * s.strokeOpacity))
                    ctx.setLineWidth(s.width); ctx.setLineCap(s.cap); ctx.setLineJoin(s.join); ctx.setMiterLimit(4)
                    ctx.setLineDash(phase: 0, lengths: s.dash)
                    ctx.addPath(p); ctx.strokePath()
                }
            case let .words(_, s, line, at):
                ctx.concatenate(at); ctx.scaleBy(x: 1, y: -1)
                ctx.setFillColor(shade(s.opacity * s.fillOpacity))
                ctx.textMatrix = .identity; ctx.textPosition = .zero
                CTLineDraw(line, ctx)
            }
        }
    }
}

/// Reads the elements of one drawing into the marks it is made of.
private final class Reading: NSObject, XMLParserDelegate {
    typealias Style = LineDrawing.Style
    private(set) var marks: [LineDrawing.Mark] = []
    private var styles = [Style()], places = [CGAffineTransform.identity]
    private var words: (text: String, x: CGFloat, y: CGFloat)?
    private var skipping = 0

    // MARK: Reading the elements

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes given: [String: String] = [:]) {
        var a = given
        for part in (given["style"] ?? "").split(separator: ";") {
            let kv = part.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if kv.count == 2 { a[kv[0]] = kv[1] }
        }
        var s = styles.last!
        func paint(_ v: String) -> Bool { !["none", "transparent", "white", "#fff", "#ffffff"].contains(v.lowercased()) }
        if let v = a["fill"] { s.fill = paint(v) }
        if let v = a["stroke"] { s.stroke = paint(v) }
        func num(_ k: String) -> CGFloat? { a[k].flatMap { Self.numbers($0).first } }
        if let v = num("stroke-width") { s.width = v }
        if let v = num("opacity") { s.opacity *= v }
        if let v = num("fill-opacity") { s.fillOpacity = v }
        if let v = num("stroke-opacity") { s.strokeOpacity = v }
        if let v = a["stroke-linecap"] { s.cap = v == "round" ? .round : v == "square" ? .square : .butt }
        if let v = a["stroke-linejoin"] { s.join = v == "round" ? .round : v == "bevel" ? .bevel : .miter }
        if let v = a["stroke-dasharray"] { let n = v == "none" ? [] : Self.numbers(v); s.dash = n.contains { $0 > 0 } && !n.contains { $0 < 0 } ? n : [] }
        if let v = a["fill-rule"] { s.evenOdd = v == "evenodd" }
        if let v = num("font-size") { s.size = v }
        if let v = a["text-anchor"] { s.anchor = v }
        if let v = num("letter-spacing") { s.spacing = v }
        if let v = a["font-weight"] { s.bold = v == "bold" || (Int(v) ?? 400) >= 600 }
        styles.append(s)
        places.append((a["transform"].map(Self.transform) ?? .identity).concatenating(places.last!))
        guard skipping == 0 else { skipping += 1; return }

        let p = CGMutablePath()
        switch name {
        case "svg", "g": return
        case "path": Self.path(a["d"] ?? "", into: p)
        case "line": p.move(to: CGPoint(x: num("x1") ?? 0, y: num("y1") ?? 0)); p.addLine(to: CGPoint(x: num("x2") ?? 0, y: num("y2") ?? 0))
        case "polyline", "polygon":
            let n = Self.numbers(a["points"] ?? ""), pts = stride(from: 0, to: n.count - 1, by: 2).map { CGPoint(x: n[$0], y: n[$0 + 1]) }
            if pts.count > 1 { p.addLines(between: pts); if name == "polygon" { p.closeSubpath() } }
        case "circle", "ellipse":
            let rx = num(name == "circle" ? "r" : "rx") ?? 0, ry = num(name == "circle" ? "r" : "ry") ?? 0
            if rx > 0, ry > 0 { p.addEllipse(in: CGRect(x: (num("cx") ?? 0) - rx, y: (num("cy") ?? 0) - ry, width: rx * 2, height: ry * 2)) }
        case "rect":
            let r = CGRect(x: num("x") ?? 0, y: num("y") ?? 0, width: max(0, num("width") ?? 0), height: max(0, num("height") ?? 0))
            let rx = min(num("rx") ?? num("ry") ?? 0, r.width / 2), ry = min(num("ry") ?? num("rx") ?? 0, r.height / 2)
            if r.width > 0, r.height > 0 { p.addRoundedRect(in: r, cornerWidth: max(0, rx), cornerHeight: max(0, ry)) }
        case "text": words = ("", num("x") ?? 0, num("y") ?? 0); return
        case "tspan" where words != nil: return
        default: skipping = 1; return              // titles, definitions and anything unknown
        }
        draw(p, s)
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { if skipping == 0, words != nil { words!.text += string } }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if skipping > 0 { skipping -= 1 } else if name == "text", let w = words { write(w, styles.last!); words = nil }
        styles.removeLast(); places.removeLast()
    }

    // MARK: Keeping the marks

    private func draw(_ p: CGPath, _ given: Style) {
        guard !p.isEmpty else { return }
        var s = given
        // Dashes finer than anyone could see would only cost time: such a line is drawn whole.
        var pieces = 0; p.applyWithBlock { _ in pieces += 1 }
        let gap = s.dash.reduce(0, +), around = p.boundingBox.width + p.boundingBox.height
        if gap > 0, CGFloat(pieces) * around / gap > 20_000 { s.dash = [] }
        marks.append(.shape(p, s, places.last!))
    }
    private func write(_ w: (text: String, x: CGFloat, y: CGFloat), _ s: Style) {
        let t = w.text.split { " \t\r\n".contains($0) }.joined(separator: " ")         // a hard space is meant to be there
        guard !t.isEmpty else { return }
        let line = Self.line(t, s), wide = Self.width(line)
        let from = w.x - (s.anchor == "middle" ? wide / 2 : s.anchor == "end" ? wide : 0)
        marks.append(.words(t, s, line, CGAffineTransform(translationX: from, y: w.y).concatenating(places.last!)))
    }
    static func width(_ line: CTLine) -> CGFloat { CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) }
    static func line(_ t: String, _ s: Style) -> CTLine {
        let font = CTFontCreateWithName((s.bold ? "Menlo-Bold" : "Menlo-Regular") as CFString, s.size, nil)
        return CTLineCreateWithAttributedString(NSAttributedString(string: t, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font, NSAttributedString.Key(kCTKernAttributeName as String): s.spacing,
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true]))
    }

    // MARK: Numbers, transforms, paths

    static func numbers(_ s: String) -> [CGFloat] {
        var r = Reader(s), out: [CGFloat] = []
        while !r.atEnd { if let n = r.number() { out.append(n) } else { r.skip() } }
        return out
    }
    private static func transform(_ s: String) -> CGAffineTransform {
        var t = CGAffineTransform.identity
        for part in s.split(separator: ")") {
            let kv = part.split(separator: "("); guard kv.count == 2 else { continue }
            let n = numbers(String(kv[1])), m: CGAffineTransform
            switch kv[0].trimmingCharacters(in: CharacterSet(charactersIn: " ,\n\t")) {
            case "translate" where !n.isEmpty: m = .init(translationX: n[0], y: n.count > 1 ? n[1] : 0)
            case "scale" where !n.isEmpty: m = .init(scaleX: n[0], y: n.count > 1 ? n[1] : n[0])
            case "rotate" where !n.isEmpty:
                let c = n.count > 2 ? CGPoint(x: n[1], y: n[2]) : .zero
                m = CGAffineTransform(translationX: c.x, y: c.y).rotated(by: n[0] * .pi / 180).translatedBy(x: -c.x, y: -c.y)
            case "matrix" where n.count == 6: m = .init(a: n[0], b: n[1], c: n[2], d: n[3], tx: n[4], ty: n[5])
            case "skewX" where !n.isEmpty: m = .init(a: 1, b: 0, c: tan(n[0] * .pi / 180), d: 1, tx: 0, ty: 0)
            case "skewY" where !n.isEmpty: m = .init(a: 1, b: tan(n[0] * .pi / 180), c: 0, d: 1, tx: 0, ty: 0)
            default: continue
            }
            t = m.concatenating(t)
        }
        return t
    }

    private struct Reader {
        let c: [UInt8]; var i = 0
        init(_ s: String) { c = Array(s.utf8) }
        var atEnd: Bool { i >= c.count }
        mutating func skip() { i += 1 }
        mutating func space() { while i < c.count, c[i] <= 32 || c[i] == 44 { i += 1 } }
        mutating func letter() -> Character? {
            space(); guard i < c.count, (65...90).contains(c[i]) || (97...122).contains(c[i]) else { return nil }
            i += 1; return Character(UnicodeScalar(c[i - 1]))
        }
        mutating func flag() -> Bool? { space(); guard i < c.count, c[i] == 48 || c[i] == 49 else { return nil }; i += 1; return c[i - 1] == 49 }
        mutating func number() -> CGFloat? {
            space(); let from = i; var j = i, digits = false
            if j < c.count, c[j] == 43 || c[j] == 45 { j += 1 }
            while j < c.count, (48...57).contains(c[j]) { j += 1; digits = true }
            if j < c.count, c[j] == 46 { j += 1; while j < c.count, (48...57).contains(c[j]) { j += 1; digits = true } }
            guard digits else { return nil }
            if j < c.count, c[j] == 101 || c[j] == 69 {
                var e = j + 1; if e < c.count, c[e] == 43 || c[e] == 45 { e += 1 }
                if e < c.count, (48...57).contains(c[e]) { while e < c.count, (48...57).contains(c[e]) { e += 1 }; j = e }
            }
            i = j
            guard let d = Double(String(decoding: c[from..<j], as: UTF8.self)), d.isFinite, abs(d) < 1e6 else { return nil }
            return d
        }
    }

    private static func path(_ d: String, into p: CGMutablePath) {
        var r = Reader(d), cmd: Character = " ", at = CGPoint.zero, start = CGPoint.zero, bend: CGPoint?, quad: CGPoint?
        while true {
            r.space(); if r.atEnd { return }
            if let l = r.letter() { cmd = l } else if cmd == " " || cmd == "Z" || cmd == "z" { return }
            let rel = cmd.isLowercase, o = rel ? at : .zero
            func pt() -> CGPoint? { guard let x = r.number(), let y = r.number() else { return nil }; return CGPoint(x: o.x + x, y: o.y + y) }
            if p.isEmpty, cmd != "M", cmd != "m" { return }
            var newBend: CGPoint?, newQuad: CGPoint?
            switch Character(cmd.uppercased()) {
            case "M": guard let q = pt() else { return }; p.move(to: q); at = q; start = q; cmd = rel ? "l" : "L"
            case "L": guard let q = pt() else { return }; p.addLine(to: q); at = q
            case "H": guard let x = r.number() else { return }; at.x = o.x + x; p.addLine(to: at)
            case "V": guard let y = r.number() else { return }; at.y = o.y + y; p.addLine(to: at)
            case "C": guard let a = pt(), let b = pt(), let q = pt() else { return }; p.addCurve(to: q, control1: a, control2: b); at = q; newBend = b
            case "S":
                guard let b = pt(), let q = pt() else { return }
                p.addCurve(to: q, control1: bend.map { CGPoint(x: 2 * at.x - $0.x, y: 2 * at.y - $0.y) } ?? at, control2: b); at = q; newBend = b
            case "Q": guard let a = pt(), let q = pt() else { return }; p.addQuadCurve(to: q, control: a); at = q; newQuad = a
            case "T":
                guard let q = pt() else { return }
                let a = quad.map { CGPoint(x: 2 * at.x - $0.x, y: 2 * at.y - $0.y) } ?? at
                p.addQuadCurve(to: q, control: a); at = q; newQuad = a
            case "A":
                guard let rx = r.number(), let ry = r.number(), let turn = r.number(), let large = r.flag(), let sweep = r.flag(), let q = pt() else { return }
                arc(p, at, q, abs(rx), abs(ry), turn * .pi / 180, large, sweep); at = q
            case "Z": p.closeSubpath(); at = start; p.move(to: start)
            default: return
            }
            bend = newBend; quad = newQuad
        }
    }
    /// An SVG arc: from two end points to a centre and two angles (SVG 1.1, appendix F.6).
    private static func arc(_ p: CGMutablePath, _ a: CGPoint, _ b: CGPoint, _ rx0: CGFloat, _ ry0: CGFloat, _ phi: CGFloat, _ large: Bool, _ sweep: Bool) {
        guard a != b else { return }
        guard rx0 > 0, ry0 > 0 else { p.addLine(to: b); return }
        let dx = (a.x - b.x) / 2, dy = (a.y - b.y) / 2, x = cos(phi) * dx + sin(phi) * dy, y = -sin(phi) * dx + cos(phi) * dy
        let big = max(1, sqrt(x * x / (rx0 * rx0) + y * y / (ry0 * ry0))), rx = rx0 * big, ry = ry0 * big
        let top = max(0, rx * rx * ry * ry - rx * rx * y * y - ry * ry * x * x), k = (large == sweep ? -1 : 1) * sqrt(top / (rx * rx * y * y + ry * ry * x * x))
        let cx = k * rx * y / ry, cy = -k * ry * x / rx
        let from = atan2((y - cy) / ry, (x - cx) / rx), to = atan2((-y - cy) / ry, (-x - cx) / rx)
        var sweepBy = to - from
        if sweep, sweepBy < 0 { sweepBy += 2 * .pi } else if !sweep, sweepBy > 0 { sweepBy -= 2 * .pi }
        let m = CGAffineTransform(translationX: cos(phi) * cx - sin(phi) * cy + (a.x + b.x) / 2, y: sin(phi) * cx + cos(phi) * cy + (a.y + b.y) / 2).rotated(by: phi).scaledBy(x: rx, y: ry)
        p.addRelativeArc(center: .zero, radius: 1, startAngle: from, delta: sweepBy, transform: m)
    }
}

/// A drawing on the page, in the theme's ink, as sharp as the screen it is on.
struct DrawingView: View {
    let drawing: LineDrawing
    let ink: Color
    /// Draws away from the main thread: for a wall of many.
    var aside = false
    var body: some View {
        Canvas(rendersAsynchronously: aside) { c, size in
            let ink = ink.resolve(in: c.environment).cgColor
            c.withCGContext { drawing.draw(in: $0, CGRect(origin: .zero, size: size), ink: ink) }
        }
        .aspectRatio(drawing.aspect, contentMode: .fit)
        .accessibilityElement().accessibilityAddTraits(.isImage)
    }
}

/// The same drawing filling the whole space it is given, moved and enlarged: drawn again at
/// every step of a zoom, so its lines stay sharp however close you go.
struct ZoomedDrawing: View, Animatable {
    let drawing: LineDrawing
    let ink: Color, label: String
    var zoom: CGFloat, shift: CGSize
    var animatableData: AnimatablePair<CGFloat, CGSize.AnimatableData> {
        get { AnimatablePair(zoom, shift.animatableData) }
        set { zoom = newValue.first; shift.animatableData = newValue.second }
    }
    var body: some View {
        Canvas { c, size in
            let wide = min(size.width, size.height * drawing.aspect) * zoom, high = wide / drawing.aspect
            let at = CGRect(x: (size.width - wide) / 2 + shift.width, y: (size.height - high) / 2 + shift.height, width: wide, height: high)
            let ink = ink.resolve(in: c.environment).cgColor
            c.withCGContext { drawing.draw(in: $0, at, ink: ink) }
        }
        .accessibilityHidden(true)
        // Where the drawing stands, for VoiceOver: not the empty page around it.
        .overlay { Color.clear.aspectRatio(drawing.aspect, contentMode: .fit).accessibilityElement().accessibilityLabel(label).accessibilityAddTraits(.isImage) }
        .contentShape(Rectangle())
    }
}

// ==== LEGO END: 35 Line Drawings (SVG Text, Drawn Live) ====
