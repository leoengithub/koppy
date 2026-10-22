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
    /// Outer hairline that defines the panel edge now that the window has no shadow.
    let outline: Color
    let separator: Color
    let text: Color
    let secondary: Color
    let accent: Color
    let onAccent: Color

    let clipDesign: Font.Design
    let chromeDesign: Font.Design
    let panelRadius: CGFloat
    /// Window-server blur radius behind the panel.
    let blurRadius: Int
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

    /// Corner radius of a titled macOS window; the blur behind the panel follows it, so
    /// every theme draws its outer shape with exactly this radius.
    static let windowRadius: CGFloat = 16

    var appearanceName: NSAppearance.Name { isDark ? .darkAqua : .aqua }

    /// Opacity of the tint at Transparency 0 (solid-ish) and 1 (most see-through).
    private static func tintOpacity(max: Double, min: Double, transparency: Double) -> Double {
        let t = Swift.min(Swift.max(transparency, 0), 1)
        return max + (min - max) * t
    }

    init(theme: KoppyTheme, systemDark: Bool, reduceTransparency: Bool, increaseContrast: Bool,
         transparency: Double = 0.45) {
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
            tint = Color(hex: 0x05080B, opacity: Self.tintOpacity(max: 0.96, min: 0.50, transparency: transparency))
            solidSurface = Color(hex: 0x11161B)
            band = Color.black.opacity(0.22)
            tile = Color.white.opacity(0.07)
            tileHover = Color.white.opacity(0.12)
            rowHover = Color.white.opacity(0.07)
            rowSelected = Color(hex: 0x6FF0B4, opacity: 0.13)
            keycap = Color.white.opacity(0.11)
            banner = Color(hex: 0x1C262D)
            edge = Color.white.opacity(0.16)
            outline = Color.black.opacity(0.55)
            separator = Color.white.opacity(0.10)
            ink = Color(hex: 0xE8F0EA)
            quiet = Color(hex: 0xB4C6BA)
            accent = Color(hex: 0x6FF0B4)
            onAccent = Color(hex: 0x06251A)
            clipDesign = .monospaced
            chromeDesign = .monospaced
            panelRadius = Self.windowRadius
            blurRadius = 34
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
            tint = Color(hex: 0xFFF1E0, opacity: Self.tintOpacity(max: 0.94, min: 0.26, transparency: transparency))
            solidSurface = Color(hex: 0xFBF1E4)
            band = Color.white.opacity(0.26)
            tile = Color.white.opacity(0.50)
            tileHover = Color.white.opacity(0.68)
            rowHover = Color(hex: 0x33231B, opacity: 0.06)
            rowSelected = Color.white.opacity(0.78)
            keycap = Color.white.opacity(0.7)
            banner = Color(hex: 0xFFF8EF)
            edge = Color.white.opacity(0.65)
            outline = Color(hex: 0x33231B, opacity: 0.22)
            separator = Color(hex: 0x33231B, opacity: 0.10)
            ink = Color(hex: 0x33231B)
            quiet = Color(hex: 0x432D20)
            accent = Color(hex: 0xB0431F)
            onAccent = Color.white
            clipDesign = .rounded
            chromeDesign = .rounded
            panelRadius = Self.windowRadius
            blurRadius = 26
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
            tint = Color.white.opacity(Self.tintOpacity(max: 0.94, min: 0.26, transparency: transparency))
            solidSurface = Color(hex: 0xF4F7FA)
            band = Color.white.opacity(0.22)
            tile = Color.white.opacity(0.45)
            tileHover = Color.white.opacity(0.62)
            rowHover = Color.black.opacity(0.05)
            rowSelected = Color(hex: 0x2B63C9, opacity: 0.18)
            keycap = Color.white.opacity(0.7)
            banner = Color(hex: 0xF9FBFD)
            edge = Color.white.opacity(0.65)
            outline = Color(hex: 0x18222D, opacity: 0.22)
            separator = Color.black.opacity(0.10)
            ink = Color(hex: 0x18222D)
            quiet = Color(hex: 0x2B3743)
            accent = Color(hex: 0x2B63C9)
            onAccent = Color.white
            clipDesign = .default
            chromeDesign = .default
            panelRadius = Self.windowRadius
            blurRadius = 28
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

/// Window-server blur with a chosen radius. macOS only offers fixed blur presets through
/// the public API (`NSVisualEffectView` materials), which are pale and desaturated; the
/// window server also exposes a radius setting that iTerm2 and Terminal use for their
/// blurred transparent windows. It is a private symbol, so it is resolved at runtime and
/// every failure falls back to the public material.
@MainActor
enum WindowBlur {
    private typealias ConnectionFn = @convention(c) () -> Int32
    private typealias SetRadiusFn = @convention(c) (Int32, Int32, Int32) -> Int32

    private static let functions: (connection: ConnectionFn, setRadius: SetRadiusFn)? = {
        let handle = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        guard let connection = dlsym(handle, "CGSMainConnectionID"),
              let setRadius = dlsym(handle, "CGSSetWindowBackgroundBlurRadius") else { return nil }
        return (unsafeBitCast(connection, to: ConnectionFn.self),
                unsafeBitCast(setRadius, to: SetRadiusFn.self))
    }()

    /// Sets the blur radius behind `window`; false when unavailable or refused.
    @discardableResult
    static func set(radius: Int, on window: NSWindow) -> Bool {
        guard let functions, window.windowNumber > 0 else { return false }
        let connection = functions.connection()
        return functions.setRadius(connection, Int32(window.windowNumber), Int32(radius)) == 0
    }
}

/// Background of the panel: a transparent view that asks the window server to blur what is
/// behind the window, with an `NSVisualEffectView` standing by if that is not possible.
final class BlurBackdropView: NSView {
    private let fallback = NSVisualEffectView()
    private var blurApplied = false

    var radius = 28 { didSet { if radius != oldValue { refresh() } } }
    var material: NSVisualEffectView.Material = .sidebar { didSet { fallback.material = material } }
    var appearanceName: NSAppearance.Name = .aqua {
        didSet { fallback.appearance = NSAppearance(named: appearanceName) }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        fallback.blendingMode = .behindWindow
        fallback.state = .active
        fallback.autoresizingMask = [.width, .height]
        fallback.frame = bounds
        fallback.isHidden = true
        addSubview(fallback)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil, let window, blurApplied {
            MainActor.assumeIsolated { WindowBlur.set(radius: 0, on: window) }
            blurApplied = false
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        refresh()
    }

    private func refresh() {
        guard let window else { return }
        blurApplied = MainActor.assumeIsolated { WindowBlur.set(radius: radius, on: window) }
        fallback.isHidden = blurApplied
        DispatchQueue.main.async { window.invalidateShadow() }
    }
}

/// Live blur of whatever is behind the panel.
struct GlassBackground: NSViewRepresentable {
    let style: KoppyStyle

    func makeNSView(context: Context) -> BlurBackdropView { BlurBackdropView() }

    func updateNSView(_ view: BlurBackdropView, context: Context) {
        view.radius = style.blurRadius
        view.material = style.material
        view.appearanceName = style.appearanceName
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
