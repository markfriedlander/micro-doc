//  PictureWidget.swift — one drawing at a time from a subject you haven't read; tap to open it.

import AppIntents
import SwiftUI
import WidgetKit

// ==== LEGO START: 26 Picture Widget (Settings, Timeline, View) ====

enum PictureRhythm: Int, AppEnum {
    case quarterHour = 900, halfHour = 1800, hour = 3600, threeHours = 10800, day = 86400
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "How often" }
    static var caseDisplayRepresentations: [PictureRhythm: DisplayRepresentation] {
        [.quarterHour: "15 minutes", .halfHour: "Half hour", .hour: "Hour", .threeHours: "3 hours", .day: "Day"]
    }
}

struct PictureSettings: WidgetConfigurationIntent {
    static var title: LocalizedStringResource { "Picture" }
    static var description: IntentDescription { "A drawing from a subject you haven't read." }
    @Parameter(title: "New picture every", default: .hour) var rhythm: PictureRhythm
    @Parameter(title: "Headline (wide size)", default: false) var showsHeadline: Bool
}

struct PictureEntry: TimelineEntry {
    let date: Date
    let picture: WidgetPicture?
    let showsHeadline: Bool
}

struct PictureProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> PictureEntry { PictureEntry(date: .now, picture: nil, showsHeadline: false) }

    func snapshot(for settings: PictureSettings, in context: Context) async -> PictureEntry {
        entry(slot: slot(.now, settings), settings, context, WidgetShelf.load())
    }

    func timeline(for settings: PictureSettings, in context: Context) async -> Timeline<PictureEntry> {
        let shelf = WidgetShelf.load(), first = slot(.now, settings)
        return Timeline(entries: (first..<first + 12).map { entry(slot: $0, settings, context, shelf) }, policy: .atEnd)
    }

    /// Time is cut into slots of the chosen length, counted in local time so a daily
    /// picture changes at midnight.
    private func slot(_ date: Date, _ s: PictureSettings) -> Int {
        (Int(date.timeIntervalSince1970) + TimeZone.current.secondsFromGMT(for: date)) / s.rhythm.rawValue
    }

    private func entry(slot: Int, _ s: PictureSettings, _ context: Context, _ shelf: [WidgetPicture]) -> PictureEntry {
        let start = Date(timeIntervalSince1970: TimeInterval(slot * s.rhythm.rawValue - TimeZone.current.secondsFromGMT()))
        // Each picture draws a number for this slot; the highest is shown. So a picture
        // stays put when others come and go on the shelf.
        let pick = shelf.max { lot($0.id, slot, context) < lot($1.id, slot, context) }
        return PictureEntry(date: start, picture: pick, showsHeadline: s.showsHeadline)
    }

    private func lot(_ id: String, _ slot: Int, _ context: Context) -> UInt64 {
        var h: UInt64 = 0xcbf29ce484222325   // FNV-1a, then mixed: the same on every run, unlike Hasher
        for b in "\(slot)|\(context.family.rawValue)|\(id)".utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        h = (h ^ (h >> 33)) &* 0xff51afd7ed558ccd
        return h ^ (h >> 33)
    }
}

struct PictureView: View {
    let entry: PictureEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let p = Palette.of(scheme, contrast)
        Group {
            if let picture = entry.picture, let art = WidgetShelf.art(picture) {
                HStack(spacing: 12) {
                    Group {
                        switch art {
                        case .drawing(let d): DrawingView(drawing: d, ink: p.headline)
                        case .picture(let i): Image(uiImage: i).renderingMode(.template).resizable().scaledToFit().foregroundStyle(p.headline)
                        }
                    }
                        .accessibilityLabel(picture.description ?? picture.headline)
                    if family == .systemMedium && entry.showsHeadline {
                        Text(picture.headline).font(.custom("Georgia", size: 18, relativeTo: .headline))
                            .foregroundStyle(p.headline).minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(8)
                .widgetURL(WidgetShelf.link(to: picture.id))
            } else {
                Text("Open MicroDoc once, and pictures will appear here.")
                    .font(.custom("Georgia-Italic", size: 15, relativeTo: .callout))
                    .foregroundStyle(p.secondary).multilineTextAlignment(.center).padding(14)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .containerBackground(p.background, for: .widget)
    }
}

@main
struct PictureWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetShelf.widgetKind, intent: PictureSettings.self, provider: PictureProvider()) {
            PictureView(entry: $0)
        }
        .configurationDisplayName("Picture")
        .description("A drawing from a subject you haven't read. Tap it to find out.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

// ==== LEGO END: 26 Picture Widget (Settings, Timeline, View) ====
