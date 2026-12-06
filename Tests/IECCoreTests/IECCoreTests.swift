import Foundation
import Testing
@testable import IECCore

// MARK: - Helpers

func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
}

/// Today's real files: everything "To be announced", 2026 season closed.
func todaysSnapshot(at date: Date = Date(timeIntervalSince1970: 1_800_000_000)) throws -> IECSnapshot {
    try IECSnapshot.make(data: fixture("selections-2026-11-06.xml"), page: fixture("rounds-page-2026-12-05.html"), at: date)
}

/// Swaps one UK Working Holiday figure in the real XML.
func ukXML(_ replacements: [String: String]) throws -> Data {
    var xml = String(decoding: try fixture("selections-2026-11-06.xml"), as: UTF8.self)
    let start = try #require(xml.range(of: #"<country location="United Kingdom" category="wh" code="gb">"#))
    let end = try #require(xml.range(of: "</country>", range: start.upperBound..<xml.endIndex))
    var block = String(xml[start.lowerBound..<end.upperBound])
    for (field, value) in replacements {
        block = block.replacingOccurrences(of: "<\(field)><![CDATA[To be announced]]></\(field)>",
                                           with: "<\(field)><![CDATA[\(value)]]></\(field)>")
    }
    xml.replaceSubrange(start.lowerBound..<end.upperBound, with: block)
    return Data(xml.utf8)
}

/// The real page with the season notice and/or schedule text changed.
func page(notice: String? = nil, schedule: String? = nil) throws -> Data {
    var html = String(decoding: try fixture("rounds-page-2026-12-05.html"), as: UTF8.self)
    if let notice { html = html.replacingOccurrences(of: "2026 IEC season is closed", with: notice) }
    if let schedule {
        html = html.replacingOccurrences(of: "<p>The numbers on this page are normally updated on Fridays.</p>",
                                         with: "<p>\(schedule)</p><p>The numbers on this page are normally updated on Fridays.</p>")
    }
    return Data(html.utf8)
}

func snapshot(xml: Data, page html: Data, at seconds: TimeInterval = 1_800_001_800) throws -> IECSnapshot {
    try IECSnapshot.make(data: xml, page: html, at: Date(timeIntervalSince1970: seconds))
}

// MARK: - Reading the official files

@Suite("Reading the official data")
struct ParsingTests {
    @Test func readsTodaysDataFile() throws {
        let file = try RoundsDataParser.parse(fixture("selections-2026-11-06.xml"))
        #expect(file.figuresDate == "November 6, 2026")
        let uk = try RoundsDataParser.ukWorkingHoliday(in: file)
        #expect(uk.countryName == "United Kingdom")
        #expect(uk.fields["quota"] == "To be announced")
        #expect(uk.fields.count == 7)
        #expect(file.records.count > 80)  // every country and category
        // Sub-programmes (e.g. Spain's ICEX Vives) are read without confusing the parser.
        #expect(file.records.contains { !$0.subcategories.isEmpty })
    }

    /// An archived copy from the 2024 season, when the UK pool was open.
    @Test func readsAnArchivedOpenSeason() throws {
        let file = try RoundsDataParser.parse(fixture("selections-2024-01-12-archived.xml"))
        let uk = UKWorkingHoliday(record: try RoundsDataParser.ukWorkingHoliday(in: file))
        #expect(file.figuresDate == "January 12, 2024")  // "&nbsp;" cleaned up
        #expect(uk.quotaNumber == 9000)
        #expect(uk.firstRound == "Week of January 8, 2024")
        #expect(uk.invitationsNumber == 1785)
        #expect(uk.spotsNumber == 7899)
        #expect(uk.candidatesNumber == 1796)
    }

    @Test func readsTheRoundsPage() throws {
        let page = try RoundsPageParser.parse(fixture("rounds-page-2026-12-05.html"))
        #expect(page.panels.map(\.title) == ["2026 IEC season is closed"])
        #expect(page.panels.first?.body.hasPrefix("The pools for the 2026 season are closed.") == true)
        #expect(page.scheduleSeason == 2027)
        #expect(page.scheduleParagraphs == ["The numbers on this page are normally updated on Fridays."])
        #expect(RoundsPageParser.meaningfulSchedule(page).isEmpty)
        #expect(page.dateModified == "2026-11-19")
    }

