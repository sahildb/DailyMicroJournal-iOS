import SwiftUI

extension Color {
    init(rgb: UInt32) {
        self.init(.sRGB, red: Double((rgb >> 16) & 0xFF) / 255, green: Double((rgb >> 8) & 0xFF) / 255,
                  blue: Double(rgb & 0xFF) / 255)
    }
}

/// The space between every screen's content and its side edges.
let screenPadding: CGFloat = 15

/// Sage green on warm cream, or one of the other themes. Beyond these, only the moods and the delete
/// action have colour.
struct Palette {
    var accent: Color
    var onAccent: Color
    /// A pale fill in the accent's colour, and the ink on it.
    var soft: Color
    var onSoft: Color
    var page: Color
    var text: Color
    var secondaryText: Color
    var card: Color
    /// Fills for quiet controls.
    var linen: Color
    var edge: Color
    var danger: Color
    /// Edges of highlighted cards and chart bars.
    var line: Color
    /// Dark in light and dark mode alike.
    var deep: Color
    /// The ring and knob of a switch that is off.
    var outline: Color
}

extension ColorTheme {
    func palette(dark: Bool) -> Palette {
        func light(_ accent: UInt32, _ soft: UInt32, _ text: UInt32, _ page: UInt32, _ linen: UInt32,
                   _ edge: UInt32, _ line: UInt32, _ deep: UInt32) -> Palette {
            Palette(accent: Color(rgb: accent), onAccent: .white, soft: Color(rgb: soft), onSoft: Color(rgb: deep),
                    page: Color(rgb: page), text: Color(rgb: text), secondaryText: Color(rgb: 0x5F5F5A),
                    card: .white, linen: Color(rgb: linen), edge: Color(rgb: edge), danger: Color(rgb: 0xA8322D),
                    line: Color(rgb: line), deep: Color(rgb: deep), outline: Color(rgb: 0x7A7C73))
        }
        func night(_ accent: UInt32, _ onAccent: UInt32, _ soft: UInt32, _ page: UInt32, _ card: UInt32,
                   _ linen: UInt32, _ edge: UInt32, _ line: UInt32, _ deep: UInt32) -> Palette {
            Palette(accent: Color(rgb: accent), onAccent: Color(rgb: onAccent), soft: Color(rgb: soft),
                    onSoft: Color(rgb: 0xEDEEE8), page: Color(rgb: page), text: Color(rgb: 0xEDEEE8),
                    secondaryText: Color(rgb: 0xADB0A6), card: Color(rgb: card), linen: Color(rgb: linen),
                    edge: Color(rgb: edge), danger: Color(rgb: 0xEC8B86), line: Color(rgb: line),
                    deep: Color(rgb: deep), outline: Color(rgb: 0xADB0A6))
        }
        switch (self, dark) {
        case (.warmCream, false):
            return light(0x536344, 0xE7EDE1, 0x30352F, 0xF8F5EF, 0xF1EFE8, 0xEAE7DF, 0xA9B9A0, 0x273422)
        case (.warmCream, true):
            return night(0xB7C9A7, 0x273422, 0x2E3928, 0x121410, 0x1C1F19, 0x272B23, 0x33382E, 0xA9B9A0, 0x273422)
        case (.softSage, false):
            return light(0x42513C, 0xE1F5D7, 0x232E20, 0xF3F9EF, 0xEBF4E6, 0xDFEBD8, 0x9FB097, 0x232E20)
        case (.softSage, true):
            return night(0xB9D6AC, 0x1C2B17, 0x2C3D26, 0x10140F, 0x1A2117, 0x242D20, 0x313D2C, 0x9FB097, 0x232E20)
        case (.blushPink, false):
            // Deeper than the sample's pink, so that white text reads on it.
            return light(0x8C5852, 0xFEEBE7, 0x392624, 0xFEF6F4, 0xFAEEEB, 0xF3E2DF, 0xD7B2AD, 0x392624)
        case (.blushPink, true):
            return night(0xE8BAB4, 0x45241F, 0x49302D, 0x161111, 0x211A19, 0x2D2322, 0x3D302E, 0xD7B2AD, 0x392624)
        case (.lavender, false):
            return light(0x625580, 0xF4EBFE, 0x2D2838, 0xFAF7FE, 0xF3EFF9, 0xE9E3F2, 0xC1B7D3, 0x2D2838)
        case (.lavender, true):
            return night(0xC9BCE6, 0x2F2647, 0x3A3250, 0x121016, 0x1C1A23, 0x27242F, 0x363240, 0xC1B7D3, 0x2D2838)
        }
    }

