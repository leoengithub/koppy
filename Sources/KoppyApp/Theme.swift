import AppKit
import KoppyCore
import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

/// Every visual decision for one resolved theme. Views read tokens from here and never
/// hard-code colors, so Reduce Transparency and Increase Contrast apply everywhere.
/// `@unchecked` only because `KoppyTheme` (KoppyCore) is not declared `Sendable`.
struct KoppyStyle: @unchecked Sendable {
    /// Concrete theme; never `.system`.
    let theme: KoppyTheme
    let isDark: Bool
    /// Reduce Transparency: paint `solidSurface` instead of glass.
    let solid: Bool
    let increaseContrast: Bool

    let material: NSVisualEffectView.Material
    /// Wash over the material. Its opacity follows the user's Transparency setting.
    let tint: Color
    let solidSurface: Color
    /// Header and footer strips.
    let band: Color
    /// Fill behind grid tiles, chips and the search field. List rows are flat.
    let tile: Color
    let tileHover: Color
    let rowHover: Color
    let rowSelected: Color
    let keycap: Color
    let banner: Color
    let border: Color
    let separator: Color
    let text: Color
    let secondary: Color
    let accent: Color
    let onAccent: Color

    let clipDesign: Font.Design
    let chromeDesign: Font.Design
    let panelRadius: CGFloat
    let rowRadius: CGFloat
    /// Vertical padding inside a list row; compact uses `compactRowPadding`.
    let rowPadding: CGFloat
    let compactRowPadding: CGFloat
    let rowSpacing: CGFloat
    let selectionStroke: CGFloat
    let selectionStrokeOpacity: Double
    /// Smoke keeps icons neutral so the accent only marks selection.
    let tintsIcons: Bool
    /// Smoke: terminal look (bare digits, kind tags, lowercase header, leading selection bar).
    let terminal: Bool

    var appearanceName: NSAppearance.Name { isDark ? .darkAqua : .aqua }

    /// Opacity of the tint at Transparency 0 (solid-ish) and 1 (most see-through).
    private static func tintOpacity(max: Double, min: Double, transparency: Double) -> Double {
        let t = Swift.min(Swift.max(transparency, 0), 1)
        return max + (min - max) * t
    }

    init(theme: KoppyTheme, systemDark: Bool, reduceTransparency: Bool, increaseContrast: Bool,
         transparency: Double = 0.65) {
        let resolved = theme.resolved(dark: systemDark)
        self.theme = resolved
        solid = reduceTransparency
        self.increaseContrast = increaseContrast

        let ink: Color
        let quiet: Color
        let edge: Color
        switch resolved {
        case .smoke, .system:
            isDark = true
            material = .hudWindow
            tint = Color(hex: 0x05080B, opacity: Self.tintOpacity(max: 0.96, min: 0.52, transparency: transparency))
            solidSurface = Color(hex: 0x11161B)
            band = Color.black.opacity(0.22)
            tile = Color.white.opacity(0.07)
            tileHover = Color.white.opacity(0.12)
            rowHover = Color.white.opacity(0.07)
            rowSelected = Color(hex: 0x6FF0B4, opacity: 0.13)
            keycap = Color.white.opacity(0.11)
            banner = Color(hex: 0x1C262D)
            edge = Color.white.opacity(0.16)
            separator = Color.white.opacity(0.10)
            ink = Color(hex: 0xE8F0EA)
            quiet = Color(hex: 0xA7BAAE)
            accent = Color(hex: 0x6FF0B4)
            onAccent = Color(hex: 0x06251A)
            clipDesign = .monospaced
            chromeDesign = .monospaced
            panelRadius = 12
            rowRadius = 4
            rowPadding = 6
            compactRowPadding = 4
            rowSpacing = 0
            selectionStroke = 0
            selectionStrokeOpacity = 0
            tintsIcons = false
            terminal = true
        case .linen:
            isDark = false
            material = .sidebar
            tint = Color(hex: 0xFFF1E0, opacity: Self.tintOpacity(max: 0.82, min: 0.14, transparency: transparency))
            solidSurface = Color(hex: 0xFBF1E4)
            band = Color.white.opacity(0.26)
            tile = Color.white.opacity(0.50)
            tileHover = Color.white.opacity(0.68)
            rowHover = Color(hex: 0x33231B, opacity: 0.06)
            rowSelected = Color.white.opacity(0.78)
            keycap = Color.white.opacity(0.7)
            banner = Color(hex: 0xFFF8EF)
            edge = Color.white.opacity(0.65)
            separator = Color(hex: 0x33231B, opacity: 0.10)
            ink = Color(hex: 0x33231B)
            quiet = Color(hex: 0x6B4E3E)
            accent = Color(hex: 0xB0431F)
            onAccent = Color.white
            clipDesign = .rounded
            chromeDesign = .rounded
            panelRadius = 22
            rowRadius = 14
            rowPadding = 11
            compactRowPadding = 6
            rowSpacing = 4
            selectionStroke = 1.5
            selectionStrokeOpacity = 1
            tintsIcons = true
            terminal = false
        case .frost:
            isDark = false
            material = .sidebar
            tint = Color.white.opacity(Self.tintOpacity(max: 0.78, min: 0.12, transparency: transparency))
            solidSurface = Color(hex: 0xF4F7FA)
            band = Color.white.opacity(0.22)
            tile = Color.white.opacity(0.45)
            tileHover = Color.white.opacity(0.62)
            rowHover = Color.black.opacity(0.05)
            rowSelected = Color(hex: 0x2B63C9, opacity: 0.18)
            keycap = Color.white.opacity(0.7)
            banner = Color(hex: 0xF9FBFD)
            edge = Color.white.opacity(0.65)
            separator = Color.black.opacity(0.10)
            ink = Color(hex: 0x18222D)
            quiet = Color(hex: 0x3F4C58)
            accent = Color(hex: 0x2B63C9)
            onAccent = Color.white
            clipDesign = .default
            chromeDesign = .default
            panelRadius = 16
            rowRadius = 9
            rowPadding = 8
            compactRowPadding = 5
            rowSpacing = 1
            selectionStroke = 1
            selectionStrokeOpacity = 0.45
            tintsIcons = true
            terminal = false
        }

        text = ink
        secondary = increaseContrast ? ink : quiet
        border = increaseContrast ? ink.opacity(0.6) : edge
    }

    func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: chromeDesign)
    }

    func clipFont(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: clipDesign)
    }

    func iconColor(selected: Bool) -> Color {
        tintsIcons || selected ? accent : secondary
    }
}

private struct KoppyStyleKey: EnvironmentKey {
    static let defaultValue = KoppyStyle(theme: .frost, systemDark: false,
                                         reduceTransparency: false, increaseContrast: false)
}

extension EnvironmentValues {
    var koppyStyle: KoppyStyle {
        get { self[KoppyStyleKey.self] }
        set { self[KoppyStyleKey.self] = newValue }
    }
}

/// Live blur of whatever is behind the panel, forced to the theme's appearance so a
/// Frost panel stays light even when macOS is in dark mode.
struct GlassBackground: NSViewRepresentable {
    let style: KoppyStyle

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = style.material
        view.appearance = NSAppearance(named: style.appearanceName)
    }
}

/// The panel surface: glass plus a theme wash, or a solid fill under Reduce Transparency.
struct PanelSurface: View {
    let style: KoppyStyle

    var body: some View {
        if style.solid {
            style.solidSurface
        } else {
            ZStack {
                GlassBackground(style: style)
                style.tint
            }
        }
    }
}
