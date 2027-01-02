//  WatchWelcome.swift — the first time, three small pages teach the moves by having you make them.
//  The phone's lesson (Welcome.swift), in fewer words.

import SwiftUI
import WatchKit

// ==== LEGO START: 56 Watch Welcome (The First Lesson, Once) ====

struct WatchWelcome: View {
    /// What comes up from below at the end: the first subject's own first page, so nothing jumps when this is gone.
    let first: WatchCard?, safe: EdgeInsets
    private let library = WatchLibrary.shared
    @State private var across: Int?
    @State private var down: Int?
    @Environment(\.palette) private var p
    private static let count = 3
    private var page: Int { across ?? 0 }

    var body: some View {
        let screen = WKInterfaceDevice.current().screenBounds.size
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                pager(screen).id(0)
                // Upward leads on only from the last page, once the sideways swipe has been met: as on the phone.
                if page == Self.count - 1, let first {
                    WatchPageView(card: first, page: WatchPage(id: 0, kind: .cover), count: nil, room: room(screen), safe: safe)
                        .frame(width: screen.width, height: screen.height, alignment: .top).id(1)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollIndicators(.hidden)
        .scrollPosition(id: $down)
        .ignoresSafeArea()
        .background(.black)
        .task(id: down) {
            guard down == 1 else { return }
            try? await Task.sleep(for: .milliseconds(600))           // until the page has come to rest
            if !Task.isCancelled { library.welcomed() }
        }
        .accessibilityAction(named: "Start reading") { library.welcomed() }
    }

    private func room(_ screen: CGSize) -> CGSize {
        CGSize(width: screen.width - 2 * WatchPages.side, height: screen.height - WatchPages.top(safe) - WatchPages.bottom)
    }

    private func pager(_ screen: CGSize) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                ForEach(0..<Self.count, id: \.self) { n in
                    ZStack(alignment: .topLeading) {
                        Text("\(n + 1) / \(Self.count)").font(.system(size: 11)).monospacedDigit().foregroundStyle(p.secondary)
                            .frame(height: safe.top, alignment: .center).padding(.leading, 24)
                            .accessibilityLabel("Page \(n + 1) of \(Self.count)")
                        ViewThatFits(in: .vertical) {
                            lesson(n, drawn: true)
                            lesson(n, drawn: true, smaller: 2)
                            lesson(n, drawn: false)
                            ScrollView { lesson(n, drawn: false).padding(.bottom, WatchPages.bottom) }
                        }
                        // Each page holds the Crown itself: from outside the strips, they took it first (Mark's Watch, 2027-01-01).
                        .modifier(Crown(onScreen: n == page) { way in if way > 0, n == Self.count - 1 { withAnimation { down = 1 } } })
                        .frame(width: room(screen).width, height: room(screen).height)
                        .padding(.top, WatchPages.top(safe)).padding(.horizontal, WatchPages.side)
                    }
                    .frame(width: screen.width, height: screen.height, alignment: .top)
                    .accessibilityHidden(n != page)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollIndicators(.hidden)
        .scrollPosition(id: $across)
    }

    /// The drawing takes the room the words leave it (Mark's letters are large and bold), and gives way only when that is next to none.
    private func lesson(_ n: Int, drawn: Bool, smaller: CGFloat = 0) -> some View {
        let letters = WatchPages.font(.words, italic: false)
        return VStack(alignment: .leading, spacing: 8) {
            if drawn {
                SwipeDrawing(page: n == 2 ? 8 : n, ink: p.headline, paper: .black)
                    .frame(maxWidth: .infinity).frame(minHeight: 40, idealHeight: 40, maxHeight: 104).accessibilityHidden(true)
            }
            Text(["There\u{2019}s a story behind every picture. Swipe left.",
                  "Swipe right to go back. Swipe left once more.",
                  "Turn the Crown, or swipe up, for the next subject."][n])
                .font(Font(letters.withSize(letters.pointSize - smaller))).lineSpacing(1.5).foregroundStyle(p.headline)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// ==== LEGO END: 56 Watch Welcome (The First Lesson, Once) ====
