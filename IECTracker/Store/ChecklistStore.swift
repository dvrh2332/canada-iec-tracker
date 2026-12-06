import Foundation
import Observation

/// Your progress through the application steps, saved on the iPhone.
@MainActor @Observable
final class ChecklistStore {
    struct Saved: Codable {
        var completed: [String: Date] = [:]
        var acceptedInvitationOn: Date?
    }

    private(set) var saved: Saved
    private let fileName = "checklist.json"

    init() {
        saved = LocalFiles.load(Saved.self, fileName) ?? Saved()
    }

    func isDone(_ item: ChecklistItem) -> Bool { saved.completed[item.id] != nil }
    func completedOn(_ item: ChecklistItem) -> Date? { saved.completed[item.id] }

    func toggle(_ item: ChecklistItem) {
        if saved.completed[item.id] == nil { saved.completed[item.id] = Date() } else { saved.completed[item.id] = nil }
        if item.id == "accept", saved.completed[item.id] == nil { saved.acceptedInvitationOn = nil }
        persist()
    }

    var doneCount: Int { Checklist.items.filter(isDone).count }

    var acceptedInvitationOn: Date? {
        get { saved.acceptedInvitationOn }
        set {
            saved.acceptedInvitationOn = newValue
            if newValue != nil, saved.completed["accept"] == nil { saved.completed["accept"] = newValue }
            persist()
        }
    }

    var workPermitDeadline: Date? { acceptedInvitationOn.map { Checklist.workPermitDeadline(acceptedOn: $0) } }

    private func persist() { LocalFiles.save(saved, fileName) }
}
