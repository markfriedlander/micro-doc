//  TextSize.swift — how large the words are: the device's own text size, and the steps
//  the reader has added or taken away in My Canon (Mark, 2027-01-01). The middle of the
//  slider is the device's size, so changing that in Settings still changes MicroDoc.
//  Kept on this device only; it never goes to iCloud.

import SwiftUI

// ==== LEGO START: 46 Text Size (Steps From the Device's Own, Slider) ====

@Observable @MainActor
final class TextSize {
    static let shared = TextSize()
    /// What the device is set to. ReaderView keeps it up to date.
    var device: DynamicTypeSize = DynamicTypeSize(UIApplication.shared.preferredContentSizeCategory) ?? .large
    /// The room the cards have: with an iPad's room their words already stand larger (PageMetrics.readingSize).
    var room: PageMetrics.Room = .phone
    /// As chosen; `steps` is what of it this device can show.
    private var chosen = UserDefaults.standard.integer(forKey: "textSteps")
    /// A fixed size for tests. It wins over everything.
    var fixed: DynamicTypeSize?

    private static let all = Array(DynamicTypeSize.allCases)
    private static func at(_ t: DynamicTypeSize) -> Int { all.firstIndex(of: t) ?? 3 }
    private static func moved(_ t: DynamicTypeSize, _ n: Int) -> DynamicTypeSize { all[min(max(at(t) + n, 0), all.count - 1)] }

    /// A few steps smaller; larger up to where the cards reach Apple's largest size.
    var range: ClosedRange<Int> { -min(3, Self.at(device))...(Self.all.count - 1 - Self.at(PageMetrics.readingSize(device, room))) }
    var steps: Int {
        get { min(max(chosen, range.lowerBound), range.upperBound) }
        set { chosen = newValue; UserDefaults.standard.set(newValue, forKey: "textSteps") }
    }
    /// Everything but the cards: My Canon, the Guide, Sources.
    var size: DynamicTypeSize { fixed ?? Self.moved(device, steps) }
    /// The cards.
    func reading(_ steps: Int? = nil) -> DynamicTypeSize {
        fixed.map { PageMetrics.readingSize($0, room) } ?? Self.moved(PageMetrics.readingSize(device, room), steps ?? self.steps)
    }

    /// "Same as this iPhone", "2 steps larger".
    static func words(_ n: Int) -> String {
        n == 0 ? "Same as this \(Device.name)" : "\(abs(n)) \(abs(n) == 1 ? "step" : "steps") \(n < 0 ? "smaller" : "larger")"
    }
}

/// Every page that isn't a card: ReaderView's root and each page that opens over it.
struct AppTextSize: ViewModifier {
    func body(content: Content) -> some View { content.dynamicTypeSize(TextSize.shared.size) }
}

/// The slider, under words in the size the cards would have. While the finger is down only those
/// words change; the rest follows when it lifts, or the page would move away under the finger.
struct TextSizeSlider: View {
    @Environment(\.palette) private var p
    /// Where the finger has the slider. Not moved to the nearest step until it lifts: that ate part of the movement.
    @State private var finger: Double?
    private var text: TextSize { .shared }
    private var steps: Int { finger.map(step) ?? text.steps }

    /// The middle is always the device's size, with fewer steps below it than above.
    /// With no steps on one side, the slider ends there.
    private var ends: ClosedRange<Double> { (text.range.lowerBound < 0 ? -1 : 0)...(text.range.upperBound > 0 ? 1 : 0) }
    private func place(_ n: Int) -> Double { Double(n) / Double(max(1, n < 0 ? -text.range.lowerBound : text.range.upperBound)) }
    private func step(_ x: Double) -> Int { Int((x * Double(x < 0 ? -text.range.lowerBound : text.range.upperBound)).rounded()) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Be well read.")
                .font(Typeface.body).foregroundStyle(p.body)
                .lineLimit(1).minimumScaleFactor(0.7)
                .dynamicTypeSize(text.reading(steps))
                .frame(height: 72)                      // room for the largest, so the slider stays put
                .accessibilityHidden(true)
            HStack(spacing: 14) {
                Text("A").font(.system(size: 15))
                Slider(value: Binding(get: { finger ?? place(text.steps) }, set: { finger = $0 }), in: ends) { editing in
                    if !editing, let x = finger { text.steps = step(x); finger = nil }
                }
                .tint(p.secondary)
                Text("A").font(.system(size: 27))
            }
            .foregroundStyle(p.secondary)
            .frame(minHeight: 44)
            // The row, not the slider in it: that one says "0.75" whatever it is given.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Text size")
            .accessibilityValue(TextSize.words(steps))
            .accessibilityAdjustableAction { way in
                let n = steps + (way == .increment ? 1 : -1)
                if text.range.contains(n) { text.steps = n }
            }
            .sensoryFeedback(.selection, trigger: steps)
            Text(TextSize.words(steps)).font(Typeface.body).foregroundStyle(p.body).accessibilityHidden(true)
            Text("The middle is the size this \(Device.name) is set to. Sliding changes only MicroDoc.").smallNote(p)
        }
    }
}
// ==== LEGO END: 46 Text Size (Steps From the Device's Own, Slider) ====
