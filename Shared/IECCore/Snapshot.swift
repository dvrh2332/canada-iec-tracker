import Foundation

/// The UK Working Holiday figures, exactly as the official data file states them.
public struct UKWorkingHoliday: Codable, Hashable, Sendable {
    public var quota: String
    public var firstRound: String
    public var finalRound: String
    public var invitationsIssued: String
    public var spotsAvailable: String
    public var candidatesInPool: String
    public var chances: String

    public init(record: CategoryRecord) {
        let f = record.fields
        quota = f["quota"] ?? ""
        firstRound = f["first"] ?? ""
        finalRound = f["second"] ?? ""
        invitationsIssued = f["invitations"] ?? ""
        spotsAvailable = f["spots"] ?? ""
        candidatesInPool = f["candidates"] ?? ""
        chances = f["chances"] ?? ""
    }

    /// "9,000" → 9000. "To be announced" and "Not applicable" → nil (unknown, not zero).
    public static func number(_ text: String) -> Int? {
        let digits = text.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: " ", with: "")
        guard !digits.isEmpty, digits.allSatisfy(\.isNumber) else { return nil }
        return Int(digits)
    }

    /// True for "To be announced", "Not applicable", blank and similar placeholders.
    public static func isPlaceholder(_ text: String) -> Bool {
        let t = text.lowercased()
        return t.isEmpty || t.contains("to be announced") || t.contains("not applicable") || t == "n/a" || t == "-"
    }

    public var quotaNumber: Int? { Self.number(quota) }
    public var invitationsNumber: Int? { Self.number(invitationsIssued) }
    public var spotsNumber: Int? { Self.number(spotsAvailable) }
    public var candidatesNumber: Int? { Self.number(candidatesInPool) }

    /// Label and value pairs in the order the official page lists them.
    public var labelledFigures: [(label: String, value: String)] {
        [("Quota", quota),
         ("First round of invitations", firstRound),
         ("Final round of invitations", finalRound),
         ("Invitations issued to date", invitationsIssued),
         ("Spots available", spotsAvailable),
         ("Candidates in the pool", candidatesInPool)]
    }
}

/// One successful reading of the official sources.
public struct IECSnapshot: Codable, Hashable, Sendable {
    public var fetchedAt: Date
    /// The date the official figures are based on ("November 6, 2026").
    public var figuresDate: String?
    public var uk: UKWorkingHoliday
    public var page: RoundsPage

    public init(fetchedAt: Date, figuresDate: String?, uk: UKWorkingHoliday, page: RoundsPage) {
        self.fetchedAt = fetchedAt
        self.figuresDate = figuresDate
        self.uk = uk
        self.page = page
    }

    /// Builds a snapshot from the two downloaded official documents.
    public static func make(data: Data, page: Data, at date: Date) throws -> IECSnapshot {
        let file = try RoundsDataParser.parse(data)
        let record = try RoundsDataParser.ukWorkingHoliday(in: file)
        return IECSnapshot(fetchedAt: date, figuresDate: file.figuresDate,
                           uk: UKWorkingHoliday(record: record), page: try RoundsPageParser.parse(page))
    }

    /// The same content ignoring when it was fetched: used to tell whether anything changed.
    public func sameContent(as other: IECSnapshot) -> Bool {
        figuresDate == other.figuresDate && uk == other.uk && page == other.page
    }
}
