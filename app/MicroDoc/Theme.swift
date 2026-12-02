//  Theme.swift — the approved palette (DESIGN_SYSTEM.md) and type.

import SwiftUI

// ==== LEGO START: 6 Theme (Paper / Dark Palette, Type) ====

struct Palette {
    let background, headline, body, secondary, hairline: Color

    static let paper = Palette(background: Color(hex: 0xEEECE1), headline: Color(hex: 0x222222),
                               body: Color(hex: 0x222222), secondary: Color(hex: 0x64645E),
                               hairline: Color(hex: 0xAAA89E))
    static let dark = Palette(background: Color(hex: 0x121212), headline: Color(hex: 0xEFEDE5),
                              body: Color(hex: 0xD4D2CA), secondary: Color(hex: 0xA5A39D),
                              hairline: Color(hex: 0x444444))

    static func of(_ scheme: ColorScheme) -> Palette { scheme == .dark ? .dark : .paper }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: 1)
    }
}

enum Typeface {
    // Editorial serif display (Georgia, as in the approved proof) + system text body.
    // All sizes scale with Dynamic Type via relativeTo:.
    static let headline = Font.custom("Georgia-Bold", size: 31, relativeTo: .largeTitle)
    static let closing  = Font.custom("Georgia-Italic", size: 16, relativeTo: .callout)
    static let body     = Font.system(.body)        // 17 pt at the default size; scales
    static let label    = Font.system(.caption2)    // 11 pt at the default size; scales
    static let endTitle = Font.custom("Georgia-Bold", size: 29, relativeTo: .title)
}

// ==== LEGO END: 6 Theme (Paper / Dark Palette, Type) ====
