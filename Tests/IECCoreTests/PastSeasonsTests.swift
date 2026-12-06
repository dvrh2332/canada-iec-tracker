import Foundation
import Testing
@testable import IECCore

@Suite("Past seasons")
struct PastSeasonsTests {
    func readings() throws -> [ArchivedReading] {
        [try PastSeasons.reading(fileName: "archive-20240118110528.xml", data: fixture("selections-2024-01-12-archived.xml")),
         try PastSeasons.reading(fileName: "archive-20240111010436.xml", data: fixture("selections-2024-01-05-archived.xml"))]
    }

    @Test("Archived copies are read exactly as IRCC published them")
    func reading() throws {
        let r = try readings()[1]
        #expect(r.season == 2024)
        #expect(r.figuresDate == "January 05, 2024")
        #expect(r.uk.quota == "9,000")
        #expect(r.uk.candidatesInPool == "2,695")
        #expect(r.archiveURL.absoluteString == "https://web.archive.org/web/20240111010436/https://ircc.canada.ca/english/work/iec/selections.xml")
    }

    @Test("A season summary reports the earliest copies showing the pool open and invitations")
    func summary() throws {
        let seasons = PastSeasons.summaries(try readings())
        #expect(seasons.map(\.season) == [2024])
        let s = try #require(seasons.first)
        #expect(s.readings.map(\.figuresDate) == ["January 05, 2024", "January 12, 2024"])
        #expect(s.quota == "9,000")
        #expect(s.firstRound == "Week of January 8, 2024")
        #expect(s.finalRound == nil)                                     // still "To be announced"
        #expect(s.earliestSeenOpen?.figuresDate == "January 05, 2024")
        #expect(s.earliestSeenInvitations?.figuresDate == "January 12, 2024")
        #expect(s.earliestSeenInvitations?.uk.invitationsIssued == "1,785")
    }

    @Test("A season only saved late on gives totals but no misleading “open by” date")
    func lateCopyOnly() throws {
        let r = try PastSeasons.reading(fileName: "archive-20250801230316.xml", data: fixture("selections-2025-08-01-archived.xml"))
        let s = try #require(PastSeasons.summaries([r]).first)
        #expect(s.season == 2025)
        #expect(s.quota == "9,660")
        #expect(s.firstRound == "Week of January 13, 2025")
        #expect(s.latest?.uk.invitationsIssued == "15,604")
        #expect(s.earliestSeenOpen == nil)
        #expect(s.earliestSeenInvitations == nil)
    }

    @Test("Copies that don't name a season, and the tracked season, are left out")
    func exclusions() throws {
        let today = try PastSeasons.reading(fileName: "archive-20261106000000.xml", data: fixture("selections-2026-11-06.xml"))
        #expect(today.season == nil)                                     // everything "To be announced"
        #expect(PastSeasons.summaries([today]).isEmpty)
        #expect(PastSeasons.summaries(try readings(), excluding: 2024).isEmpty)
    }
}
