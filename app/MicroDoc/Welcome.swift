//  Welcome.swift — the first card is the lesson. On a new phone the reader opens on one
//  card that teaches the two swipes by having you make them; then it is gone for good.

import SwiftUI

// ==== LEGO START: 39 Welcome (The First Card, Once) ====

/// Whether the lesson is still to come. Anyone who has read anything already knows.
enum Welcome {
    /// The two swipes, the question about iCloud (not in a build without it), and on to the first subject.
    @MainActor static let pages = CloudCopy.isOffered ? 4 : 3
    @MainActor static func isCloud(_ n: Int) -> Bool { CloudCopy.isOffered && n == 2 }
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
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.legibilityWeight) private var legibility
    @Environment(\.fold) private var fold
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
        let m = PageMetrics.of(size, safeArea, type, legibility, fold: fold)
        if m.isWide {
            SeeAndRead(metrics: m) { drawing(n).frame(maxHeight: 260) } read: { says(n, m) }
        } else {
            VStack(alignment: .leading, spacing: PageMetrics.gap) {
                if n > 0 || m.room > .phone { Spacer(minLength: PageMetrics.gap) }
                drawing(n).frame(height: size.height * 0.27).padding(.top, PageMetrics.gap)
                says(n, m)
                Spacer(minLength: PageMetrics.gap)
                if n > 0 { Spacer(minLength: PageMetrics.gap) }
            }
            .frame(maxWidth: m.columnWidth, alignment: .leading).frame(maxWidth: .infinity)
        }
    }

    private func drawing(_ n: Int) -> some View {
        SwipeDrawing(page: Welcome.isCloud(n) ? 9 : n, ink: p.headline, paper: p.background)
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
    }

    /// A Mac always has a keyboard, so there the keys are named beside the swipes (Mark, 2027-01-01).
    private func key(_ way: String) -> String { Device.isMac ? ", or press the \(way) arrow key" : "" }

    @ViewBuilder private func says(_ n: Int, _ m: PageMetrics) -> some View {
        switch n {
        case 0:
            Text("There\u{2019}s a story behind every cover.")
                .font(m.headlineFont).foregroundStyle(p.headline).lineSpacing(1)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader).modifier(ReaderActions(model: model))
            words("Each subject opens on one page, like this one. If you\u{2019}re curious, swipe left\(key("right")).")
        case 1:
            words("One idea to a page, for as long as you like. Swipe right\(key("left"))\(Device.isMac ? "," : "") to go back.")
            words("Swipe left once more.")
        case 2 where Welcome.isCloud(n):
            Text("Reading on more than one device?")
                .font(m.closingFont).foregroundStyle(p.headline).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader).modifier(ReaderActions(model: model))
            words("MicroDoc can keep your reading history, and packs you add, in your own iCloud. Then a second device, or a new one, knows what you\u{2019}ve read.")
            CloudSwitch()
            let cloud = CloudCopy.shared
            if cloud.isOn, !cloud.signedIn || cloud.full { words(CloudWords.status(cloud), p.secondary) }
            words(cloud.isOn ? "Swipe left to go on. You can change it any time in My Canon." : "Or swipe left to leave it off. You can change it any time in My Canon.", p.secondary)
        default:
            Text("Now swipe up.\nThat\u{2019}s the next subject.")
                .font(m.closingFont).foregroundStyle(p.body).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader).modifier(ReaderActions(model: model))
            if Device.isMac { words("Or press the down arrow key.") }
            words("Tap MicroDoc, below, for everything else. You\u{2019}ll find this again in the Guide.", p.secondary)
        }
    }

    private func words(_ s: String, _ ink: Color? = nil) -> some View {
        Text(s).font(Typeface.body).foregroundStyle(ink ?? p.body)
            .lineSpacing(PageMetrics.bodyLineSpacing)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityHint("With VoiceOver, swipe up or down with one finger to choose Next page or Next subject.")
            .modifier(ReaderActions(model: model))
    }
}

// ==== LEGO END: 39 Welcome (The First Card, Once) ====
