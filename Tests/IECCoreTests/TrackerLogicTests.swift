import Foundation
import Testing
@testable import IECCore

@Suite("App logic")
struct TrackerLogicTests {
    @Test("A pasted GitHub repo address becomes the data-branch folder")
    func cloudAddress() {
        let expected = URL(string: "https://raw.githubusercontent.com/me/iec-watch/data/")
        #expect(CloudFeed.dataFolder(from: "https://github.com/me/iec-watch") == expected)
        #expect(CloudFeed.dataFolder(from: " github.com/me/iec-watch.git/ ") == expected)
        #expect(CloudFeed.dataFolder(from: "me/iec-watch") == expected)
        #expect(CloudFeed.dataFolder(from: "https://raw.githubusercontent.com/me/iec-watch/data")?.absoluteString
                == "https://raw.githubusercontent.com/me/iec-watch/data/")
        #expect(CloudFeed.dataFolder(from: "") == nil)
        #expect(CloudFeed.dataFolder(from: "not a repo") == nil)
        #expect(CloudFeed.statusURL(in: expected!).absoluteString == "https://raw.githubusercontent.com/me/iec-watch/data/status.json")
    }

    @Test("Monitor health follows its own timestamps")
    func health() {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        var state = MonitorState()
        #expect(MonitorHealth.of(nil, now: now) == .notSetUp)
        #expect(MonitorHealth.of(state, now: now) == .notSetUp)

        state.lastAttemptAt = now; state.lastSuccessAt = now.addingTimeInterval(-20 * 60)
        #expect(MonitorHealth.of(state, now: now) == .healthy)
        state.lastSuccessAt = now.addingTimeInterval(-90 * 60)
        #expect(MonitorHealth.of(state, now: now) == .delayed)
        state.lastSuccessAt = now.addingTimeInterval(-4 * 3600)
        #expect(MonitorHealth.of(state, now: now) == .stale)
        state.lastError = "HTTP 503"
        #expect(MonitorHealth.of(state, now: now) == .failing("HTTP 503"))
        #expect(!MonitorHealth.of(state, now: now).isTrustworthy)
    }

    @Test("Cloud and phone history merge without duplicates, newest first")
    func mergeHistory() {
        func entry(_ id: String, _ t: TimeInterval, notified: Bool) -> HistoryEntry {
            HistoryEntry(event: IECEvent(kind: .statsChanged, title: "t", message: id, changes: [], fingerprint: id,
                                         detectedAt: Date(timeIntervalSince1970: t), source: OfficialSources.roundsPage),
                         notified: notified)
        }
        let cloud = [entry("a", 100, notified: true), entry("b", 300, notified: true)]
        let phone = [entry("a", 50, notified: false), entry("c", 200, notified: false)]
        let merged = HistoryMerge.merge(cloud, phone)
        #expect(merged.map(\.id) == ["b", "c", "a"])
        #expect(merged.last?.notified == true)                        // sent by the cloud
        #expect(merged.last?.event.detectedAt == Date(timeIntervalSince1970: 50))  // phone saw it first
    }

    @Test("Test alerts are recognised")
    func testEvents() {
        let e = IECEvent(kind: .poolsOpened, title: "", message: "", changes: [], fingerprint: "test-2027-poolsOpened-open",
                         detectedAt: Date(), source: OfficialSources.roundsPage)
        #expect(e.isTest)
    }

    @Test("Checklist has every step, and the 20-day clock starts on acceptance")
    func checklist() {
        #expect(Checklist.items.count == 10)
        #expect(Set(Checklist.items.map(\.id)).count == 10)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        let accepted = calendar.date(from: DateComponents(year: 2027, month: 2, day: 10, hour: 18))!
        let deadline = Checklist.workPermitDeadline(acceptedOn: accepted, calendar: calendar)
        #expect(calendar.dateComponents([.year, .month, .day], from: deadline) == DateComponents(year: 2027, month: 3, day: 2))
        #expect(Checklist.daysLeft(until: deadline, now: accepted, calendar: calendar) == 20)
        let later = calendar.date(from: DateComponents(year: 2027, month: 3, day: 2, hour: 9))!
        #expect(Checklist.daysLeft(until: deadline, now: later, calendar: calendar) == 0)
    }
}
