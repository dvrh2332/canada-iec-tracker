import SwiftUI

struct DashboardView: View {
    @Environment(TrackerStore.self) private var tracker

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if tracker.isOutage { OutageBanner() }
                    StatusHero()
                    StageTracker(stage: tracker.assessment?.stage)
                    NextRoundCard()
                    FiguresCard()
                    MonitoringCard()
                    SourcesCard()
                    Text("Every status and figure here comes from the official IRCC data. Nothing is estimated.")
                        .font(.footnote).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
                .animation(.smooth, value: tracker.assessment)
            }
            .background(Color.screenBackground)
            .navigationTitle("Canada IEC Tracker")
            .refreshable { await tracker.refresh() }
        }
    }
}

// MARK: - Hero

private struct StatusHero: View {
    @Environment(TrackerStore.self) private var tracker

    var body: some View {
        let assessment = tracker.assessment
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Season \(String(OfficialSources.trackedSeason))")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(.white.opacity(0.2), in: Capsule())
                Spacer()
                Text("🍁").font(.title2)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("🇬🇧 United Kingdom").font(.headline)
                Text("Working Holiday").font(.subheadline).opacity(0.85)
            }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: assessment?.status.symbol ?? "antenna.radiowaves.left.and.right")
                    .font(.title.weight(.semibold))
                    .symbolEffect(.pulse, isActive: assessment == nil || assessment?.status == .open)
                Text(assessment?.status.title ?? "Checking…")
                    .font(.system(.largeTitle, design: .rounded).weight(.bold))
                    .contentTransition(.numericText())
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
            }
            if let reason = assessment?.evidence.first {
                Text(reason).font(.footnote).opacity(0.9).fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [.maple, .mapleDeep], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 26, style: .continuous)
        )
        .shadow(color: .maple.opacity(0.3), radius: 14, y: 6)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Stage

struct StageTracker: View {
    var stage: SeasonStage?
    @State private var pulse = false

    private let labels: [(SeasonStage, String)] = [
        (.waiting, "Waiting"), (.announced, "Announced"), (.poolOpen, "Pool open"),
        (.invitations, "Invitations"), (.closed, "Closed"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(title: "Application stage", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
            HStack(spacing: 0) {
                ForEach(labels, id: \.0) { item in
                    let reached = stage.map { item.0 <= $0 } ?? false
                    let isCurrent = item.0 == stage
                    VStack(spacing: 6) {
                        ZStack {
                            if isCurrent {
                                Circle().fill(Color.maple.opacity(0.25))
                                    .frame(width: 30, height: 30)
                                    .scaleEffect(pulse ? 1.25 : 0.9)
                                    .opacity(pulse ? 0 : 1)
                            }
                            Circle()
                                .fill(reached ? Color.maple : Color(uiColor: .tertiarySystemFill))
                                .frame(width: 18, height: 18)
                            if reached && !isCurrent {
                                Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy)).foregroundStyle(.white)
                            }
                        }
                        .frame(height: 30)
                        Text(item.1)
                            .font(.system(size: 10, weight: isCurrent ? .bold : .regular))
                            .foregroundStyle(isCurrent ? .primary : .secondary)
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .background(alignment: .top) {
                // One track behind the dots, filled up to the current stage.
                GeometryReader { geo in
                    let step = geo.size.width / CGFloat(labels.count)
                    let filled = CGFloat(stage?.rawValue ?? -1) * step
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color(uiColor: .tertiarySystemFill))
                            .frame(width: step * CGFloat(labels.count - 1))
                        Capsule().fill(Color.maple).frame(width: max(0, filled))
                    }
                    .frame(height: 3)
                    .offset(x: step / 2, y: 13.5)
                }
            }
            Text(stage?.title ?? "Waiting for the first check")
                .font(.subheadline.weight(.semibold))
        }
        .card()
        .onAppear {
            withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) { pulse = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Application stage: \(stage?.title ?? "unknown")")
    }
}

// MARK: - Next round

private struct NextRoundCard: View {
    @Environment(TrackerStore.self) private var tracker

