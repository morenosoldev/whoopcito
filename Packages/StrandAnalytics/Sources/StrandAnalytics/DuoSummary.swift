import Foundation
import WhoopStore

/// One day of the summary two friends share in Duo. This is the whole of what leaves the phone:
/// three scores on the app's 0-100 axes and the day they belong to. No heart rate, location or journal.
public struct DuoDay: Codable, Equatable, Sendable {
    /// Local calendar day, `yyyy-MM-dd`, on the phone that scored it.
    public let day: String
    public let recovery: Int?
    public let strain: Int?
    public let sleep: Int?

    public init(day: String, recovery: Int?, strain: Int?, sleep: Int?) {
        self.day = day
        self.recovery = recovery
        self.strain = strain
        self.sleep = sleep
    }

    public var isEmpty: Bool { recovery == nil && strain == nil && sleep == nil }
}

/// What a friend card shows for one person.
public struct DuoCard: Equatable, Sendable {
    public let recovery: Int?
    public let sleep: Int?
    public let strain: Int?
    /// True when recovery and sleep are yesterday's, because today has not been scored yet.
    public let fromYesterday: Bool

    public var isEmpty: Bool { recovery == nil && sleep == nil && strain == nil }
}

public enum DuoSummary {
    /// Today and yesterday, each with its own scores only. Yesterday is included so that its final
    /// values reach the friend even when the last sync happened before the day was over.
    /// Days with no score at all are left out.
    public static func recent(days: [DailyMetric], sleepScores: [String: Double], today: String) -> [DuoDay] {
        guard let todayNumber = Baselines.isoEpochDay(today) else { return [] }
        let byDay = Dictionary(days.map { ($0.day, $0) }, uniquingKeysWith: { _, last in last })
        let keys = Set(byDay.keys).union(sleepScores.keys).filter {
            guard let number = Baselines.isoEpochDay($0) else { return false }
            return number == todayNumber || number == todayNumber - 1
        }
        return keys.sorted().compactMap { key in
            let entry = DuoDay(day: key,
                               recovery: score(byDay[key]?.recovery),
                               strain: score(byDay[key]?.strain),
                               sleep: score(sleepScores[key]))
            return entry.isEmpty ? nil : entry
        }
    }

    /// Recovery and sleep come from today, or from yesterday while today has neither. Strain is only
    /// ever today's: yesterday's effort says nothing about today. Anything older is not shown.
    public static func card(from entries: [DuoDay], today: String) -> DuoCard {
        let empty = DuoCard(recovery: nil, sleep: nil, strain: nil, fromYesterday: false)
        guard let todayNumber = Baselines.isoEpochDay(today) else { return empty }
        // A friend in a time zone ahead of ours can already be on "tomorrow"; that is their today.
        let current = entries
            .filter { Baselines.isoEpochDay($0.day).map { $0 == todayNumber || $0 == todayNumber + 1 } ?? false }
            .max { $0.day < $1.day }
        let previous = entries.first { Baselines.isoEpochDay($0.day) == todayNumber - 1 }
        let scoredToday = current.map { $0.recovery != nil || $0.sleep != nil } ?? false
        let night = scoredToday ? current : previous
        return DuoCard(recovery: night?.recovery,
                       sleep: night?.sleep,
                       strain: current?.strain,
                       fromYesterday: !scoredToday && (previous?.recovery != nil || previous?.sleep != nil))
    }

    private static func score(_ value: Double?) -> Int? {
        guard let value, value.isFinite else { return nil }
        return Int(min(100, max(0, value)).rounded())
    }
}