    @Test func refusesFilesThatAreNotTheDataFile() {
        #expect(throws: IECDataError.self) { try RoundsDataParser.parse(Data("<html>Maintenance</html>".utf8)) }
        let noUK = Data(#"<temp><chancesdate>x</chancesdate><country location="France" category="wh" code="fr"></country></temp>"#.utf8)
        #expect(throws: IECDataError.ukWorkingHolidayMissing) {
            try RoundsDataParser.ukWorkingHoliday(in: try RoundsDataParser.parse(noUK))
        }
    }

    @Test func refusesAPageWithAnUnknownLayout() {
        #expect(throws: IECDataError.self) { try RoundsPageParser.parse(Data("<html><body>Hello</body></html>".utf8)) }
    }

    @Test func numbersAndPlaceholders() {
        #expect(UKWorkingHoliday.number("9,000") == 9000)
        #expect(UKWorkingHoliday.number("To be announced") == nil)
        #expect(UKWorkingHoliday.number("Not applicable") == nil)
        #expect(UKWorkingHoliday.isPlaceholder("To be announced"))
        #expect(!UKWorkingHoliday.isPlaceholder("Week of January 8, 2024"))
    }
}

// MARK: - Pool status

@Suite("Working out the pool status")
struct AssessmentTests {
    @Test func todayIsNotAnnounced() throws {
        let a = PoolAssessor.assess(try todaysSnapshot())
        #expect(a.status == .notAnnounced)
        #expect(a.stage == .waiting)
        #expect(!a.invitationsStarted)
    }

    @Test func scheduleTextMeansOpeningSoon() throws {
        let s = try snapshot(xml: fixture("selections-2026-11-06.xml"),
                             page: page(schedule: "Pools will open on December 15, 2026."))
        #expect(PoolAssessor.assess(s).status == .openingSoon)
    }

    @Test func publishedQuotaMeansOpeningSoon() throws {
        let s = try snapshot(xml: ukXML(["quota": "7,000"]), page: fixture("rounds-page-2026-12-05.html"))
        let a = PoolAssessor.assess(s)
        #expect(a.status == .openingSoon)
        #expect(a.evidence.contains { $0.contains("7,000") })
    }

    @Test func candidatesInThePoolMeansOpen() throws {
        let s = try snapshot(xml: ukXML(["quota": "7,000", "candidates": "3,120", "invitations": "Not applicable"]),
                             page: page(notice: "2027 IEC season is open"))
        let a = PoolAssessor.assess(s)
        #expect(a.status == .open)
        #expect(a.stage == .poolOpen)
    }

    @Test func invitationsMeanTheInvitationStage() throws {
        let s = try snapshot(xml: ukXML(["candidates": "2,000", "invitations": "1,500"]), page: fixture("rounds-page-2026-12-05.html"))
        let a = PoolAssessor.assess(s)
        #expect(a.status == .open)
        #expect(a.stage == .invitations)
        #expect(a.invitationsStarted)
    }

    @Test func closedNoticeForTheTrackedSeason() throws {
        let s = try snapshot(xml: ukXML(["candidates": "0", "invitations": "7,000"]), page: page(notice: "2027 IEC season is closed"))
        #expect(PoolAssessor.assess(s).status == .closed)
    }

    /// The archived 2024 file shows an open season with invitations, when assessed for 2024.
    @Test func archivedSeasonAssessedForItsOwnYear() throws {
        let s = try snapshot(xml: fixture("selections-2024-01-12-archived.xml"), page: fixture("rounds-page-2026-12-05.html"))
        let a = PoolAssessor.assess(s, season: 2024)
        #expect(a.status == .open)
        #expect(a.invitationsStarted)
    }
}

// MARK: - Spotting changes

@Suite("Spotting changes")
struct ChangeTests {
    @Test func nothingChangedMeansNoAlerts() throws {
        #expect(ChangeDetector.events(previous: try todaysSnapshot(), current: try todaysSnapshot()).isEmpty)
    }

    @Test func firstCheckWhileWaitingSendsNothing() throws {
        #expect(ChangeDetector.events(previous: nil, current: try todaysSnapshot()).isEmpty)
    }

