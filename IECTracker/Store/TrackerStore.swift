import Foundation
import Observation
import BackgroundTasks

/// Everything the screens show about the pool, from two independent sources:
///
/// 1. **The cloud monitor** (GitHub Actions, every 30 minutes, even when the
///    iPhone is off). The app downloads its status.json and history.json.
/// 2. **This iPhone's own check** of the official IRCC files, whenever the app
///    is opened, refreshed, or woken by iOS in the background.
///
/// Whichever has the most recent successful check is shown.
@MainActor @Observable
final class TrackerStore {
    enum Source: String { case cloud = "Cloud monitor", phone = "This iPhone" }

    private(set) var cloud: MonitorState?
    private(set) var cloudHistory: [HistoryEntry] = []
    /// When the app last managed to download the cloud files.
    private(set) var cloudDownloadedAt: Date?
    private(set) var cloudError: String?

    private(set) var phone: MonitorState
    private(set) var phoneHistory: [HistoryEntry]

    private(set) var isRefreshing = false

    static let backgroundTaskID = "com.gpc59dp3rg.IECTracker.refresh"

    init() {
        phone = LocalFiles.load(MonitorState.self, "phone-status.json") ?? MonitorState()
        phoneHistory = LocalFiles.load([HistoryEntry].self, "phone-history.json") ?? []
        cloud = LocalFiles.load(MonitorState.self, "cloud-status.json")
        cloudHistory = LocalFiles.load([HistoryEntry].self, "cloud-history.json") ?? []
    }

    // MARK: - What the screens show

    var cloudFolder: URL? {
        #if DEBUG
        if let test = UserDefaults.standard.string(forKey: "IECTestCloud") { return URL(string: test) }
        #endif
        return CloudFeed.dataFolder(from: UserDefaults.standard.string(forKey: AlertSettings.cloudRepoKey) ?? "")
    }

    var cloudHealth: MonitorHealth { cloudFolder == nil ? .notSetUp : MonitorHealth.of(cloud) }
    var phoneHealth: MonitorHealth { MonitorHealth.of(phone) }

    /// The freshest successful reading, and who made it.
    var current: (state: MonitorState, source: Source)? {
        let candidates: [(MonitorState, Source)] = [(cloud, .cloud), (phone, .phone)]
            .compactMap { state, source in state.flatMap { $0.assessment == nil ? nil : ($0, source) } }
        return candidates.max { ($0.0.lastSuccessAt ?? .distantPast) < ($1.0.lastSuccessAt ?? .distantPast) }
            .map { (state: $0.0, source: $0.1) }
    }

    var assessment: PoolAssessment? { current?.state.assessment }
    var snapshot: IECSnapshot? { current?.state.snapshot }
    var lastSuccess: Date? { current?.state.lastSuccessAt }

    /// The most recent attempt by either source, successful or not.
    var lastChecked: (date: Date, source: Source)? {
        [(cloud?.lastAttemptAt, Source.cloud), (phone.lastAttemptAt, Source.phone)]
            .compactMap { date, source in date.map { (date: $0, source: source) } }
            .max { $0.date < $1.date }
    }

    /// True when neither source has managed a successful check recently.
    var isOutage: Bool {
        guard let lastSuccess else { return phone.lastError != nil }
        return Date().timeIntervalSince(lastSuccess) > MonitorHealth.staleAfter
            || (phone.lastError != nil && !cloudHealth.isTrustworthy)
    }

    var history: [HistoryEntry] { HistoryMerge.merge(cloudHistory, phoneHistory) }

    // MARK: - Refreshing

    /// Downloads the cloud results and checks the official site from the phone, at the same time.
    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        await loadCloud()
        await checkFromPhone()
    }

    func loadCloud() async {
        guard let folder = cloudFolder else { cloudError = nil; return }
        let fetcher = PlainFetcher()
        do {
            let statusData = try await fetcher.get(CloudFeed.statusURL(in: folder))
            let state = try IECJSON.decoder.decode(MonitorState.self, from: statusData)
            let history = (try? await fetcher.get(CloudFeed.historyURL(in: folder)))
                .flatMap { try? IECJSON.decoder.decode([HistoryEntry].self, from: $0) } ?? cloudHistory
            cloud = state
            cloudHistory = history
            cloudDownloadedAt = Date()
            cloudError = nil
            LocalFiles.save(state, "cloud-status.json")
            LocalFiles.save(history, "cloud-history.json")
        } catch let error as DecodingError {
            cloudError = "The cloud status file couldn't be read (\(error.localizedDescription))."
        } catch IECDataError.http(404) {
            cloudError = "No status found at that address yet. Has the GitHub workflow run at least once?"
        } catch {
            cloudError = "Couldn't download the cloud status: \(error.localizedDescription)"
        }
    }

    /// Checks the official IRCC files directly, alerting for anything the cloud hasn't already announced.
    func checkFromPhone() async {
        var state = phone
        if let cloud {
            // Don't repeat what the cloud has already told you…
            state.sentFingerprints = Array(Set(state.sentFingerprints).union(cloud.sentFingerprints)).sorted()
            // …and compare against its reading if that's newer than ours.
            if (cloud.lastSuccessAt ?? .distantPast) > (state.lastSuccessAt ?? .distantPast), let snapshot = cloud.snapshot {
                state.snapshot = snapshot
                state.fromTestData = cloud.fromTestData
            }
        }
        var monitor = Monitor(fetcher: HTTPFetcher())
        #if DEBUG
        // Test builds only: `-IECTestData http://127.0.0.1:8765/` reads saved files from a
        // local server instead of canada.ca. Alerts from them are marked [TEST].
        if let test = UserDefaults.standard.string(forKey: "IECTestData").flatMap(URL.init(string:)) {
            monitor.dataURL = test.appendingPathComponent("selections.xml")
            monitor.pageURL = test.appendingPathComponent("selections.asp")
            monitor.allowUnofficialSources = true
        }
        #endif
        let result = await monitor.check(state)
        phone = result.state
        phone.checkedBy = "phone"
        phone.pendingAlerts = nil

        for event in result.newEvents {
            let posted = await LocalNotifier.post(event)
            phoneHistory.insert(HistoryEntry(event: event, notified: posted), at: 0)
        }
        if phoneHistory.count > 500 { phoneHistory.removeLast(phoneHistory.count - 500) }
        LocalFiles.save(phone, "phone-status.json")
        LocalFiles.save(phoneHistory, "phone-history.json")
    }

    // MARK: - Background refresh (a bonus; iOS decides when, the cloud monitor is the dependable path)

    func backgroundRefresh() async {
        scheduleBackgroundRefresh()
        await refresh()
    }

    nonisolated func scheduleBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: Self.backgroundTaskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
}

/// A plain download for the cloud files (they're on GitHub, not canada.ca, so
/// HTTPFetcher's official-site rules don't apply). Skips caches so it's fresh.
struct PlainFetcher {
    func get(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 20)
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw IECDataError.http(status) }
        return data
    }
}
