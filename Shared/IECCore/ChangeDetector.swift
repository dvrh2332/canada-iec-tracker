import Foundation

/// The kinds of alert you can switch on or off.
public enum AlertKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case poolsOpened
    case invitationsStarted
    case roundPublished
    case programmeChange
    case statsChanged
    case monitorHealth

    public var id: String { rawValue }

    /// The notification title.
    public var title: String {
        switch self {
        case .poolsOpened: "🇨🇦 \(OfficialSources.trackedSeason) IEC pools have officially opened!"
        case .invitationsStarted: "🎉 UK Working Holiday invitations have started!"
        case .roundPublished: "🔔 A new invitation round has been published."
        case .programmeChange: "⚠️ Important changes to the IEC programme."
        case .statsChanged: "📊 Changes to UK Working Holiday quota or invitation statistics."
        case .monitorHealth: "🛠️ IEC monitor status"
        }
    }

    /// A short name for the settings screen.
    public var settingName: String {
        switch self {
        case .poolsOpened: "Pools open"
        case .invitationsStarted: "Invitations start"
        case .roundPublished: "New invitation round"
        case .programmeChange: "Programme changes"
        case .statsChanged: "Quota and statistics"
        case .monitorHealth: "Monitor problems"
        }
    }

    /// Used in ntfy topic names: "<your topic>-opened".
    public var slug: String {
        switch self {
        case .poolsOpened: "opened"
        case .invitationsStarted: "invites"
        case .roundPublished: "round"
        case .programmeChange: "programme"
        case .statsChanged: "stats"
        case .monitorHealth: "health"
        }
    }

    /// ntfy priority, 1–5. The two that matter most break through as urgent.
    public var priority: Int {
        switch self {
        case .poolsOpened, .invitationsStarted: 5
        case .roundPublished, .programmeChange: 4
        case .statsChanged, .monitorHealth: 3
        }
    }
}

/// One official figure that changed.
public struct FieldChange: Codable, Hashable, Sendable {
    public var field: String
    public var old: String?
    public var new: String
}

/// Something worth telling you about, found by comparing two snapshots.
public struct IECEvent: Codable, Hashable, Sendable, Identifiable {
    public var kind: AlertKind
    public var title: String
    public var message: String
    public var changes: [FieldChange]
    /// The same update always gets the same fingerprint, so it's never sent twice.
    public var fingerprint: String
    public var detectedAt: Date
    public var source: URL

    public var id: String { fingerprint }
}

/// Compares the previous official snapshot with the new one.
public enum ChangeDetector {
    public static func events(previous: IECSnapshot?, current: IECSnapshot,
                              season: Int = OfficialSources.trackedSeason) -> [IECEvent] {
        let now = current.fetchedAt
        let new = PoolAssessor.assess(current, season: season)
        let old = previous.map { PoolAssessor.assess($0, season: season) }
        let uk = current.uk, was = previous?.uk
        var events: [IECEvent] = []

        func event(_ kind: AlertKind, _ message: String, _ changes: [FieldChange], key: String,
                   source: URL = OfficialSources.ukWorkingHolidayPage) {
            events.append(IECEvent(kind: kind, title: kind.title, message: message, changes: changes,
                                   fingerprint: "\(season)-\(kind.rawValue)-\(key)", detectedAt: now, source: source))
        }

        // Pools opened. Also raised on the very first check if the pool is already open,
        // so a monitor started late still tells you once.
        if new.status == .open, old?.status != .open {
            event(.poolsOpened, "The UK Working Holiday pool is open. \(new.evidence.first ?? "") Submit your profile as soon as you can.",
                  [FieldChange(field: "Pool status", old: old?.status.title, new: new.status.title)], key: "open")
        }

        // First invitations.
        if new.invitationsStarted, !(old?.invitationsStarted ?? false) {
            event(.invitationsStarted, "Invitations issued to date: \(uk.invitationsIssued). Check your IRCC account for an Invitation to Apply.",
                  [FieldChange(field: "Invitations issued to date", old: was?.invitationsIssued, new: uk.invitationsIssued)],
                  key: "started")
        }

        guard let was, let previous else { return events }

        // Round dates published or changed.
        var roundChanges: [FieldChange] = []
        if uk.firstRound != was.firstRound, !UKWorkingHoliday.isPlaceholder(uk.firstRound) {
            roundChanges.append(FieldChange(field: "First round of invitations", old: was.firstRound, new: uk.firstRound))
        }
        if uk.finalRound != was.finalRound, !UKWorkingHoliday.isPlaceholder(uk.finalRound) {
            roundChanges.append(FieldChange(field: "Final round of invitations", old: was.finalRound, new: uk.finalRound))
        }
        if !roundChanges.isEmpty {
            let text = roundChanges.map { "\($0.field): \($0.new)" }.joined(separator: ". ")
            event(.roundPublished, text + ".", roundChanges, key: stableHash(text))
        }

        // Quota, invitations, spots and candidates.
        let pairs: [(String, String, String)] = [
            ("Quota", was.quota, uk.quota),
            ("Invitations issued to date", was.invitationsIssued, uk.invitationsIssued),
            ("Spots available", was.spotsAvailable, uk.spotsAvailable),
            ("Candidates in the pool", was.candidatesInPool, uk.candidatesInPool),
        ]
        let statChanges = pairs.filter { $0.1 != $0.2 }.map { FieldChange(field: $0.0, old: $0.1, new: $0.2) }
        if !statChanges.isEmpty {
            let text = statChanges.map { "\($0.field): \($0.old ?? "–") → \($0.new)" }.joined(separator: "; ")
            event(.statsChanged, text, statChanges,
                  key: stableHash(pairs.map(\.2).joined(separator: "|")))
        }

        // The season notice or the season schedule changed wording.
        let oldNotice = previous.page.panels.map(\.title).joined(separator: " / ")
        let newNotice = current.page.panels.map(\.title).joined(separator: " / ")
        let oldSchedule = RoundsPageParser.meaningfulSchedule(previous.page).joined(separator: " ")
        let newSchedule = RoundsPageParser.meaningfulSchedule(current.page).joined(separator: " ")
        var programme: [FieldChange] = []
        if oldNotice != newNotice { programme.append(FieldChange(field: "Season notice", old: oldNotice, new: newNotice)) }
        if oldSchedule != newSchedule || previous.page.scheduleSeason != current.page.scheduleSeason {
            programme.append(FieldChange(field: "Season schedule",
                                         old: oldSchedule.isEmpty ? nil : oldSchedule,
                                         new: newSchedule.isEmpty ? "(no details)" : newSchedule))
        }
        if !programme.isEmpty {
            let text = programme.map { "\($0.field): \($0.new)" }.joined(separator: ". ")
            event(.programmeChange, text, programme, key: stableHash(newNotice + "|" + newSchedule),
                  source: OfficialSources.roundsPage)
        }
        return events
    }

    /// FNV-1a: a small, stable hash (Swift's own hashValue changes every run).
    public static func stableHash(_ text: String) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return String(hash, radix: 16)
    }
}
