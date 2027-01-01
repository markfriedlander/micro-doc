//  Palette.swift — the approved colours (DESIGN_SYSTEM.md), shared by the app and its widget.

import SwiftUI

// ==== LEGO START: 23 Palette (Paper / Dark, Shared with the Widget) ====

struct Palette {
    let background, headline, body, secondary, hairline: Color
    let hint: Color          // the example in an empty box: lighter than what you type, still 4.5:1 or more

    // Secondary text 7.5:1 on paper (was 5.0:1; 2026-12-17 accessibility pass).
    static let paper = Palette(background: Color(hex: 0xEEECE1), headline: Color(hex: 0x222222),
                               body: Color(hex: 0x222222), secondary: Color(hex: 0x4A4A45),
                               hairline: Color(hex: 0xAAA89E), hint: Color(hex: 0x64635C))
    static let dark = Palette(background: Color(hex: 0x121212), headline: Color(hex: 0xEFEDE5),
                              body: Color(hex: 0xD4D2CA), secondary: Color(hex: 0xA5A39D),
                              hairline: Color(hex: 0x444444), hint: Color(hex: 0x84827C))

    /// Increase Contrast (Settings → Accessibility): text goes nearer black or white
    /// and hairlines become visible lines rather than hints.
    static let paperHigh = Palette(background: Color(hex: 0xF4F2E9), headline: Color(hex: 0x000000),
                                   body: Color(hex: 0x111111), secondary: Color(hex: 0x2E2E2A),
                                   hairline: Color(hex: 0x5A5852), hint: Color(hex: 0x2E2E2A))
    static let darkHigh = Palette(background: Color(hex: 0x000000), headline: Color(hex: 0xFFFFFF),
                                  body: Color(hex: 0xF0EEE6), secondary: Color(hex: 0xD4D2CA),
                                  hairline: Color(hex: 0x777777), hint: Color(hex: 0xD4D2CA))

    /// The one place a palette is chosen. The reader sets it once, at the top of the
    /// app, from the colour scheme and Increase Contrast; every screen reads it with
    /// `@Environment(\.palette)`, so turning Increase Contrast on or off repaints at once.
    static func of(_ scheme: ColorScheme, _ contrast: ColorSchemeContrast) -> Palette {
        let high = contrast == .increased
        return scheme == .dark ? (high ? .darkHigh : .dark) : (high ? .paperHigh : .paper)
    }
}

extension EnvironmentValues {
    /// The current palette (see Palette.of). Set by ReaderView and handed to every sheet.
    @Entry var palette: Palette = .paper
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: 1)
    }
}

// ==== LEGO END: 23 Palette (Paper / Dark, Shared with the Widget) ====
