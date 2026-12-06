import Foundation

/// Where the UK Working Holiday pool stands for the tracked season.
public enum PoolStatus: String, Codable, Sendable, CaseIterable {
    case notAnnounced
    case openingSoon
    case open
    case closed

    public var title: String {
        switch self {
        case .notAnnounced: "Not announced"
        case .openingSoon: "Pool opening soon"
        case .open: "Open"
        case .closed: "Closed"
        }
    }
}

/// The steps of a season, for the progress indicator.
public enum SeasonStage: Int, Codable, Sendable, CaseIterable, Comparable {
    case waiting = 0, announced, poolOpen, invitations, closed

    public var title: String {
        switch self {
        case .waiting: "Waiting for announcement"
        case .announced: "Season announced"
        case .poolOpen: "Pool open"
        case .invitations: "Invitations issued"
        case .closed: "Season closed"
        }
    }

    public static func < (a: SeasonStage, b: SeasonStage) -> Bool { a.rawValue < b.rawValue }
}

/// The status worked out from a snapshot, with the evidence for it.
public struct PoolAssessment: Codable, Hashable, Sendable {
    public var season: Int
    public var status: PoolStatus
    public var stage: SeasonStage
    public var invitationsStarted: Bool
    /// Plain-English reasons, each quoting what the official source says.
    public var evidence: [String]
}

public enum PoolAssessor {
    /// Works out the pool status for `season` from official data only.
    ///
    /// - Closed: the page's season notice says the season is closed.
    /// - Open: the page says the season is open, or the data file lists
    ///   candidates in the UK Working Holiday pool (numbers only appear once a pool exists).
    /// - Opening soon: a quota or first-round date has been published, or the
    ///   season's schedule section has real content.
    /// - Otherwise: not announced.
    public static func assess(_ snapshot: IECSnapshot, season: Int = OfficialSources.trackedSeason) -> PoolAssessment {
        let uk = snapshot.uk
        var evidence: [String] = []
        let panelTitles = snapshot.page.panels.map(\.title)
        let panelText = snapshot.page.panels.map { "\($0.title) \($0.body)" }.joined(separator: " ").lowercased()
        let year = String(season)

        // A notice about another (older) season being open means the figures may be for that season.
        let otherSeasonOpen = panelTitles.contains { title in
            let t = title.lowercased()
            return t.contains("season is open") && !t.contains(year)
        }

        let closedNotice = panelTitles.first { $0.lowercased().contains("\(year) iec season is closed") }
            ?? (panelText.contains("pools for the \(year) season are closed") ? "The pools for the \(year) season are closed." : nil)
        let openNotice = panelTitles.first {
            let t = $0.lowercased()
            return t.contains(year) && (t.contains("season is open") || t.contains("pools are open") || t.contains("pools are now open"))
        }

        let invitationsStarted = !otherSeasonOpen && (uk.invitationsNumber ?? 0) > 0
        let candidatesListed = !otherSeasonOpen && uk.candidatesNumber != nil

        let schedule = snapshot.page.scheduleSeason == season ? RoundsPageParser.meaningfulSchedule(snapshot.page) : []
        let announced = !otherSeasonOpen && (uk.quotaNumber != nil || !UKWorkingHoliday.isPlaceholder(uk.firstRound))

        let status: PoolStatus
        if let closedNotice {
            status = .closed
            evidence.append("The official page says: “\(closedNotice)”")
        } else if openNotice != nil || candidatesListed {
            status = .open
            if let openNotice { evidence.append("The official page says: “\(openNotice)”") }
            if candidatesListed { evidence.append("Candidates in the UK Working Holiday pool: \(uk.candidatesInPool)") }
        } else if announced || !schedule.isEmpty {
            status = .openingSoon
            if uk.quotaNumber != nil { evidence.append("UK Working Holiday quota published: \(uk.quota)") }
            if !UKWorkingHoliday.isPlaceholder(uk.firstRound) { evidence.append("First round of invitations: \(uk.firstRound)") }
            if !schedule.isEmpty { evidence.append("\(season) schedule: \(schedule.joined(separator: " "))") }
        } else {
            status = .notAnnounced
            evidence.append("The UK Working Holiday figures all say “\(uk.quota.isEmpty ? "nothing" : uk.quota)”.")
            if let other = panelTitles.first { evidence.append("The official page says: “\(other)”") }
        }
        if invitationsStarted { evidence.append("Invitations issued to date: \(uk.invitationsIssued)") }

        let stage: SeasonStage
        switch status {
        case .closed: stage = .closed
        case .open: stage = invitationsStarted ? .invitations : .poolOpen
        case .openingSoon: stage = .announced
        case .notAnnounced: stage = .waiting
        }
        return PoolAssessment(season: season, status: status, stage: stage,
                              invitationsStarted: invitationsStarted, evidence: evidence)
    }
}
