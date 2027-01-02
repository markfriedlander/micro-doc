//  Theme.swift — the approved palette (DESIGN_SYSTEM.md) and type.

import SwiftUI

// ==== LEGO START: 6 Theme (Paper / Dark Palette, Type) ====

// The palette and the type are in Shared/Palette.swift: the widget and a pack's preview use them too.

/// Accessibility helpers shared by every view (2026-12-17 pass against Apple's
/// Accessibility Nutrition Label criteria; see docs/ACCESSIBILITY_CHECKLIST.md).
extension View {
    /// A small text button keeps its look but gets a finger-sized hit area
    /// (about 44 × 44 pt) without changing the page's layout.
    func hitTarget(minWidth: CGFloat = 44, minHeight: CGFloat = 44) -> some View {
        modifier(HitTarget(minWidth: minWidth, minHeight: minHeight))
    }
}

private struct HitTarget: ViewModifier {
    let minWidth, minHeight: CGFloat
    @State private var size = CGSize.zero
    func body(content: Content) -> some View {
        let dx = max(0, (minWidth - size.width) / 2), dy = max(0, (minHeight - size.height) / 2)
        content
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .padding(.horizontal, dx).padding(.vertical, dy)
            .contentShape(Rectangle())
            .padding(.horizontal, -dx).padding(.vertical, -dy)
    }
}

/// A words-only button whose whole 44 pt box answers a finger (`wide`: the whole row). The size must be inside the
/// button: a frame or shape put around a finished button only looks bigger (2026-12-31: "Add a key" answered on its
/// words alone, though its line runs across the page).
struct RoomyButton: ButtonStyle {
    var wide = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(minWidth: 44, maxWidth: wide ? .infinity : nil, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
            .opacity(!enabled ? 0.35 : configuration.isPressed ? 0.5 : 1)
    }
}

/// A few choices side by side. Apple's segments never grow with the text, so at the accessibility sizes it is a menu.
struct Segments: ViewModifier {
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.palette) private var p
    func body(content: Content) -> some View {
        if type.isAccessibilitySize { content.pickerStyle(.menu).tint(p.headline).font(Typeface.body).padding(.leading, -12) }
        else { content.pickerStyle(.segmented) }
    }
}

extension Text {
    /// "Words ›": the sign shows there's a page behind; VoiceOver hears the words only.
    static func onward(_ words: String = "") -> some View {
        Text(words.isEmpty ? "›" : words + " ›").accessibilityLabel(words).accessibilityHidden(words.isEmpty)
    }
}

/// Tells VoiceOver, once, about something a sighted person sees happen ("Copied",
/// "Coming up next"). The one place the app announces anything (Studio standard, rule 10).
enum Announce {
    static func say(_ text: String) {
        AccessibilityNotification.Announcement(text).post()
    }
}

/// Mark one subject read or unread: press and hold (a menu), or, for VoiceOver and
/// Voice Control, the named action. Used on the headline and on every list row.
struct ReadMark: ViewModifier {
    let model: AppModel
    let id: String
    func body(content: Content) -> some View {
        let isRead = model.reading.read[id] != nil
        let title = isRead ? "Mark as unread" : "Mark as read"
        content
            .contextMenu { Button(title) { toggle(isRead) } }
            .accessibilityAction(named: title) { toggle(isRead) }
    }
    private func toggle(_ isRead: Bool) {
        model.setRead([id], !isRead)
        Announce.say(isRead ? "Marked as unread" : "Marked as read")
    }
}

/// Animations that respect Reduce Motion: with it on, changes happen at once
/// (or as a plain fade where the change needs one to be understood).
enum Motion {
    static var reduced: Bool { UIAccessibility.isReduceMotionEnabled }
    static func animate<R>(_ animation: Animation? = .default, _ body: () throws -> R) rethrows -> R {
        try withAnimation(reduced ? nil : animation, body)
    }
    /// A fade is acceptable under Reduce Motion (Apple: replace motion with a dissolve).
    static func fade<R>(_ duration: Double = 0.3, _ body: () throws -> R) rethrows -> R {
        try withAnimation(.easeInOut(duration: reduced ? 0.2 : duration), body)
    }
}

/// The cards' inline markdown: *italics* for titles and [links](MD000123) to other
/// subjects. Parsed here, once, for the reader, the page plan and the Guide.
enum InlineMarkdown {
    static func attributed(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(s)
    }
    /// Links to subjects you have are underlined in the text colour; a link to a
    /// subject you don't have is dropped (the words stay).
    static func attributed(_ s: String, palette p: Palette, known: Set<String>) -> AttributedString {
        var a = attributed(s)
        for run in a.runs {
            guard let url = run.link else { continue }
            if known.contains(url.absoluteString) {
                a[run.range].underlineStyle = .single
                a[run.range].foregroundColor = p.body
            } else {
                a[run.range].link = nil
            }
        }
        return a
    }
    /// The words alone (the headline and the turn are drawn without markup).
    static func plain(_ s: String) -> String { String(attributed(s).characters) }
}