    /// A theme's little picture in the picker, in its light colours whatever the app is showing.
    var sample: (panel: Color, bar: Color, title: Color, text: Color) {
        switch self {
        case .warmCream: (Color(rgb: 0xF7F4ED), Color(rgb: 0x9FB097), Color(rgb: 0x32312C), Color(rgb: 0xADA090))
        case .softSage: (Color(rgb: 0xE1F5D7), Color(rgb: 0x42513C), Color(rgb: 0x232E20), Color(rgb: 0x9FB097))
        case .blushPink: (Color(rgb: 0xFEEBE7), Color(rgb: 0xD7B2AD), Color(rgb: 0x392624), Color(rgb: 0xD7B2AD))
        case .lavender: (Color(rgb: 0xF4EBFE), Color(rgb: 0xC1B7D3), Color(rgb: 0x2D2838), Color(rgb: 0xC1B7D3))
        }
    }
}

private struct PaletteKey: EnvironmentKey {
    static let defaultValue = ColorTheme.warmCream.palette(dark: false)
}

extension EnvironmentValues {
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

// MARK: - Moods

/// A mood's pastel, the ink drawn on it and its edge. Circles and chips share them, so they always match.
struct MoodTones {
    var circle: Color
    var face: Color
    var border: Color
}

extension Mood {
    /// Deep shades with pale ink in the dark, so that nothing glares.
    func tones(dark: Bool) -> MoodTones {
        func of(_ circle: UInt32, _ face: UInt32, _ border: UInt32) -> MoodTones {
            MoodTones(circle: Color(rgb: circle), face: Color(rgb: face), border: Color(rgb: border))
        }
        return switch self {
        case .great: dark ? of(0x2A3822, 0xD9EFC4, 0x5B7A48) : of(0xEDF9DD, 0x3C4B2E, 0xBEDD96)
        case .good: dark ? of(0x42291F, 0xF5DACF, 0x8A5542) : of(0xF5DACF, 0x412C1A, 0xE5AF98)
        case .okay: dark ? of(0x2E2940, 0xE6DDF7, 0x61558A) : of(0xF5EEFF, 0x393832, 0xCDB5F5)
        case .low: dark ? of(0x33321F, 0xEAE8CF, 0x6E6C43) : of(0xF2F1E6, 0x422A28, 0xD3D0A8)
        case .bad: dark ? of(0x3A2537, 0xF7D9F2, 0x7C4A74) : of(0xFFF3FF, 0x322E41, 0xEDBBED)
        }
    }

    /// A stronger shade of the pastel, so that the small calendar dots stay easy to see.
    var dotColor: Color {
        switch self {
        case .great: Color(rgb: 0x8DB573)
        case .good: Color(rgb: 0xE09A80)
        case .okay: Color(rgb: 0xA997D6)
        case .low: Color(rgb: 0xB5AE72)
        case .bad: Color(rgb: 0xC084B4)
        }
    }
}

// MARK: - Type

extension Font {
    /// DM Sans, bundled with the app as it has no internet access to fetch fonts. It grows with the
    /// phone's text size.
    static func dm(_ size: CGFloat, _ weight: Font.Weight = .regular,
                   relativeTo style: Font.TextStyle = .body) -> Font {
        let face = switch weight {
        case .medium: "DMSans-Medium"
        case .semibold: "DMSans-SemiBold"
        case .bold: "DMSans-Bold"
        default: "DMSans-Regular"
        }
        return .custom(face, size: size, relativeTo: style)
    }

    static let largeHeading = dm(28, .semibold, relativeTo: .title)
    static let screenTitle = dm(24, .semibold, relativeTo: .title2)
    static let cardTitle = dm(22, .semibold, relativeTo: .title3)
    static let section = dm(18, .semibold, relativeTo: .headline)
    static let bodyText = dm(15, relativeTo: .body)
    static let action = dm(15, .medium, relativeTo: .body)
    static let smallTitle = dm(14, .semibold, relativeTo: .subheadline)
    static let footnoteText = dm(13, relativeTo: .footnote)
    static let label = dm(12.5, .medium, relativeTo: .caption)
    static let tiny = dm(11, .medium, relativeTo: .caption2)
}
