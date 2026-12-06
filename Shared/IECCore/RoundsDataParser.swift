import Foundation
#if canImport(FoundationXML)
import FoundationXML  // XMLParser lives here on Linux
#endif

/// One country + category from the official data file, e.g. United Kingdom – Working Holiday.
public struct CategoryRecord: Codable, Hashable, Sendable {
    public var countryName: String
    public var countryCode: String   // "gb"
    public var category: String      // "wh", "yp" or "coop"
    /// The official figures, word for word: "9,000", "Week of January 8, 2024", "To be announced"…
    public var fields: [String: String]
    /// A few categories are split into sub-programmes (e.g. Spain's ICEX Vives).
    public var subcategories: [String: [String: String]]
}

/// Everything in selections.xml.
public struct RoundsDataFile: Sendable {
    /// "November 6, 2026": the date the official figures are based on.
    public var figuresDate: String?
    public var records: [CategoryRecord]

    public func record(country: String, category: String) -> CategoryRecord? {
        records.first { $0.countryCode == country && $0.category == category }
    }
}

public enum IECDataError: Error, Equatable, CustomStringConvertible {
    case notXML(String)
    case ukWorkingHolidayMissing
    case missingField(String)
    case unexpectedPageLayout(String)
    case notOfficialSource(String)
    case http(Int)

    public var description: String {
        switch self {
        case .notXML(let reason): "The official data file couldn't be read (\(reason))."
        case .ukWorkingHolidayMissing: "The official data file has no United Kingdom – Working Holiday entry."
        case .missingField(let name): "The UK Working Holiday entry is missing “\(name)”."
        case .unexpectedPageLayout(let what): "The official page layout has changed (\(what))."
        case .notOfficialSource(let host): "The answer didn't come from an official canada.ca address (\(host))."
        case .http(let code): "The official site answered with error \(code)."
        }
    }
}

/// Reads selections.xml with a real XML parser, not text searching.
///
/// The file looks like:
///
///     <temp>
///       <chancesdate>November 6, 2026</chancesdate>
///       <country location="United Kingdom" category="wh" code="gb">
///         <quota><![CDATA[To be announced]]></quota>
///         <first>…</first> <second>…</second> <invitations>…</invitations>
///         <candidates>…</candidates> <spots>…</spots> <chances>…</chances>
///       </country>
///       …
public enum RoundsDataParser {
    /// The seven figures the official page shows for each category.
    public static let fieldNames = ["quota", "first", "second", "invitations", "candidates", "spots", "chances"]

    public static func parse(_ data: Data) throws -> RoundsDataFile {
        let delegate = Delegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse(), delegate.sawRoot else {
            let reason = parser.parserError.map { "\($0.localizedDescription)" } ?? "no <temp> root"
            throw IECDataError.notXML(reason)
        }
        return RoundsDataFile(figuresDate: delegate.figuresDate.map(clean), records: delegate.records)
    }

    /// The UK Working Holiday record, checked to have every field the page shows.
    public static func ukWorkingHoliday(in file: RoundsDataFile) throws -> CategoryRecord {
        guard let record = file.record(country: "gb", category: "wh") else {
            throw IECDataError.ukWorkingHolidayMissing
        }
        for name in fieldNames where record.fields[name] == nil {
            throw IECDataError.missingField(name)
        }
        return record
    }

    /// Tidies an official value: "January&nbsp;05,&nbsp;2024" → "January 05, 2024".
    public static func clean(_ raw: String) -> String {
        raw.replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    private final class Delegate: NSObject, XMLParserDelegate {
        var sawRoot = false
        var figuresDate: String?
        var records: [CategoryRecord] = []

        private var current: CategoryRecord?
        private var currentSub: String?
        private var subFields: [String: String] = [:]
        private var text = ""

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                    qualifiedName: String?, attributes: [String: String] = [:]) {
            text = ""
            switch name {
            case "temp":
                sawRoot = true
            case "country":
                current = CategoryRecord(
                    countryName: attributes["location"] ?? "",
                    countryCode: (attributes["code"] ?? "").lowercased(),
                    category: (attributes["category"] ?? "").lowercased(),
                    fields: [:], subcategories: [:]
                )
            case "sub":
                currentSub = attributes["txt"] ?? "Subcategory"
                subFields = [:]
            default:
                break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

        func parser(_ parser: XMLParser, foundCDATA block: Data) {
            text += String(decoding: block, as: UTF8.self)
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            switch name {
            case "chancesdate":
                figuresDate = text
            case "country":
                if let current { records.append(current) }
                current = nil
            case "sub":
                if let currentSub { current?.subcategories[currentSub] = subFields }
                currentSub = nil
            default:
                guard current != nil, RoundsDataParser.fieldNames.contains(name) else { break }
                let value = RoundsDataParser.clean(text)
                if currentSub != nil { subFields[name] = value } else { current?.fields[name] = value }
            }
            text = ""
        }
    }
}
