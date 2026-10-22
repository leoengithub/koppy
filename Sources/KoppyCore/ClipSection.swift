import Foundation

/// A dated group of clips in the expanded panel ("Today", "Yesterday", ...).
public struct ClipSection: Identifiable, Equatable {
    public let id: String
    public let title: String
    public var clips: [ClipRecord]

    public init(id: String, title: String, clips: [ClipRecord]) {
        self.id = id
        self.title = title
        self.clips = clips
    }

    /// Groups clips newest first. Order inside a section follows `createdAt`
    /// (ties keep input order). Headings: Today, Yesterday, "Earlier this week"
    /// (same calendar week), then one heading per older day.
    public static func group(_ clips: [ClipRecord], now: Date = Date(),
                             calendar: Calendar = .current,
                             locale: Locale = .current) -> [ClipSection] {
        let ordered = clips.enumerated().sorted {
            $0.element.createdAt != $1.element.createdAt
                ? $0.element.createdAt > $1.element.createdAt
                : $0.offset < $1.offset
        }.map(\.element)

        let startOfToday = calendar.startOfDay(for: now)
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = locale
        formatter.timeZone = calendar.timeZone

        var sections: [ClipSection] = []
        for clip in ordered {
            let day = calendar.startOfDay(for: clip.createdAt)
            let age = calendar.dateComponents([.day], from: day, to: startOfToday).day ?? 0
            let id: String
            var title: () -> String
            if age <= 0 {
                (id, title) = ("today", { "Today" })
            } else if age == 1 {
                (id, title) = ("yesterday", { "Yesterday" })
            } else if calendar.isDate(clip.createdAt, equalTo: now, toGranularity: .weekOfYear) {
                (id, title) = ("week", { "Earlier this week" })
            } else {
                let parts = calendar.dateComponents([.year, .month, .day], from: day)
                id = String(format: "day-%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
                title = {
                    let sameYear = calendar.isDate(day, equalTo: now, toGranularity: .year)
                    formatter.setLocalizedDateFormatFromTemplate(sameYear ? "EEEMMMd" : "yMMMd")
                    return formatter.string(from: day)
                }
            }
            if sections.last?.id == id {
                sections[sections.count - 1].clips.append(clip)
            } else {
                // The heading is only formatted when a section starts.
                sections.append(ClipSection(id: id, title: title(), clips: [clip]))
            }
        }
        return sections
    }
}

public enum QuickPick {
    /// Digits 1-9 paste the matching on-screen row.
    public static let maxRows = 9

    public static func clips(from visible: [ClipRecord]) -> [ClipRecord] {
        Array(visible.prefix(maxRows))
    }

    /// 1-based row number for a clip, or nil when it is not in the first nine rows.
    public static func rowNumber(for id: UUID, in visible: [ClipRecord]) -> Int? {
        guard let index = visible.prefix(maxRows).firstIndex(where: { $0.id == id }) else { return nil }
        return index + 1
    }
}
