import SwiftUI

struct UpdatesView: View {
    @Environment(TrackerStore.self) private var tracker

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if tracker.history.isEmpty {
                        ContentUnavailableView {
                            Label("No changes yet", systemImage: "binoculars")
                        } description: {
                            Text("Each change confirmed on the official IRCC site appears here, with the time it was detected.")
                        }
                    } else {
                        ForEach(tracker.history) { entry in
                            NavigationLink { UpdateDetailView(entry: entry) } label: { UpdateRow(entry: entry) }
                        }
                    }
                } header: {
                    Text("Detected changes")
                } footer: {
                    Text("“Official source” means it was read from ircc.canada.ca and confirmed by a second download before any alert.")
                }

                PastSeasonsSection()
            }
            .navigationTitle("Updates")
            .refreshable { await tracker.refresh() }
        }
    }
}

private struct UpdateRow: View {
    var entry: HistoryEntry
    var body: some View {
        let event = entry.event
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: event.kind.symbol)
                .font(.subheadline)
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(event.kind.tint.gradient, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(event.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                Text(event.message).font(.footnote).foregroundStyle(.secondary).lineLimit(3)
                HStack(spacing: 6) {
                    VerificationBadge(event: event)
                    if entry.notified { Badge(text: "Alert sent", systemImage: "bell.fill", tint: .blue) }
                }
                Text("Detected \(event.detectedAt.short)").font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 4)
    }
}

struct VerificationBadge: View {
    var event: IECEvent
    var body: some View {
        if event.isTest {
            Badge(text: "Test", systemImage: "testtube.2", tint: .gray)
        } else if event.kind == .monitorHealth {
            Badge(text: "Monitor", systemImage: "wrench.fill", tint: .gray)
        } else {
            Badge(text: "Official source", systemImage: "checkmark.seal.fill", tint: .green)
        }
    }
}

struct UpdateDetailView: View {
    var entry: HistoryEntry
    var body: some View {
        let event = entry.event
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(event.title).font(.headline)
                    Text(event.message).font(.subheadline)
                    VerificationBadge(event: event)
                }
                .padding(.vertical, 4)
                LabeledContent("Detected", value: event.detectedAt.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Alert", value: entry.notified ? "Sent" : "Not sent")
            }
            if !event.changes.isEmpty {
                Section("What changed") {
                    ForEach(event.changes, id: \.field) { change in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(change.field).font(.subheadline.weight(.semibold))
                            if let old = change.old {
                                Text("Before: \(old)").font(.footnote).foregroundStyle(.secondary)
                            }
                            Text("Now: \(change.new)").font(.footnote)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            Section("Source") {
                Link(destination: event.source) {
                    Label(event.source.host() ?? event.source.absoluteString, systemImage: "safari")
                }
            }
        }
        .navigationTitle("Update")
        .navigationBarTitleDisplayMode(.inline)
    }
}
