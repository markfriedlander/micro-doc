//  SwipeDrawing.swift — the drawings of the first lesson, the same on the phone and on the Watch.

import SwiftUI

// ==== LEGO START: 55 Swipe Drawing (The First Lesson's Pictures) ====

/// The lesson's drawings, in the house line: a page and the one behind it, three pages in
/// a row, two devices and a cloud, a subject and the one below,
/// the Watch with its Crown. Drawn in a 200 by 150 box.
struct SwipeDrawing: View {
    let page: Int
    let ink: Color, paper: Color

    var body: some View {
        Canvas { c, size in
            let k = min(size.width / 200, size.height / 150)
            c.translateBy(x: (size.width - 200 * k) / 2, y: (size.height - 150 * k) / 2)
            c.scaleBy(x: k, y: k)
            switch page {
            case 0:
                sheet(c, 42, 22, 54, 78); dot(c, 69, 42, 9); lines(c, 52, 64, 4, 34)
                sheet(c, 112, 22, 54, 78, dashed: true)
                arrow(c, from: CGPoint(x: 142, y: 113), to: CGPoint(x: 84, y: 113))
                finger(c, 152, 80)
            case 1:
                for i in 0..<3 { sheet(c, 18 + CGFloat(i) * 58, 40, 46, 66) }
                dot(c, 41, 58, 8); lines(c, 26, 78, 3, 28); lines(c, 84, 56, 6, 28)
                stroke(c, Path { $0.move(to: CGPoint(x: 147, y: 73)); $0.addLine(to: CGPoint(x: 167, y: 73)) })
            case 9:      // two devices that agree, by way of a cloud
                for x in [CGFloat(28), 136] {
                    sheet(c, x, 58, 36, 62); lines(c, x + 10, 73, 3, 16)
                    stroke(c, Path { $0.move(to: CGPoint(x: x + 13, y: 107)); $0.addLine(to: CGPoint(x: x + 17, y: 111)); $0.addLine(to: CGPoint(x: x + 25, y: 102)) })
                }
                var cloud = Path()
                cloud.move(to: CGPoint(x: 84, y: 50))
                cloud.addArc(center: CGPoint(x: 84, y: 39), radius: 11, startAngle: .degrees(90), endAngle: .degrees(285), clockwise: false)
                cloud.addArc(center: CGPoint(x: 101, y: 28), radius: 15, startAngle: .degrees(180), endAngle: .degrees(355), clockwise: false)
                cloud.addArc(center: CGPoint(x: 117, y: 39), radius: 11, startAngle: .degrees(270), endAngle: .degrees(90), clockwise: false)
                cloud.closeSubpath(); stroke(c, cloud)
                arrow(c, from: CGPoint(x: 46, y: 48), to: CGPoint(x: 68, y: 35))
                arrow(c, from: CGPoint(x: 133, y: 35), to: CGPoint(x: 154, y: 48))
            case 8:      // the Watch: its Crown moves between subjects
                stroke(c, Path(roundedRect: CGRect(x: 46, y: 14, width: 88, height: 112), cornerRadius: 26))
                stroke(c, Path(roundedRect: CGRect(x: 134, y: 42, width: 9, height: 26), cornerRadius: 3.5))
                for y in [CGFloat(50), 55, 60] { stroke(c, Path { $0.move(to: CGPoint(x: 137, y: y)); $0.addLine(to: CGPoint(x: 143, y: y)) }, 1) }
                sheet(c, 65, 29, 50, 38); dot(c, 90, 48, 9)
                sheet(c, 65, 75, 50, 38, dashed: true)
                arrow(c, from: CGPoint(x: 162, y: 55), to: CGPoint(x: 162, y: 28))
                arrow(c, from: CGPoint(x: 162, y: 55), to: CGPoint(x: 162, y: 82))
            default:
                sheet(c, 48, 10, 66, 50); dot(c, 81, 28, 8); lines(c, 62, 44, 2, 38)
                sheet(c, 48, 70, 66, 50, dashed: true)
                arrow(c, from: CGPoint(x: 146, y: 78), to: CGPoint(x: 146, y: 34))
                finger(c, 146, 78)
            }
        }
    }

    private func stroke(_ c: GraphicsContext, _ path: Path, _ w: CGFloat = 1.5, dash: [CGFloat] = []) {
        c.stroke(path, with: .color(ink), style: StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round, dash: dash))
    }
    private func sheet(_ c: GraphicsContext, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, dashed: Bool = false) {
        stroke(c, Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: 5), dash: dashed ? [3, 4] : [])
    }
    private func dot(_ c: GraphicsContext, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
        stroke(c, Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)))
    }
    private func lines(_ c: GraphicsContext, _ x: CGFloat, _ y: CGFloat, _ n: Int, _ w: CGFloat) {
        for i in 0..<n {
            let at = y + CGFloat(i) * 8
            stroke(c, Path { $0.move(to: CGPoint(x: x, y: at)); $0.addLine(to: CGPoint(x: x + (i < n - 1 ? w : w * 0.6), y: at)) }, 1)
        }
    }
    private func arrow(_ c: GraphicsContext, from a: CGPoint, to b: CGPoint) {
        let l = hypot(b.x - a.x, b.y - a.y), u = CGPoint(x: (b.x - a.x) / l, y: (b.y - a.y) / l)
        stroke(c, Path {
            $0.move(to: a); $0.addLine(to: b)
            for side in [CGFloat(1), -1] {
                $0.move(to: CGPoint(x: b.x - 8 * u.x - side * 7 * u.y, y: b.y - 8 * u.y + side * 7 * u.x)); $0.addLine(to: b)
            }
        })
    }
    /// A fingertip pointing up, its top at (x, y).
    private func finger(_ c: GraphicsContext, _ x: CGFloat, _ y: CGFloat) {
        var body = Path()
        body.move(to: CGPoint(x: x - 9, y: y + 46)); body.addLine(to: CGPoint(x: x - 9, y: y + 9))
        body.addArc(center: CGPoint(x: x, y: y + 9), radius: 9, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        body.addLine(to: CGPoint(x: x + 9, y: y + 46))
        c.fill(body, with: .color(paper)); stroke(c, body)
        var nail = Path()
        nail.move(to: CGPoint(x: x - 5, y: y + 14)); nail.addLine(to: CGPoint(x: x - 5, y: y + 9))
        nail.addArc(center: CGPoint(x: x, y: y + 9), radius: 5, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        nail.addLine(to: CGPoint(x: x + 5, y: y + 14)); nail.closeSubpath()
        stroke(c, nail, 1)
        stroke(c, Path { $0.move(to: CGPoint(x: x - 5, y: y + 30)); $0.addLine(to: CGPoint(x: x + 5, y: y + 30)) }, 0.8)
    }
}

// ==== LEGO END: 55 Swipe Drawing (The First Lesson's Pictures) ====
