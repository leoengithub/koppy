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
/// Immutable value type; `@unchecked` only because `KoppyTheme` (KoppyCore) is not
/// declared `Sendable`.
struct KoppyStyle: @unchecked Sendable {
    /// Concrete theme; never `.system`.
    let theme: KoppyTheme
    let isDark: Bool
    /// Reduce Transparency: paint `solidSurface` instead of glass.
    let solid: Bool
    let increaseContrast: Bool

    let material: NSVisualEffectView.Material
    let tint: Color
    let solidSurface: Color
    let band: Color
    let row: Color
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
    let rowPadding: CGFloat
    let rowSpacing: CGFloat
    let selectionStroke: CGFloat
    let selectionStrokeOpacity: Double
    /// Smoke keeps icons neutral so the accent only marks selection.
    let tintsIcons: Bool

    var appearanceName: NSAppearance.Name { isDark ? .darkAqua : .aqua }

    init(theme: KoppyTheme, systemDark: Bool, reduceTransparency: Bool, increaseContrast: Bool) {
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
            tint = Color(hex: 0x0E1318, opacity: 0.62)
            solidSurface = Color(hex: 0x151B21)
            band = Color.black.opacity(0.20)
            row = Color.white.opacity(0.06)
            rowHover = Color.white.opacity(0.11)
            rowSelected = Color(hex: 0x6FF0B4, opacity: 0.16)
            keycap = Color.white.opacity(0.11)
            banner = Color(hex: 0x1C262D)
            edge = Color.white.opacity(0.16)
            separator = Color.white.opacity(0.10)
            ink = Color(hex: 0xE8F0EA)
            quiet = Color(hex: 0xA7BAAE)
            accent = Color(hex: 0x6FF0B4)
            onAccent = Color(hex: 0x06251A)
            clipDesign = .monospaced
            chromeDesign = .default
            panelRadius = 12
            rowRadius = 6
            rowPadding = 6
            rowSpacing = 1
            selectionStroke = 1
            selectionStrokeOpacity = 0.7
            tintsIcons = false
        case .linen:
            isDark = false
            material = .menu
            tint = Color(hex: 0xFFF4E6, opacity: 0.60)
            solidSurface = Color(hex: 0xFBF1E4)
            band = Color.white.opacity(0.45)
            row = Color.white.opacity(0.60)
            rowHover = Color.white.opacity(0.72)
            rowSelected = Color.white.opacity(0.88)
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
            rowSpacing = 6
            selectionStroke = 1.5
            selectionStrokeOpacity = 1
            tintsIcons = true
        case .frost:
            isDark = false
            material = .popover
            tint = Color.white.opacity(0.50)
            solidSurface = Color(hex: 0xF4F7FA)
            band = Color.white.opacity(0.45)
            row = Color.white.opacity(0.60)
            rowHover = Color.white.opacity(0.68)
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
            rowSpacing = 2
            selectionStroke = 1
            selectionStrokeOpacity = 0.5
            tintsIcons = true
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
