import Foundation

// Logic the iPhone app needs that doesn't depend on SwiftUI, kept here so it
// can be tested with `swift test` alongside the monitor.

// MARK: - Cloud feed

/// Where the app reads the cloud monitor's results: the "data" branch of your
/// GitHub repository, which GitHub Actions updates every 30 minutes.
public enum CloudFeed {
    /// Accepts what you'd naturally paste and returns the folder holding status.json:
    /// - `https://github.com/you/repo` → `https://raw.githubusercontent.com/you/repo/data/`
    /// - `you/repo` → the same
    /// - a raw.githubusercontent.com address → used as it is
    public static func dataFolder(from text: String) -> URL? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while t.hasSuffix("/") { t.removeLast() }
        if t.hasSuffix(".git") { t.removeLast(4) }
        guard !t.isEmpty else { return nil }

        if t.hasPrefix("https://raw.githubusercontent.com/") {
            return URL(string: t + "/")
        }
        var path = t
        for prefix in ["https://github.com/", "http://github.com/", "github.com/"] where path.hasPrefix(prefix) {
            path = String(path.dropFirst(prefix.count))
        }
        let parts = path.split(separator: "/").map(String.init)
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        guard parts.count >= 2,
              parts[0...1].allSatisfy({ !$0.isEmpty && $0.unicodeScalars.allSatisfy(allowed.contains) })
        else { return nil }
        return URL(string: "https://raw.githubusercontent.com/\(parts[0])/\(parts[1])/data/")
    }

    public static func statusURL(in folder: URL) -> URL { folder.appendingPathComponent("status.json") }
    public static func historyURL(in folder: URL) -> URL { folder.appendingPathComponent("history.json") }
}

// MARK: - Monitor health

/// How trustworthy a monitor's latest result is, judged by its own timestamps.
public enum MonitorHealth: Equatable, Sendable {
    /// Never reported anything.
    case notSetUp
    /// Reported successfully within the expected interval.
    case healthy
    /// The last success is a bit old (GitHub's schedule often runs late).
    case delayed
    /// Nothing successful for over three hours: don't rely on it.
    case stale
    /// The latest attempt failed; the status shown is from the last success.
    case failing(String)

    /// GitHub runs the job every 30 minutes but can be up to ~30 minutes late.
    public static let delayedAfter: TimeInterval = 75 * 60
    public static let staleAfter: TimeInterval = 3 * 60 * 60

    public static func of(_ state: MonitorState?, now: Date = Date()) -> MonitorHealth {
        guard let state, state.lastAttemptAt != nil || state.lastSuccessAt != nil else { return .notSetUp }
        if let error = state.lastError { return .failing(error) }
        guard let success = state.lastSuccessAt else { return .stale }
        let age = now.timeIntervalSince(success)
        if age > staleAfter { return .stale }
        if age > delayedAfter { return .delayed }
        return .healthy
    }

    public var isTrustworthy: Bool { self == .healthy || self == .delayed }
}

// MARK: - History

public extension IECEvent {
    /// Made from local test files, not the official sources.
    var isTest: Bool { fingerprint.hasPrefix("test-") }
}

public enum HistoryMerge {
    /// Combines the cloud's and the phone's history: one line per update
    /// (matched by fingerprint, keeping the earliest detection), newest first.
    public static func merge(_ lists: [HistoryEntry]...) -> [HistoryEntry] {
        var byID: [String: HistoryEntry] = [:]
        for entry in lists.joined() {
            if var existing = byID[entry.id] {
                existing.notified = existing.notified || entry.notified
                if entry.event.detectedAt < existing.event.detectedAt {
                    existing.event = entry.event
                }
                byID[entry.id] = existing
            } else {
                byID[entry.id] = entry
            }
        }
        return byID.values.sorted {
            $0.event.detectedAt != $1.event.detectedAt ? $0.event.detectedAt > $1.event.detectedAt : $0.id < $1.id
        }
    }
}

// MARK: - Checklist

public struct ChecklistItem: Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var detail: String
    public var link: URL?
    public var stage: Stage

    public enum Stage: String, CaseIterable, Sendable {
        case prepare = "Before the pool opens"
        case pool = "In the pool"
        case invitation = "After an invitation"
    }
}

public enum Checklist {
    /// Days to submit the work permit application, counted from accepting the invitation.
    public static let workPermitDays = 20
    /// Days to accept or decline an invitation once it arrives.
    public static let invitationResponseDays = 10

    public static let items: [ChecklistItem] = [
        ChecklistItem(id: "passport", title: "Check passport validity",
                      detail: "Your work permit can't be valid for longer than your passport, so check its expiry date now.",
                      link: OfficialSources.createProfile, stage: .prepare),
        ChecklistItem(id: "ircc-account", title: "Create your IRCC secure account",
                      detail: "You'll submit your profile and receive any invitation through this account.",
                      link: OfficialSources.createProfile, stage: .prepare),
        ChecklistItem(id: "questionnaire", title: "Complete the IEC eligibility questionnaire",
                      detail: "Answer the “Come to Canada” questions to get your personal reference code for the profile.",
                      link: OfficialSources.createProfile, stage: .prepare),
        ChecklistItem(id: "employment", title: "Prepare your employment history",
                      detail: "Dates, employers and duties for your work history. Have it ready to type in.",
                      link: nil, stage: .prepare),
        ChecklistItem(id: "documents", title: "Gather supporting documents",
                      detail: "Scans of your passport and anything else the application asks for, ready to upload.",
                      link: OfficialSources.iecHome, stage: .prepare),
        ChecklistItem(id: "profile", title: "Submit your Working Holiday profile",
                      detail: "Submit it as soon as the UK Working Holiday pool opens to be included in rounds of invitations.",
                      link: OfficialSources.createProfile, stage: .pool),
        ChecklistItem(id: "police", title: "Police certificates (if required)",
                      detail: "Request these early: they can take weeks. Check the official instructions for which countries you need them from.",
                      link: OfficialSources.iecHome, stage: .pool),
        ChecklistItem(id: "ita", title: "Receive an Invitation to Apply (ITA)",
                      detail: "Watch your IRCC account. You have \(invitationResponseDays) days to accept or decline an invitation.",
                      link: OfficialSources.ukWorkingHolidayPage, stage: .invitation),
        ChecklistItem(id: "accept", title: "Accept or decline the invitation",
                      detail: "Accepting starts your \(workPermitDays)-day countdown to submit the work permit application.",
                      link: nil, stage: .invitation),
        ChecklistItem(id: "work-permit", title: "Submit the work permit application",
                      detail: "Within \(workPermitDays) days of accepting your invitation.",
                      link: OfficialSources.iecHome, stage: .invitation),
    ]

    /// The last day to submit the work permit application.
    public static func workPermitDeadline(acceptedOn date: Date, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: workPermitDays, to: calendar.startOfDay(for: date))!
    }

    /// Whole days from today until `deadline` (0 on the day itself, negative once passed).
    public static func daysLeft(until deadline: Date, now: Date = Date(), calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: deadline)).day ?? 0
    }
}
