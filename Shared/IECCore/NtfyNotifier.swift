import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Sends alerts through ntfy (https://ntfy.sh), a free push service with an iPhone app.
///
/// Each alert is published twice: to "<topic>-all" (subscribe to this one to get
/// everything) and to "<topic>-<kind>", e.g. "<topic>-opened", so you can choose
/// individual alert types in the ntfy app instead.
///
/// Anyone who knows the topic name can read or send to it, so it's kept secret:
/// a GitHub Actions secret, never in the code.
public struct NtfyNotifier: Sendable {
    public var server: URL
    public var topic: String

    public init(server: URL = URL(string: "https://ntfy.sh")!, topic: String) {
        self.server = server
        self.topic = topic
    }

    public func topics(for kind: AlertKind) -> [String] { ["\(topic)-all", "\(topic)-\(kind.slug)"] }

    public func send(_ event: IECEvent) async throws {
        for name in topics(for: event.kind) {
            try await publish(topic: name, title: event.title, message: event.message,
                              priority: event.kind.priority, click: event.source)
        }
    }

    /// Uses ntfy's JSON form so emoji in titles arrive intact.
    public func publish(topic: String, title: String, message: String, priority: Int, click: URL?) async throws {
        var body: [String: Any] = ["topic": topic, "title": title, "message": message,
                                   "priority": priority, "tags": ["canada"]]
        if let click { body["click"] = click.absoluteString }
        var request = URLRequest(url: server, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let status: Int = try await withCheckedThrowingContinuation { continuation in
            URLSession.shared.dataTask(with: request) { _, response, error in
                if let error { return continuation.resume(throwing: error) }
                continuation.resume(returning: (response as? HTTPURLResponse)?.statusCode ?? 0)
            }.resume()
        }
        guard (200..<300).contains(status) else { throw IECDataError.http(status) }
    }
}
