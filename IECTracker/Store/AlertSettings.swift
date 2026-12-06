import Foundation

/// Which alert types are switched on. Stored in UserDefaults; every type starts on.
enum AlertSettings {
    static func key(_ kind: AlertKind) -> String { "alert.\(kind.rawValue)" }

    static func isOn(_ kind: AlertKind, defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: key(kind)) as? Bool ?? true
    }

    static let cloudRepoKey = "cloud.repository"
    static let ntfyTopicAccount = "ntfy-topic"
}
