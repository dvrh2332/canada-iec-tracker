import Foundation

/// The official Government of Canada addresses this app reads or links to.
///
/// Why these and not the canada.ca pages: in December 2026 the IEC pages on
/// www.canada.ca moved (the old addresses now show "Page not found"), and
/// www.canada.ca blocks automated requests. The rounds-of-invitations figures
/// actually live on ircc.canada.ca, in a structured XML file that the official
/// page itself loads. Reading that file means no guessing from page wording.
public enum OfficialSources {
    /// The data file behind the official "Rounds of invitations" page: quota,
    /// round dates, invitations, spots and candidates for every country and category.
    public static let roundsData = URL(string: "https://ircc.canada.ca/english/work/iec/selections.xml")!

    /// The official "Rounds of invitations" page (season status and schedule).
    public static let roundsPage = URL(string: "https://ircc.canada.ca/english/work/iec/selections.asp")!

    /// The same page, opened straight to United Kingdom – Working Holiday.
    public static let ukWorkingHolidayPage =
        URL(string: "https://ircc.canada.ca/english/work/iec/selections.asp?country=gb&cat=wh")!

    /// IEC home page on canada.ca (for reading, not monitored).
    public static let iecHome =
        URL(string: "https://www.canada.ca/en/immigration-refugees-citizenship/services/work-canada/iec.html")!

    /// "Create your IEC profile and get your invitation to apply".
    public static let createProfile =
        URL(string: "https://www.canada.ca/en/immigration-refugees-citizenship/services/work-canada/iec/become-candidate.html")!

    /// "Understand the ratings and numbers".
    public static let ratingsAndNumbers =
        URL(string: "https://www.canada.ca/en/immigration-refugees-citizenship/services/work-canada/iec/become-candidate/chances.html")!

    /// Only answers from these hosts count as verified.
    public static func isOfficial(_ url: URL?) -> Bool {
        guard let host = url?.host()?.lowercased(), url?.scheme == "https" else { return false }
        return host == "canada.ca" || host.hasSuffix(".canada.ca") || host.hasSuffix(".gc.ca")
    }

    /// The IEC season this app tracks.
    public static let trackedSeason = 2027
}