    var body: some View {
        let uk = tracker.snapshot?.uk
        let started = tracker.assessment?.invitationsStarted ?? false
        let (label, value): (String, String?) = {
            guard let uk else { return ("First round of invitations", nil) }
            if started, !UKWorkingHoliday.isPlaceholder(uk.finalRound) { return ("Final round of invitations", uk.finalRound) }
            return ("First round of invitations", UKWorkingHoliday.isPlaceholder(uk.firstRound) ? nil : uk.firstRound)
        }()

        VStack(alignment: .leading, spacing: 8) {
            CardHeader(title: "Next invitation round", systemImage: "calendar")
            if let value {
                Text(value).font(.title3.weight(.semibold))
                Text(label + " · as published by IRCC").font(.footnote).foregroundStyle(.secondary)
            } else {
                Text("Not yet published").font(.title3.weight(.semibold))
                Text("A date appears here only once IRCC publishes it in the official data.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .card()
    }
}

// MARK: - Figures

private struct FiguresCard: View {
    @Environment(TrackerStore.self) private var tracker

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "UK Working Holiday figures", systemImage: "chart.bar.xaxis")
            if let snapshot = tracker.snapshot {
                let figures = snapshot.uk.labelledFigures.filter { !$0.label.contains("round") }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], alignment: .leading, spacing: 12) {
                    ForEach(figures, id: \.label) { figure in
                        let placeholder = UKWorkingHoliday.isPlaceholder(figure.value)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(figure.value.isEmpty ? "–" : figure.value)
                                .font(placeholder ? .subheadline.weight(.medium) : .title3.weight(.bold).monospacedDigit())
                                .foregroundStyle(placeholder ? .secondary : .primary)
                                .contentTransition(.numericText())
                            Text(figure.label).font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(Color(uiColor: .tertiarySystemFill).opacity(0.5), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
                if let date = snapshot.figuresDate {
                    Text("Official figures as of \(date)").font(.footnote).foregroundStyle(.secondary)
                }
            } else {
                Text("No successful check yet.").foregroundStyle(.secondary)
            }
        }
        .card()
    }
}

// MARK: - Monitoring

private struct MonitoringCard: View {
    @Environment(TrackerStore.self) private var tracker

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(title: "Monitoring", systemImage: "dot.radiowaves.left.and.right")
            row("Cloud monitor", health: tracker.cloudHealth, date: tracker.cloud?.lastAttemptAt,
                note: tracker.cloudFolder == nil ? "Add your GitHub repository in Settings" : tracker.cloudError)
            Divider()
            row("This iPhone", health: tracker.phoneHealth, date: tracker.phone.lastAttemptAt, note: nil)
            Divider()
            LabeledContent("Last checked") {
                Text(tracker.lastChecked.map { "\($0.date.relative)" } ?? "Never")
            }
            LabeledContent("Last successful check") {
                Text(tracker.lastSuccess?.short ?? "Never")
            }
            Button {
                Task { await tracker.refresh() }
            } label: {
                HStack {
                    if tracker.isRefreshing { ProgressView().tint(.white) } else { Image(systemName: "arrow.clockwise") }
                    Text(tracker.isRefreshing ? "Checking…" : "Check now")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(tracker.isRefreshing)
        }
        .font(.subheadline)
        .card()
    }

    private func row(_ title: String, health: MonitorHealth, date: Date?, note: String?) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Circle().fill(health.color).frame(width: 10, height: 10).padding(.top, 5)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.semibold)
                Text([health.summary, date.map { "checked \($0.relative)" }].compactMap { $0 }.joined(separator: " · "))
                    .foregroundStyle(.secondary)
                if case .failing(let error) = health {
                    Text(error).font(.caption).foregroundStyle(.orange).lineLimit(3)
                }
                if let note { Text(note).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
}

private struct OutageBanner: View {
    @Environment(TrackerStore.self) private var tracker
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "wifi.exclamationmark").font(.title3).foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 4) {
                Text("Can't reach the official site right now").font(.subheadline.weight(.semibold))
                Text(tracker.lastSuccess.map { "Showing the last successful check from \($0.short). Retrying automatically." }
                     ?? "No successful check yet. Check your connection and try again.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .card()
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(.orange.opacity(0.4)))
    }
}

// MARK: - Sources

private struct SourcesCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            CardHeader(title: "Official sources", systemImage: "checkmark.seal")
                .padding(.bottom, 6)
            source("Rounds of invitations: UK Working Holiday", OfficialSources.ukWorkingHolidayPage)
            source("Official data file (monitored)", OfficialSources.roundsData)
            source("IEC programme home", OfficialSources.iecHome)
            source("Create your IEC profile", OfficialSources.createProfile)
        }
        .card()
    }

    private func source(_ title: String, _ url: URL) -> some View {
        Link(destination: url) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.subheadline).foregroundStyle(.primary)
                    Text(url.host() ?? "").font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "arrow.up.right").font(.caption.weight(.semibold))
            }
            .padding(.vertical, 6)
        }
    }
}

#Preview { DashboardView().environment(TrackerStore()) }