/// The title of a page and the two small grey styles, defined once.
extension View {
    /// A page's title. A heading, so VoiceOver can jump to it.
    func pageTitle(_ p: Palette) -> some View {
        font(Typeface.endTitle).foregroundStyle(p.headline).accessibilityAddTraits(.isHeader)
    }
    /// Small grey capitals: page bars, kickers, section labels. Callers write the text
    /// in capitals themselves, so VoiceOver can be given the ordinary word.
    func smallCaps(_ p: Palette, tracking: CGFloat = Typeface.labelTracking) -> some View {
        font(Typeface.label).tracking(tracking).foregroundStyle(p.secondary)
    }
    /// Small grey notes: explanations under a setting, credits, footnotes.
    func smallNote(_ p: Palette) -> some View {
        font(Typeface.label).foregroundStyle(p.secondary)
            .fixedSize(horizontal: false, vertical: true)      // or in two columns a long one is cut to a line (seen on the Mac)
    }
    /// A full-width hairline under a row.
    func underline(_ p: Palette) -> some View {
        overlay(alignment: .bottom) { Rectangle().fill(p.hairline).frame(height: 1) }
    }
}

/// Every full-screen page (a subject's pages, "What do you remember?", the end of the
/// library) has the same frame: a bar on top, the page's own middle, then a hairline
/// and a bar at the bottom, with the same margins. Built here, once.
struct PageFrame<Header: View, Middle: View, Footer: View>: View {
    let safeArea: EdgeInsets
    @ViewBuilder let header: Header
    @ViewBuilder let middle: Middle
    @ViewBuilder let footer: Footer
    @Environment(\.palette) private var p

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.smallCaps(p)
            middle
            VStack(spacing: PageMetrics.footerGap) {
                Rectangle().fill(p.hairline).frame(height: 1)
                footer.smallCaps(p)
            }
        }
        .padding(.leading, safeArea.leading + PageMetrics.hPad)
        .padding(.trailing, safeArea.trailing + PageMetrics.hPad)
        .padding(.top, safeArea.top + PageMetrics.topPad)
        .padding(.bottom, safeArea.bottom + PageMetrics.bottomPad)
    }
}

extension View {
    /// The words of a pop-up page: on a wide screen a column in the middle, no wider than is comfortable to read.
    func pageColumn(_ widest: CGFloat = 640) -> some View {
        frame(maxWidth: widest, alignment: .leading).frame(maxWidth: .infinity)
    }

    /// Words fade out as they slide under the top row, instead of being cut off at a line (owner, 2027-01-01).
    /// The fade ends 8 points under the row and starts `reach` above its lower edge: the page's first words begin below it.
    /// Our own, not Apple's scroll edge effect: that one starts with iOS 26, and this looks the same on iOS 18.
    @ViewBuilder
    func softTop(_ p: Palette, reach: CGFloat = 24) -> some View {
        let faded = overlay {
            GeometryReader { g in
                let bar = g.safeAreaInsets.top, height = bar + 8
                LinearGradient(stops: [.init(color: p.background, location: 0),
                                       .init(color: p.background, location: max(0, bar - reach) / height),
                                       .init(color: p.background.opacity(0), location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: height).offset(y: -bar)
            }
            .allowsHitTesting(false).accessibilityHidden(true)
        }
        .toolbarBackground(.hidden, for: .navigationBar)
        if #available(iOS 26, *) { faded.scrollEdgeEffectHidden(true, for: .top) } else { faded }
    }

    /// A pop-up page. On a Mac a sheet is a card of fixed size that ignores the window; a cover
    /// fills it and follows when it is resized (found in Hal, 2026-08-05). Which of the two never
    /// changes while MicroDoc runs. On an iPad a page-sized sheet, not the small card.
    @ViewBuilder func popUp<C: View>(isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil, @ViewBuilder content: @escaping () -> C) -> some View {
        if Device.isMac { fullScreenCover(isPresented: isPresented, onDismiss: onDismiss) { content().modifier(AppTextSize()) } }
        else { sheet(isPresented: isPresented, onDismiss: onDismiss) { content().modifier(AppTextSize()).presentationSizing(.page) } }
    }
    @ViewBuilder func popUp<I: Identifiable, C: View>(item: Binding<I?>, onDismiss: (() -> Void)? = nil, @ViewBuilder content: @escaping (I) -> C) -> some View {
        if Device.isMac { fullScreenCover(item: item, onDismiss: onDismiss) { content($0).modifier(AppTextSize()) } }
        else { sheet(item: item, onDismiss: onDismiss) { content($0).modifier(AppTextSize()).presentationSizing(.page) } }
    }
}

extension GeometryProxy {
    /// The safe area (on an iPhone Duo the camera and the clock take more of one side), and on an
    /// iPad or a large window wider margins, clear of the window's own buttons at the top.
    var pageInsets: EdgeInsets {
        var s = safeAreaInsets
        guard PageMetrics.room(size) == .large else { return s }
        if #available(iOS 26, *) { s.top = max(s.top, containerCornerInsets.topLeading.height - PageMetrics.topPad) }
        s.leading += 32; s.trailing += 32
        return s
    }
}

/// A one-line bar (label left, label right) that follows the app's one rule at every
/// text size: one line if it fits, otherwise the items stack and each may wrap. For
/// screens that aren't paginated; reader pages make the same choice via Paginator.bars.
struct FitBar<Leading: View, Trailing: View>: View {
    @ViewBuilder let leading: Leading
    @ViewBuilder let trailing: Trailing
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) { leading; Spacer(minLength: 12); trailing }.lineLimit(1)
            VStack(alignment: .leading, spacing: 4) { leading; trailing }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// ==== LEGO END: 6 Theme (Paper / Dark Palette, Type) ====
