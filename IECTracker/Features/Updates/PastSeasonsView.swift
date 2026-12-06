import SwiftUI

/// Reads the saved copies of the official data file bundled with the app.
enum ArchiveLibrary {
    static let seasons: [SeasonSummary] = {
        let urls = Bundle.main.urls(forResourcesWithExtension: "xml", subdirectory: nil) ?? []
        let readings = urls.filter { $0.lastPathComponent.hasPrefix("archive-") }.compactMap { url in
            (try? Data(contentsOf: url)).flatMap { try? PastSeasons.reading(fileName: url.lastPathComponent, data: $0) }
        }
        return PastSeasons.summaries(readings)
    }()
}

struct PastSeasonsSection: View {
    var body: some View {
        Section {
            if ArchiveLibrary.seasons.isEmpty {
                Text("No verified past-season data available.").foregroundStyle(.secondary)
            }
            ForEach(ArchiveLibrary.seasons) { season in
                NavigationLink { SeasonDetailView(season: season) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(String(season.season)) season").font(.subheadline.weight(.semibold))
                        Text([season.quota.map { "Quota \($0)" }, season.firstRound.map { "first round \($0)" }]
                                .compactMap { $0 }.joined(separator: " · "))
                            .font(.footnote).foregroundStyle(.secondary)
                        if let latest = season.latest, UKWorkingHoliday.number(latest.uk.invitationsIssued) != nil {
                            Text("\(latest.uk.invitationsIssued) invitations issued by \(latest.figuresDate ?? "the last saved copy")")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Badge(text: "Verified · archived official data", systemImage: "checkmark.seal.fill", tint: .green)
                    }
                    .padding(.vertical, 2)
                }
            }
        } header: {
            Text("Past seasons: UK Working Holiday")
        } footer: {
            Text("Only seasons with a saved copy of the official data file are shown. Nothing here is estimated.")
        }
    }
}

struct SeasonDetailView: View {
    var season: SeasonSummary

    var body: some View {
        List {
            Section {
                fact("Quota", season.quota)
                fact("First round of invitations", season.firstRound)
                fact("Final round of invitations", season.finalRound)
                if let open = season.earliestSeenOpen {
                    fact("Pool open by", open.figuresDate, note: "Earliest saved copy listing candidates; it may have opened earlier.")
                }
                if let first = season.earliestSeenInvitations {
                    fact("Invitations issued by", first.figuresDate,
                         note: "\(first.uk.invitationsIssued) invitations in the earliest saved copy showing any.")
                }
            } header: {
                Text("As published by IRCC")
            }

            Section {
                ForEach(season.readings) { reading in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(reading.figuresDate ?? reading.capturedAt.formatted(date: .abbreviated, time: .omitted))
                            .font(.subheadline.weight(.semibold))
                        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 3) {
                            row("Invitations issued", reading.uk.invitationsIssued)
                            row("Spots available", reading.uk.spotsAvailable)
                            row("Candidates in pool", reading.uk.candidatesInPool)
                        }
                        .font(.footnote)
                        Link("View saved copy", destination: reading.archiveURL).font(.caption)
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                Text("Saved copies of the official figures")
            } footer: {
                Text("From copies of ircc.canada.ca's official data file saved by the Internet Archive's Wayback Machine. Only weeks that were saved can be shown.")
            }
        }
        .navigationTitle("\(String(season.season)) season")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func fact(_ label: String, _ value: String?, note: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            LabeledContent(label, value: value ?? "Not in saved copies")
            if let note { Text(note).font(.caption).foregroundStyle(.secondary) }
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary)
            Text(value).monospacedDigit()
        }
    }
}
