import Foundation

/// The parts of the official "Rounds of invitations" page that the data file
/// doesn't carry: the season status panel and the next season's schedule.
public struct RoundsPage: Codable, Hashable, Sendable {
    /// A boxed notice such as "2026 IEC season is closed".
    public struct Panel: Codable, Hashable, Sendable {
        public var title: String
        public var body: String
    }

    public var panels: [Panel]
    /// The season named in the "Schedule for the 2027 season" heading.
    public var scheduleSeason: Int?
    /// The paragraphs under that heading, as plain text.
    public var scheduleParagraphs: [String]
    /// The page's own "Date modified", e.g. "2026-11-19".
    public var dateModified: String?
}

/// Reads the page by its structure: GCWeb "panel" sections, the schedule
/// heading and the page-details <time> element. If none of those can be found
/// the layout has changed, and that's reported as an error rather than guessed at.
public enum RoundsPageParser {
    /// Text that's always under the schedule heading and says nothing about dates.
    static let boilerplate: Set<String> = ["The numbers on this page are normally updated on Fridays."]

    public static func parse(_ data: Data) throws -> RoundsPage {
        let html = String(decoding: data, as: UTF8.self)

        let panels = matches(of: #"<section[^>]*class="[^"]*\bpanel\b[^"]*"[^>]*>(.*?)</section>"#, in: html).map { section in
            let title = firstMatch(of: #"<h2[^>]*class="[^"]*panel-title[^"]*"[^>]*>(.*?)</h2>"#, in: section).map(plainText) ?? ""
            let body = firstMatch(of: #"<div[^>]*class="[^"]*panel-body[^"]*"[^>]*>(.*)</div>"#, in: section).map(plainText) ?? ""
            return RoundsPage.Panel(title: title, body: body)
        }.filter { !$0.title.isEmpty }

        var scheduleSeason: Int?
        var paragraphs: [String] = []
        if let heading = html.range(of: #"<h2[^>]*>\s*Schedule for the (\d{4}) season\s*</h2>"#, options: .regularExpression) {
            scheduleSeason = firstMatch(of: #"Schedule for the (\d{4}) season"#, in: String(html[heading])).flatMap { Int($0) }
            // The schedule runs until the country picker (or the next heading).
            let rest = html[heading.upperBound...]
            let end = [rest.range(of: "<!-- START - DROPDOWNS"), rest.range(of: #"<div id="dd""#), rest.range(of: "<h2")]
                .compactMap { $0?.lowerBound }.min() ?? rest.endIndex
            let block = String(rest[..<end])
            paragraphs = matches(of: #"<(?:p|li|td|th)[^>]*>(.*?)</(?:p|li|td|th)>"#, in: block)
                .map(plainText).filter { !$0.isEmpty }
        }

        let modified = firstMatch(of: #"<time[^>]*property="dateModified"[^>]*>(.*?)</time>"#, in: html).map(plainText)

        guard !panels.isEmpty || scheduleSeason != nil else {
            throw IECDataError.unexpectedPageLayout("no season notice or schedule heading found")
        }
        return RoundsPage(panels: panels, scheduleSeason: scheduleSeason, scheduleParagraphs: paragraphs, dateModified: modified)
    }

    /// Schedule paragraphs that actually say something (not the "updated on Fridays" line).
    public static func meaningfulSchedule(_ page: RoundsPage) -> [String] {
        page.scheduleParagraphs.filter { !boilerplate.contains($0) }
    }

    // MARK: - Small HTML helpers

    /// Tags removed, entities decoded, whitespace collapsed.
    static func plainText(_ html: String) -> String {
        var text = html.replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
        let entities = ["&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"",
                        "&#39;": "'", "&rsquo;": "’", "&lsquo;": "‘", "&ndash;": "–", "&mdash;": "—", "&#32;": " "]
        for (entity, char) in entities { text = text.replacingOccurrences(of: entity, with: char) }
        return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func matches(of pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators, .caseInsensitive]) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range(at: 1)) }
    }

    private static func firstMatch(of pattern: String, in text: String) -> String? {
        matches(of: pattern, in: text).first
    }
}
