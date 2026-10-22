import Foundation

/// User-selectable panel theme. `system` follows the macOS appearance:
/// Frost in light mode, Smoke in dark mode.
public enum KoppyTheme: String, CaseIterable, Identifiable {
    case system, frost, smoke, linen

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: return "System"
        case .frost: return "Frost"
        case .smoke: return "Smoke"
        case .linen: return "Linen"
        }
    }

    /// The concrete theme to draw with; never returns `.system`.
    public func resolved(dark: Bool) -> KoppyTheme {
        self == .system ? (dark ? .smoke : .frost) : self
    }
}

public enum ClipLayout: String, CaseIterable, Identifiable {
    case list, grid

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .list: return "List"
        case .grid: return "Grid"
        }
    }
}