    @Test func poolOpening() throws {
        let opened = try snapshot(xml: ukXML(["quota": "7,000", "candidates": "450"]), page: page(notice: "2027 IEC season is open"))
        let kinds = ChangeDetector.events(previous: try todaysSnapshot(), current: opened).map(\.kind)
        #expect(kinds.contains(.poolsOpened))
        #expect(kinds.contains(.statsChanged))
        #expect(kinds.contains(.programmeChange))  // the season notice changed
        #expect(!kinds.contains(.invitationsStarted))
    }

    /// If the monitor is set up after the pool has opened, it still says so once.
    @Test func firstCheckAfterOpeningStillAlerts() throws {
        let opened = try snapshot(xml: ukXML(["candidates": "450"]), page: fixture("rounds-page-2026-12-05.html"))
        #expect(ChangeDetector.events(previous: nil, current: opened).map(\.kind) == [.poolsOpened])
    }

    @Test func firstInvitations() throws {
        let open = try snapshot(xml: ukXML(["candidates": "2,700", "invitations": "Not applicable"]), page: fixture("rounds-page-2026-12-05.html"))
        let invited = try snapshot(xml: ukXML(["candidates": "1,800", "invitations": "1,785"]), page: fixture("rounds-page-2026-12-05.html"))
        let events = ChangeDetector.events(previous: open, current: invited)
        #expect(events.map(\.kind).contains(.invitationsStarted))
        #expect(events.first { $0.kind == .invitationsStarted }?.message.contains("1,785") == true)
    }

    @Test func roundDatePublished() throws {
        let dated = try snapshot(xml: ukXML(["first": "Week of January 11, 2027"]), page: fixture("rounds-page-2026-12-05.html"))
        let events = ChangeDetector.events(previous: try todaysSnapshot(), current: dated)
        let round = try #require(events.first { $0.kind == .roundPublished })
        #expect(round.changes == [FieldChange(field: "First round of invitations", old: "To be announced", new: "Week of January 11, 2027")])
    }

    @Test func scheduleAnnouncementIsAProgrammeChange() throws {
        let announced = try snapshot(xml: fixture("selections-2026-11-06.xml"),
                                     page: page(schedule: "Pools will open on December 15, 2026."))
        let events = ChangeDetector.events(previous: try todaysSnapshot(), current: announced)
        #expect(events.map(\.kind) == [.programmeChange])
        #expect(events[0].message.contains("December 15, 2026"))
    }

    @Test func sameUpdateAlwaysGetsTheSameFingerprint() throws {
        let dated = try snapshot(xml: ukXML(["first": "Week of January 11, 2027"]), page: fixture("rounds-page-2026-12-05.html"))
        let a = ChangeDetector.events(previous: try todaysSnapshot(), current: dated)
        let b = ChangeDetector.events(previous: try todaysSnapshot(at: .distantPast), current: dated)
        #expect(a.map(\.fingerprint) == b.map(\.fingerprint))
    }
}

// MARK: - The monitor

/// Serves queued answers per URL; the last answer repeats.
final class FakeFetcher: Fetching, @unchecked Sendable {
    private let lock = NSLock()
    private var answers: [URL: [Result<Data, Error>]]
    var finalHost = "ircc.canada.ca"
    init(_ answers: [URL: [Result<Data, Error>]]) { self.answers = answers }

    func fetch(_ url: URL) async throws -> (data: Data, finalURL: URL?) {
        let answer: Result<Data, Error> = lock.withLock {
            var queue = answers[url] ?? []
            let next = queue.first ?? .failure(IECDataError.http(404))
            if queue.count > 1 { queue.removeFirst() }
            answers[url] = queue
            return next
        }
        var final = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        final.host = finalHost
        return (try answer.get(), final.url)
    }
}

@Suite("Running checks")
struct MonitorTests {
    let data = OfficialSources.roundsData, pageURL = OfficialSources.roundsPage

    func baseline() async throws -> MonitorState {
        let fetcher = FakeFetcher([data: [.success(try fixture("selections-2026-11-06.xml"))],
                                   pageURL: [.success(try fixture("rounds-page-2026-12-05.html"))]])
        let result = await Monitor(fetcher: fetcher).check(MonitorState())
        #expect(result.newEvents.isEmpty)
        return result.state
    }

    @Test func firstCheckRecordsTheBaseline() async throws {
        let state = try await baseline()
        #expect(state.lastSuccessAt != nil)
        #expect(state.assessment?.status == .notAnnounced)
        #expect(state.consecutiveFailures == 0)
    }

