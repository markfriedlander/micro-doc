import CoreGraphics
import CoreText
import Foundation
import ImageIO

// ==== LEGO START: 35 Line Drawings (SVG Text to PNG) ====

/// Turns a drawing an AI described in words into the picture a pack carries. It knows the
/// plain shapes the library's own drawings are made of (path, line, polyline, polygon, circle,
/// ellipse, rect, text, g) and nothing that could reach outside: no links, scripts or images.
/// CoreGraphics only, so it also works while the phone is locked.
final class LineDrawing: NSObject, XMLParserDelegate {
    private struct Style {
        var fill = true, stroke = false, width = 1.0, opacity = 1.0, fillOpacity = 1.0, strokeOpacity = 1.0
        var cap = CGLineCap.butt, join = CGLineJoin.miter, dash: [CGFloat] = [], evenOdd = false
        var size = 16.0, anchor = "start", spacing = 0.0, bold = false
    }
    private let ctx: CGContext
    private let scale: CGFloat
    private var styles = [Style()], shapes = 0
    private var words: (text: String, x: CGFloat, y: CGFloat)?
    private var skipping = 0

    /// A transparent PNG, 1200 points wide, black lines; nil when the words aren't a drawing.
    static func png(_ svg: String, width: Int = 1200) -> Data? {
        guard svg.utf8.count < 200_000, let start = svg.range(of: "<svg"), let end = svg.range(of: "</svg>", options: .backwards), start.lowerBound < end.lowerBound else { return nil }
        let text = String(svg[start.lowerBound..<end.upperBound])
        guard !text.contains("<!DOCTYPE"), !text.contains("<!ENTITY"), let head = text.range(of: #"viewBox\s*=\s*["'][^"']+"#, options: .regularExpression) else { return nil }
        let box = numbers(String(text[head].drop { $0 != "\"" && $0 != "'" }))
        guard box.count == 4, box[2] > 0, box[3] > 0, box[3] / box[2] < 3, box[2] / box[3] < 5 else { return nil }
        let k = CGFloat(width) / box[2], high = Int((box[3] * k).rounded())
        guard let c = CGContext(data: nil, width: width, height: high, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.translateBy(x: 0, y: CGFloat(high)); c.scaleBy(x: k, y: -k); c.translateBy(x: -box[0], y: -box[1])
        let me = LineDrawing(c, k), parser = XMLParser(data: Data(text.utf8))
        parser.delegate = me; parser.shouldResolveExternalEntities = false
        guard parser.parse(), me.shapes > 0, let image = c.makeImage() else { return nil }
        let out = NSMutableData()
        guard let d = CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(d, image, nil)
        return CGImageDestinationFinalize(d) ? out as Data : nil
    }
    private init(_ c: CGContext, _ k: CGFloat) { ctx = c; scale = k }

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
        ctx.saveGState()
        if let t = a["transform"] { ctx.concatenate(Self.transform(t)) }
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
        styles.removeLast(); ctx.restoreGState()
    }

    // MARK: Putting it on the page

    private func draw(_ p: CGPath, _ s: Style) {
        guard !p.isEmpty else { return }
        shapes += 1
        if s.fill {
            ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: s.opacity * s.fillOpacity))
            ctx.addPath(p); ctx.fillPath(using: s.evenOdd ? .evenOdd : .winding)
        }
        if s.stroke, s.width > 0 {
            ctx.setStrokeColor(CGColor(red: 0, green: 0, blue: 0, alpha: s.opacity * s.strokeOpacity))
            ctx.setLineWidth(s.width); ctx.setLineCap(s.cap); ctx.setLineJoin(s.join); ctx.setMiterLimit(4)
            ctx.setLineDash(phase: 0, lengths: s.dash)
            ctx.addPath(p); ctx.strokePath()
        }
    }
    private func write(_ w: (text: String, x: CGFloat, y: CGFloat), _ s: Style) {
        let t = w.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !t.isEmpty else { return }
        let font = CTFontCreateWithName((s.bold ? "Menlo-Bold" : "Menlo-Regular") as CFString, s.size, nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: t, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font, NSAttributedString.Key(kCTKernAttributeName as String): s.spacing,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 0, green: 0, blue: 0, alpha: s.opacity * s.fillOpacity)]))
        let wide = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) 
        ctx.saveGState()
        ctx.translateBy(x: w.x - (s.anchor == "middle" ? wide / 2 : s.anchor == "end" ? wide : 0), y: w.y); ctx.scaleBy(x: 1, y: -1)
        ctx.textMatrix = .identity; ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()
        shapes += 1
    }

    // MARK: Numbers, transforms, paths

    private static func numbers(_ s: String) -> [CGFloat] {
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

// ==== LEGO END: 35 Line Drawings (SVG Text to PNG) ====
