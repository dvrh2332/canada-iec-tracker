import Foundation

/// Saves and loads JSON in the app's private Application Support folder,
/// so the last known status, history and checklist survive restarts and outages.
enum LocalFiles {
    static var folder: URL {
        let url = URL.applicationSupportDirectory.appendingPathComponent("IECTracker", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func load<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(name)) else { return nil }
        return try? IECJSON.decoder.decode(type, from: data)
    }

    static func save<T: Encodable>(_ value: T, _ name: String) {
        guard let data = try? IECJSON.encoder.encode(value) else { return }
        try? data.write(to: folder.appendingPathComponent(name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
