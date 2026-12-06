import Foundation

/// One saved copy of the official data file from an earlier season, as kept
/// by the Internet Archive's Wayback Machine. Every figure is exactly what
/// IRCC published in that copy.
public struct ArchivedReading: Hashable, Sendable, Identifiable {
    /// When the Wayback Machine saved the copy.
    public var capturedAt: Date
    /// The date IRCC says the figures are from ("January 05, 2024").
    public var figuresDate: String?
    public var uk: UKWorkingHoliday
    /// The saved copy itself, so anyone can check it.
    public var archiveURL: URL
    /// The season the figures belong to, from the year in the published round dates.
    public var season: Int?

    public var id: URL { archiveURL }
}

/// What the saved copies show about one past season.
public struct SeasonSummary: Hashable, Sendable, Identifiable {
    public var season: Int
    /// Oldest first.
    public var readings: [ArchivedReading]

    public var id: Int { season }

    /// The most recently published value that isn't a placeholder.
    private func latest(_ field: (UKWorkingHoliday) -> String) -> String? {
        readings.reversed().map { field($0.uk) }.first { !UKWorkingHoliday.isPlaceholder($0) }
    }

    public var quota: String? { latest(\.quota) }
    public var firstRound: String? { latest(\.firstRound) }
    public var finalRound: String? { latest(\.finalRound) }

    /// The earliest saved copy listing candidates in the pool. The pool opened on or before this.
    /// Only given when that copy is from January to March of the season: a later copy says too little.
    public var earliestSeenOpen: ArchivedReading? { earlyInSeason(readings.first { $0.uk.candidatesNumber != nil }) }
    /// The earliest saved copy with invitations issued (same early-season rule).
    public var earliestSeenInvitations: ArchivedReading? { earlyInSeason(readings.first { ($0.uk.invitationsNumber ?? 0) > 0 }) }

    /// The most recent saved copy: the latest official totals available for the season.
    public var latest: ArchivedReading? { readings.last }

    private func earlyInSeason(_ reading: ArchivedReading?) -> ArchivedReading? {
        guard let reading else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let parts = calendar.dateComponents([.year, .month], from: reading.capturedAt)
        return parts.year == season && (parts.month ?? 13) <= 3 ? reading : nil
    }
}

public enum PastSeasons {
    /// Reads a saved copy named like "archive-20240111010436.xml" (the Wayback timestamp).
    public static func reading(fileName: String, data: Data) throws -> ArchivedReading {
        guard let stamp = fileName.firstMatch(of: #/(\d{14})/#)?.1,
              let captured = waybackFormatter.date(from: String(stamp)) else {
            throw IECDataError.missingField("Wayback timestamp in \(fileName)")
        }
        let file = try RoundsDataParser.parse(data)
        let uk = UKWorkingHoliday(record: try RoundsDataParser.ukWorkingHoliday(in: file))
        let season = [uk.firstRound, uk.finalRound].lazy.compactMap { text in
            text.firstMatch(of: #/\b(20\d\d)\b/#).flatMap { Int($0.1) }
        }.first
        return ArchivedReading(
            capturedAt: captured, figuresDate: file.figuresDate, uk: uk,
            archiveURL: URL(string: "https://web.archive.org/web/\(stamp)/\(OfficialSources.roundsData.absoluteString)")!,
            season: season)
    }

    /// Groups readings by season, newest season first. Readings that can't be
    /// tied to a season, or belong to the tracked season, are left out.
    public static func summaries(_ readings: [ArchivedReading],
                                 excluding current: Int = OfficialSources.trackedSeason) -> [SeasonSummary] {
        Dictionary(grouping: readings.filter { $0.season != nil && $0.season != current }, by: { $0.season! })
            .map { SeasonSummary(season: $0.key, readings: $0.value.sorted { $0.capturedAt < $1.capturedAt }) }
            .sorted { $0.season > $1.season }
    }

    private static let waybackFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMddHHmmss"
        return f
    }()
}
