import Foundation

/// Search field state, with the layered Escape behaviour:
/// clear text, then blur/hide the field, then dismiss the panel.
public struct SearchBarState: Equatable {
    public var text: String
    public var isVisible: Bool
    public var isFocused: Bool

    public enum EscapeOutcome: Equatable {
        case clearedText, blurredSearch, hidSearch, dismissPanel
    }

    public init(text: String = "", isVisible: Bool = false, isFocused: Bool = false) {
        self.text = text
        self.isVisible = isVisible
        self.isFocused = isFocused
    }

    /// `expanded`: the field is a permanent part of the panel, so it is blurred
    /// rather than hidden. The compact field is hidden once empty.
    public mutating func escape(expanded: Bool) -> EscapeOutcome {
        if !text.isEmpty {
            text = ""
            return .clearedText
        }
        if expanded {
            if isFocused { isFocused = false; return .blurredSearch }
            return .dismissPanel
        }
        if isVisible { isVisible = false; isFocused = false; return .hidSearch }
        return .dismissPanel
    }
}

public enum SelectionMove { case up, down, left, right }

public enum SelectionNavigator {
    /// New flat selection index after an arrow key. `sectionSizes` are the row counts
    /// of the visible sections in order (grids wrap per section). List layout moves
    /// up/down one row; grid moves left/right one tile and up/down one grid row.
    /// Returns nil when there is nothing to select; never leaves 0..<count.
    public static func move(_ move: SelectionMove, from index: Int?, sectionSizes: [Int],
                            layout: ClipLayout, columns: Int) -> Int? {
        let count = sectionSizes.reduce(0, +)
        guard count > 0 else { return nil }
        let current = min(max(index ?? 0, 0), count - 1)
        switch (layout, move) {
        case (.list, .up): return max(current - 1, 0)
        case (.list, .down): return min(current + 1, count - 1)
        case (.list, _): return current
        case (.grid, .left): return max(current - 1, 0)
        case (.grid, .right): return min(current + 1, count - 1)
        case (.grid, .up), (.grid, .down):
            return gridVertical(move, current: current, sectionSizes: sectionSizes, columns: max(columns, 1))
        }
    }

    private static func gridVertical(_ move: SelectionMove, current: Int,
                                     sectionSizes: [Int], columns: Int) -> Int {
        var start = 0
        var section = 0
        while section < sectionSizes.count, current >= start + sectionSizes[section] {
            start += sectionSizes[section]
            section += 1
        }
        let size = sectionSizes[section]
        let offset = current - start
        let row = offset / columns
        let column = offset % columns
        if move == .down {
            if (row + 1) * columns < size {
                return start + min((row + 1) * columns + column, size - 1)
            }
            var nextStart = start + size
            for next in (section + 1)..<max(sectionSizes.count, section + 1) {
                let nextSize = sectionSizes[next]
                if nextSize > 0 { return nextStart + min(column, nextSize - 1) }
                nextStart += nextSize
            }
            return current
        }
        if row > 0 { return start + (row - 1) * columns + column }
        var previousEnd = start
        for previous in stride(from: section - 1, through: 0, by: -1) {
            let previousSize = sectionSizes[previous]
            let previousStart = previousEnd - previousSize
            if previousSize > 0 {
                let lastRow = (previousSize - 1) / columns
                return previousStart + min(lastRow * columns + column, previousSize - 1)
            }
            previousEnd = previousStart
        }
        return current
    }
}