    @Test func confirmedOpeningIsAnnouncedOnce() async throws {
        let opened = try ukXML(["candidates": "450"])
        let fetcher = FakeFetcher([data: [.success(opened)], pageURL: [.success(try fixture("rounds-page-2026-12-05.html"))]])
        let monitor = Monitor(fetcher: fetcher)

        let first = await monitor.check(try await baseline())
        #expect(first.newEvents.map(\.kind).contains(.poolsOpened))
        #expect(first.state.assessment?.status == .open)

        let again = await monitor.check(first.state)
        #expect(again.newEvents.isEmpty)  // never twice
    }

    /// A reading from test files is never compared with official data, so returning
    /// to the real site after a test can't raise made-up "changes".
    @Test func testReadingsAreNeverABaselineForOfficialChecks() async throws {
        let opened = FakeFetcher([data: [.success(try ukXML(["candidates": "450", "quota": "7,000"]))],
                                  pageURL: [.success(try page(notice: "2027 IEC season is open"))]])
        var testMonitor = Monitor(fetcher: opened)
        testMonitor.allowUnofficialSources = true
        let afterTest = await testMonitor.check(MonitorState())
        #expect(afterTest.state.fromTestData == true)
        let allTest = afterTest.newEvents.allSatisfy { $0.isTest }
        #expect(allTest)

        let real = FakeFetcher([data: [.success(try fixture("selections-2026-11-06.xml"))],
                                pageURL: [.success(try fixture("rounds-page-2026-12-05.html"))]])
        let afterReal = await Monitor(fetcher: real).check(afterTest.state)
        #expect(afterReal.newEvents.isEmpty)               // no "quota changed" etc. from the fake baseline
        #expect(afterReal.state.fromTestData == nil)
        #expect(afterReal.state.assessment?.status == .notAnnounced)
    }

    /// A change that isn't there on the confirming download is ignored.
    @Test func unconfirmedChangeIsIgnored() async throws {
        let flicker = FakeFetcher([data: [.success(try ukXML(["candidates": "450"])), .success(try fixture("selections-2026-11-06.xml"))],
                                   pageURL: [.success(try fixture("rounds-page-2026-12-05.html"))]])
        let result = await Monitor(fetcher: flicker).check(try await baseline())
        #expect(result.newEvents.isEmpty)
        #expect(result.state.assessment?.status == .notAnnounced)
    }

    @Test func outagesAreRecordedAndReportedOnce() async throws {
        var state = try await baseline()
        let down = FakeFetcher([data: [.failure(IECDataError.http(503))], pageURL: [.failure(IECDataError.http(503))]])
        var monitor = Monitor(fetcher: down)
        monitor.failureAlertThreshold = 3
        var alerts: [IECEvent] = []
        for _ in 1...5 {
            let r = await monitor.check(state)
            state = r.state
            alerts += r.newEvents
        }
        #expect(state.consecutiveFailures == 5)
        #expect(state.lastError?.contains("503") == true)
        #expect(state.snapshot != nil)  // last good data kept
        #expect(alerts.map(\.kind) == [.monitorHealth])

        // Back up: one "working again" alert.
        monitor.fetcher = FakeFetcher([data: [.success(try fixture("selections-2026-11-06.xml"))],
                                       pageURL: [.success(try fixture("rounds-page-2026-12-05.html"))]])
        let recovered = await monitor.check(state)
        #expect(recovered.state.consecutiveFailures == 0)
        #expect(recovered.newEvents.map(\.kind) == [.monitorHealth])
    }

    @Test func answersFromOtherSitesAreRefused() async throws {
        let fetcher = FakeFetcher([data: [.success(try ukXML(["candidates": "450"]))],
                                   pageURL: [.success(try fixture("rounds-page-2026-12-05.html"))]])
        fetcher.finalHost = "evil.example.com"
        let result = await Monitor(fetcher: fetcher).check(try await baseline())
        #expect(result.newEvents.isEmpty)
        #expect(result.state.lastError?.contains("official") == true)
    }

    @Test func statusSurvivesSavingAsJSON() async throws {
        let state = try await baseline()
        let loaded = try IECJSON.decoder.decode(MonitorState.self, from: IECJSON.encoder.encode(state))
        #expect(try #require(loaded.snapshot).sameContent(as: try #require(state.snapshot)))  // times are saved to the second
        #expect(loaded.assessment == state.assessment)
    }
}
