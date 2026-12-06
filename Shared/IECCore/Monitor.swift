import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking  // URLSession lives here on Linux
#endif

/// Anything that can download a URL. The real one uses URLSession; tests use a fake.
public protocol Fetching: Sendable {
    /// The body, and the address it finally came from (after redirects).
    func fetch(_ url: URL) async throws -> (data: Data, finalURL: URL?)
}

/// Downloads with URLSession, refusing errors and non-official redirects.
public struct HTTPFetcher: Fetching {
    public var timeout: TimeInterval = 30
    public init() {}

    public func fetch(_ url: URL) async throws -> (data: Data, finalURL: URL?) {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
        request.setValue("CanadaIECTracker/1.0 (personal, non-commercial; checks every 30 minutes)", forHTTPHeaderField: "User-Agent")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        // dataTask works the same on iOS, macOS and Linux.
        return try await withCheckedThrowingContinuation { continuation in
            URLSession.shared.dataTask(with: request) { data, response, error in
                if let error { return continuation.resume(throwing: error) }
                let http = response as? HTTPURLResponse
                guard let http, (200..<300).contains(http.statusCode), let data else {
                    return continuation.resume(throwing: IECDataError.http(http?.statusCode ?? 0))
                }
                continuation.resume(returning: (data, http.url))
            }.resume()
        }
    }
}

/// What the monitor remembers between checks. Saved as status.json.
public struct MonitorState: Codable, Sendable {
    public var lastAttemptAt: Date?
    public var lastSuccessAt: Date?
    public var lastError: String?
    public var consecutiveFailures: Int = 0
    public var snapshot: IECSnapshot?
    public var assessment: PoolAssessment?
    /// Fingerprints of every update already announced (newest last).
    public var sentFingerprints: [String] = []
    /// True while a "monitor is having trouble" alert is outstanding.
    public var healthAlertOpen = false
    /// Where this state came from: "cloud" or "phone".
    public var checkedBy: String?
    /// Alerts that couldn't be delivered yet; retried on every check until they go through.
    public var pendingAlerts: [IECEvent]?
    /// True when the snapshot came from local test files rather than the official sources.
    public var fromTestData: Bool?

    public init() {}
}

/// One line in the update history. Saved in history.json.
public struct HistoryEntry: Codable, Hashable, Sendable, Identifiable {
    public var id: String { event.fingerprint }
    public var event: IECEvent
    /// Whether an alert was sent (false for kinds switched off, or dry runs).
    public var notified: Bool

    public init(event: IECEvent, notified: Bool) {
        self.event = event
        self.notified = notified
    }
}

/// Runs one check: download, read, compare, confirm, de-duplicate.
public struct Monitor: Sendable {
    public var fetcher: any Fetching
    public var season: Int = OfficialSources.trackedSeason
    /// Failures in a row before a "monitor needs attention" alert (6 × 30 min = 3 hours).
    public var failureAlertThreshold = 6
    /// Only for local testing with saved files: allows non-canada.ca sources.
    /// Events from such a run are marked [TEST] and never count as verified.
    public var allowUnofficialSources = false
    public var dataURL = OfficialSources.roundsData
    public var pageURL = OfficialSources.roundsPage

    public init(fetcher: any Fetching) { self.fetcher = fetcher }

    public struct Result: Sendable {
        public var state: MonitorState
        /// New, confirmed events not announced before.
        public var newEvents: [IECEvent]
    }

    public func check(_ previous: MonitorState, now: Date = Date()) async -> Result {
        var state = previous
        state.lastAttemptAt = now

        let first: IECSnapshot
        do {
            first = try await readOfficialSources(at: now)
        } catch {
            state.consecutiveFailures += 1
            // Our own errors explain themselves; network errors get their short system wording
            // ("Could not connect to the server.") rather than the full technical dump.
            state.lastError = error is IECDataError ? "\(error)" : error.localizedDescription
            var events: [IECEvent] = []
            if state.consecutiveFailures >= failureAlertThreshold, !state.healthAlertOpen {
                state.healthAlertOpen = true
                events.append(healthEvent(
                    "The last \(state.consecutiveFailures) checks of the official IEC data failed (\(error)). Check the official page yourself until this clears.",
                    key: "down-\(Int(now.timeIntervalSince1970))", at: now))
            }
            return Result(state: state, newEvents: deduplicated(events, state: &state))
        }

        // Never compare test files with official data (in either direction): start afresh instead.
        let baseline = (previous.fromTestData ?? false) == allowUnofficialSources ? previous.snapshot : nil

        var events = ChangeDetector.events(previous: baseline, current: first, season: season)
        var current = first

        // Confirm with a second, independent download before alerting, so a
        // half-published or glitchy response can't trigger a false alarm.
        if !events.isEmpty {
            if let second = try? await readOfficialSources(at: now) {
                let confirmed = Set(ChangeDetector.events(previous: baseline, current: second, season: season).map(\.fingerprint))
                events = events.filter { confirmed.contains($0.fingerprint) }
                if events.isEmpty { current = baseline ?? second }  // didn't hold: keep the old view
                else { current = second }
            } else {
                events = []                        // couldn't confirm: try again next time
                current = baseline ?? first
            }
        }

        if state.healthAlertOpen {
            state.healthAlertOpen = false
            events.append(healthEvent("Checks of the official IEC data are working again.",
                                      key: "up-\(Int(now.timeIntervalSince1970))", at: now))
        }

        state.snapshot = current
        state.fromTestData = allowUnofficialSources ? true : nil
        state.assessment = PoolAssessor.assess(current, season: season)
        state.lastSuccessAt = now
        state.lastError = nil
        state.consecutiveFailures = 0

        if allowUnofficialSources {
            events = events.map { var e = $0; e.title = "[TEST] " + e.title; e.fingerprint = "test-" + e.fingerprint; return e }
        }
        return Result(state: state, newEvents: deduplicated(events, state: &state))
    }

    /// Downloads and reads both official documents.
    public func readOfficialSources(at date: Date) async throws -> IECSnapshot {
        async let data = fetcher.fetch(dataURL)
        async let page = fetcher.fetch(pageURL)
        let (d, p) = try await (data, page)
        if !allowUnofficialSources {
            for answer in [d, p] where !OfficialSources.isOfficial(answer.finalURL) {
                throw IECDataError.notOfficialSource(answer.finalURL?.host() ?? "unknown")
            }
        }
        return try IECSnapshot.make(data: d.data, page: p.data, at: date)
    }

    private func healthEvent(_ message: String, key: String, at date: Date) -> IECEvent {
        IECEvent(kind: .monitorHealth, title: AlertKind.monitorHealth.title, message: message, changes: [],
                 fingerprint: "\(season)-monitorHealth-\(key)", detectedAt: date, source: OfficialSources.ukWorkingHolidayPage)
    }

    /// Drops events already announced and remembers the new ones.
    private func deduplicated(_ events: [IECEvent], state: inout MonitorState) -> [IECEvent] {
        var seen = Set(state.sentFingerprints)
        let fresh = events.filter { seen.insert($0.fingerprint).inserted }
        state.sentFingerprints += fresh.map(\.fingerprint)
        if state.sentFingerprints.count > 1000 { state.sentFingerprints.removeFirst(state.sentFingerprints.count - 1000) }
        return fresh
    }
}

/// JSON coding used for status.json and history.json (ISO dates, stable key order).
public enum IECJSON {
    public static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()
    public static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
