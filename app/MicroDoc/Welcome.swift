//  Welcome.swift — the first card is the lesson. On a new phone the reader opens on one
//  card that teaches the two swipes by having you make them; then it is gone for good.

import SwiftUI

// ==== LEGO START: 39 Welcome (The First Card, Once) ====

/// Whether the lesson is still to come. Anyone who has read anything already knows.
enum Welcome {
    static let pages = 3
    private static let key = "welcome.done"
    static var done: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
    static func isDue(_ r: ReadingState) -> Bool {
        !done && r.lastCardID == nil && r.read.isEmpty && (r.seen ?? [:]).isEmpty
    }
}

/// Lays the lesson over the reader. As you swipe it away, the first subject rises from
/// below, exactly as every next subject does.
struct WelcomeOver: ViewModifier {
    let safeArea: EdgeInsets
    @Environment(AppModel.self) private var model
    @State private var lift: CGFloat = 0

    func body(content: Content) -> some View {
        GeometryReader { geo in
            content
                .offset(y: model.welcomePage == nil ? 0 : max(0, geo.size.height - lift))
                .accessibilityHidden(model.welcomePage != nil)
            if model.welcomePage != nil {
                WelcomeCard(safeArea: safeArea, size: geo.size, lift: $lift)
                    .transition(.move(edge: .top))
            }
        }
        .ignoresSafeArea()
    }
}

private struct WelcomeCard: View {
    let safeArea: EdgeInsets
    let size: CGSize
    @Binding var lift: CGFloat
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var p
    @State private var across: Int?
    @State private var acrossIdle = true
    @State private var down: Int?

    var body: some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 0) {
                pager.frame(width: size.width, height: size.height).id(0)
                // Upward leads on only from the last page, once both swipes have been met.
                // Until then the card gives a little and comes back.
                if model.welcomePage == Welcome.pages - 1 {
                    Color.clear.frame(width: size.width, height: size.height).id(1)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.always)
        .scrollPosition(id: $down)
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, y in lift = y }
        .onScrollPhaseChange { _, phase in
            if phase == .idle, down == 1 { model.endWelcome() }
        }
    }

    private var pager: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(0..<Welcome.pages, id: \.self) { n in
                    page(n).frame(width: size.width, height: size.height)
                        .accessibilityElement(children: .contain)
                        .accessibilityHidden(n != model.welcomePage)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollIndicators(.hidden)
        .scrollPosition(id: $across)
        .onScrollPhaseChange { _, phase in
            acrossIdle = phase == .idle
            if acrossIdle { settle(across) }
        }
        .onChange(of: across) { _, n in if acrossIdle { settle(n) } }
        .onChange(of: model.welcomePage) { _, n in if let n, (across ?? 0) != n { across = n } }
        .background(p.background)
    }

    private func settle(_ n: Int?) {
        if let n, model.welcomePage != nil, n != model.welcomePage { model.welcomePage = n }
    }

    private func page(_ n: Int) -> some View {
        PageFrame(safeArea: safeArea) {
            FitBar { Text("WELCOME") } trailing: { Text("\(n + 1) / \(Welcome.pages)").accessibilityLabel("Page \(n + 1) of \(Welcome.pages)") }
                .frame(minHeight: PageMetrics.headerMin)
        } middle: {
            ViewThatFits(in: .vertical) {
                lesson(n)
                ScrollView { lesson(n).padding(.bottom, PageMetrics.gap) }.scrollBounceBehavior(.basedOnSize)
            }
        } footer: {
            FitBar {
                Button("MICRODOC") { model.browse = .canon }.hitTarget()
                    .accessibilityLabel("MicroDoc, My Canon").accessibilityInputLabels(["MicroDoc", "My Canon"])
            } trailing: {
                Button("GUIDE") { model.browse = .guide }.hitTarget().accessibilityLabel("Guide")
            }
            .buttonStyle(.plain)
            .frame(minHeight: PageMetrics.footerMin)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder private func lesson(_ n: Int) -> some View {
        VStack(alignment: .leading, spacing: PageMetrics.gap) {
            if n > 0 { Spacer(minLength: PageMetrics.gap) }
            SwipeDrawing(page: n, ink: p.headline, paper: p.background)
                .frame(maxWidth: .infinity)
                .frame(height: size.height * 0.27)
                .padding(.top, PageMetrics.gap)
                .accessibilityHidden(true)
            switch n {
            case 0:
                Text("There\u{2019}s a story behind every cover.")
                    .font(Typeface.headline).foregroundStyle(p.headline).lineSpacing(1)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader).modifier(ReaderActions(model: model))
                words("Each subject opens on one page, like this one. If you\u{2019}re curious, swipe left.")
            case 1:
                words("One idea to a page, for as long as you like. Swipe right to go back.")
                words("Swipe left once more.")
            default:
                Text("Now swipe up.\nThat\u{2019}s the next subject.")
                    .font(Typeface.closingAlone).foregroundStyle(p.body).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader).modifier(ReaderActions(model: model))
                words("Tap MicroDoc, below, for everything else. You\u{2019}ll find this again in the Guide.", p.secondary)
            }
            Spacer(minLength: PageMetrics.gap)
            if n > 0 { Spacer(minLength: PageMetrics.gap) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func words(_ s: String, _ ink: Color? = nil) -> some View {
        Text(s).font(Typeface.body).foregroundStyle(ink ?? p.body)
            .lineSpacing(PageMetrics.bodyLineSpacing)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityHint("With VoiceOver, swipe up or down with one finger to choose Next page or Next subject.")
            .modifier(ReaderActions(model: model))
    }
}

/// The lesson's three drawings, in the house line: a page and the one behind it, three
/// pages in a row, a subject and the one below. Drawn in a 200 by 150 box.
private struct SwipeDrawing: View {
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

// ==== LEGO END: 39 Welcome (The First Card, Once) ====
