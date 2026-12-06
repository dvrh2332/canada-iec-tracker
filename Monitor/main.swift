import Foundation
import IECCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// The cloud monitor. GitHub Actions runs this every 30 minutes:
//
//   iec-monitor --state status.json --history history.json
//
// It reads the previous status, checks the official IEC data, sends alerts for
// confirmed new updates through ntfy, and writes the new status and history.
// The iPhone app reads those two files.
//
// Options:
//   --dry-run              check and write files, but send no alerts
//   --test-notification    send one test alert to "<topic>-all" and stop
//   --data-url / --page-url   read other files instead (local testing only;
//                          alerts are then marked [TEST])
//
// Environment:
//   NTFY_TOPIC   your secret ntfy topic name (alerts are skipped without it)
//   NTFY_SERVER  optional, defaults to https://ntfy.sh

struct Options {
    var statePath = "status.json"
    var historyPath = "history.json"
    var dryRun = false
    var testNotification = false
    var dataURL: URL?
    var pageURL: URL?

    init(_ args: [String]) {
        var i = 0
        func value() -> String { i += 1; return i < args.count ? args[i] : "" }
        while i < args.count {
            switch args[i] {
            case "--state": statePath = value()
            case "--history": historyPath = value()
            case "--dry-run": dryRun = true
            case "--test-notification": testNotification = true
            case "--data-url": dataURL = URL(string: value())
            case "--page-url": pageURL = URL(string: value())
            default: print("Unknown option \(args[i])")
            }
            i += 1
        }
    }
}

func load<T: Decodable>(_ type: T.Type, from path: String) -> T? {
    guard let data = FileManager.default.contents(atPath: path), !data.isEmpty else { return nil }
    do { return try IECJSON.decoder.decode(type, from: data) } catch {
        print("⚠️ Couldn't read \(path) (\(error)); starting fresh.")
        return nil
    }
}

func save<T: Encodable>(_ value: T, to path: String) throws {
    try IECJSON.encoder.encode(value).write(to: URL(fileURLWithPath: path), options: .atomic)
}

let options = Options(Array(CommandLine.arguments.dropFirst()))
let env = ProcessInfo.processInfo.environment
let notifier: NtfyNotifier? = env["NTFY_TOPIC"].flatMap { topic in
    let trimmed = topic.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    let server = env["NTFY_SERVER"].flatMap(URL.init(string:)) ?? URL(string: "https://ntfy.sh")!
    return NtfyNotifier(server: server, topic: trimmed)
}

if options.testNotification {
    guard let notifier else { print("Set NTFY_TOPIC first."); exit(1) }
    do {
        try await notifier.publish(topic: "\(notifier.topic)-all", title: "🇨🇦 Canada IEC Tracker test",
                                   message: "If you can read this, cloud alerts reach your iPhone.",
                                   priority: 3, click: OfficialSources.ukWorkingHolidayPage)
        print("✅ Test alert sent to \(notifier.topic)-all")
    } catch {
        print("❌ Test alert failed: \(error)")
        exit(1)
    }
    exit(0)
}

var monitor = Monitor(fetcher: HTTPFetcher())
if let url = options.dataURL { monitor.dataURL = url; monitor.allowUnofficialSources = true }
if let url = options.pageURL { monitor.pageURL = url; monitor.allowUnofficialSources = true }
if monitor.allowUnofficialSources { print("🧪 Test mode: reading non-official files; any alerts are marked [TEST].") }

var state = load(MonitorState.self, from: options.statePath) ?? MonitorState()
var history = load([HistoryEntry].self, from: options.historyPath) ?? []

let result = await monitor.check(state)
state = result.state
state.checkedBy = "cloud"

if let error = state.lastError {
    print("❌ Check failed (\(state.consecutiveFailures) in a row): \(error)")
} else if let a = state.assessment {
    print("✅ Checked. \(a.season) UK Working Holiday pool: \(a.status.title) – \(a.stage.title)")
    a.evidence.forEach { print("   • \($0)") }
}

// Send new alerts, plus any that failed to send last time.
let queue = (state.pendingAlerts ?? []) + result.newEvents
var stillPending: [IECEvent] = []
for event in queue {
    print("🔔 \(event.title)\n   \(event.message)")
    var sent = false
    if let notifier, !options.dryRun {
        do { try await notifier.send(event); sent = true; print("   → sent") }
        catch { print("   → couldn't send (\(error)); will retry next check"); stillPending.append(event) }
    } else {
        print("   → not sent (\(options.dryRun ? "dry run" : "no NTFY_TOPIC set"))")
    }
    if let index = history.firstIndex(where: { $0.id == event.fingerprint }) {
        history[index].notified = history[index].notified || sent
    } else {
        history.insert(HistoryEntry(event: event, notified: sent), at: 0)
    }
}
state.pendingAlerts = stillPending.isEmpty ? nil : stillPending
if history.count > 500 { history.removeLast(history.count - 500) }

do {
    try save(state, to: options.statePath)
    try save(history, to: options.historyPath)
    print("💾 Wrote \(options.statePath) and \(options.historyPath)")
} catch {
    print("❌ Couldn't save: \(error)")
    exit(1)
}
