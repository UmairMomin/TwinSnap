import AppKit
import SwiftUI

/// The look of the settings window and the demos, and the accent of the switcher.
enum Theme: String, CaseIterable {
    case pine, midnight, graphite, ocean, plum, ember

    var name: String { rawValue.capitalized }
    var isDark: Bool { self == .midnight }

    /// The switcher's background is the same in every theme; only its accent colour follows the theme.
    static let switcher = Theme.midnight.nsColor(\.panel)

    /// Colours as 0xRRGGBB.
    struct Palette {
        let paper, text, muted, line, tabs, tabSelected, on, panel, panelText, panelMuted, accent, desktop: Int
    }

    var palette: Palette {
        switch self {
        case .pine:
            Palette(paper: 0xEFF4F1, text: 0x14261F, muted: 0x4D6058, line: 0xCFD8D3, tabs: 0xDAE1DD,
                    tabSelected: 0xFFFFFF, on: 0x1D7A5C, panel: 0x12382E, panelText: 0xF1F7F4, panelMuted: 0xC9DBD3,
                    accent: 0xC6F25A, desktop: 0x2B6353)
        case .midnight:
            Palette(paper: 0x1C1F2A, text: 0xF0F2FA, muted: 0xA9B0C6, line: 0x343949, tabs: 0x11131B,
                    tabSelected: 0x3A4054, on: 0x7F93FF, panel: 0x0D0F16, panelText: 0xF0F2FA, panelMuted: 0xB4BAD0,
                    accent: 0x9FB0FF, desktop: 0x2C3566)
        case .graphite:
            Palette(paper: 0xF4F4F5, text: 0x1B1B1D, muted: 0x5C5C62, line: 0xD9D9DD, tabs: 0xE2E2E5,
                    tabSelected: 0xFFFFFF, on: 0x1B1B1D, panel: 0x1D1D1F, panelText: 0xF5F5F7, panelMuted: 0xC4C4CA,
                    accent: 0xFFB02E, desktop: 0x4B4B52)
        case .ocean:
            Palette(paper: 0xEEF5FA, text: 0x0E2538, muted: 0x486175, line: 0xCBDAE6, tabs: 0xD8E5EE,
                    tabSelected: 0xFFFFFF, on: 0x0F6FAE, panel: 0x0A2E4D, panelText: 0xEFF7FD, panelMuted: 0xBFD5E6,
                    accent: 0x74DCFF, desktop: 0x1F5E8C)
        case .plum:
            Palette(paper: 0xF8F2F8, text: 0x2C1433, muted: 0x6B5371, line: 0xE0D0E2, tabs: 0xEBDFEC,
                    tabSelected: 0xFFFFFF, on: 0x8A2FA8, panel: 0x351540, panelText: 0xFBF3FC, panelMuted: 0xDCC6E1,
                    accent: 0xFFB0E0, desktop: 0x6D3A7D)
        case .ember:
            Palette(paper: 0xFBF3EF, text: 0x33160F, muted: 0x75534A, line: 0xEAD5CC, tabs: 0xF1E1DA,
                    tabSelected: 0xFFFFFF, on: 0xB8430F, panel: 0x4A1A13, panelText: 0xFDF4F0, panelMuted: 0xE8CDC4,
                    accent: 0xFFC857, desktop: 0x8C3B2A)
        }
    }

    func color(_ key: KeyPath<Palette, Int>) -> Color { Color(nsColor: nsColor(key)) }

    func nsColor(_ key: KeyPath<Palette, Int>) -> NSColor {
        let hex = palette[keyPath: key]
        return NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                       blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
