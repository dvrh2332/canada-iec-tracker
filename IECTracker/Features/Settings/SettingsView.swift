import SwiftUI
import UserNotifications

struct SettingsView: View {
    @Environment(TrackerStore.self) private var tracker
    @AppStorage(AlertSettings.cloudRepoKey) private var repository = ""
    @State private var topic = Keychain.read(AlertSettings.ntfyTopicAccount) ?? ""
    @State private var permission: UNAuthorizationStatus = .notDetermined
    @State private var message: String?
    @State private var copied: String?

    var body: some View {
        NavigationStack {
            Form {
                cloudSection
                alertsSection
                ntfySection
                permissionSection
                aboutSection
            }
            .navigationTitle("Settings")
            .task { permission = await LocalNotifier.authorizationStatus() }
            .alert("Canada IEC Tracker", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK") {}
            } message: { Text(message ?? "") }
        }
    }

    // MARK: Cloud monitor

    private var cloudSection: some View {
        Section {
            TextField("you/canada-iec-tracker", text: $repository)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .onSubmit { Task { await tracker.loadCloud() } }
            if !repository.isEmpty && CloudFeed.dataFolder(from: repository) == nil {
                Text("That doesn't look like a GitHub repository. Use “username/repository”.")
                    .font(.footnote).foregroundStyle(.orange)
            }
            HStack {
                Circle().fill(tracker.cloudHealth.color).frame(width: 9, height: 9)
                Text(tracker.cloudHealth.summary)
                Spacer()
                if let date = tracker.cloud?.lastSuccessAt {
                    Text(date.relative).foregroundStyle(.secondary)
                }
            }
            .font(.subheadline)
            if let error = tracker.cloudError {
                Text(error).font(.footnote).foregroundStyle(.orange)
            }
            Button("Check connection") { Task { await tracker.loadCloud() } }
        } header: {
            Text("Cloud monitor")
        } footer: {
            Text("The GitHub repository that runs the monitor every 30 minutes. The app reads its results from the repository's “data” branch.")
        }
    }

    // MARK: Alerts

    private var alertsSection: some View {
        Section {
            ForEach(AlertKind.allCases) { kind in
                AlertToggle(kind: kind)
            }
        } header: {
            Text("Alerts from this iPhone")
        } footer: {
            Text("These control the notifications this app posts when the iPhone's own checks find an update. Cloud alerts come through the ntfy app; to choose which of those you get, see below.")
        }
    }

    // MARK: ntfy

    private var ntfySection: some View {
        Section {
            SecureField("Your private ntfy topic", text: $topic)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onChange(of: topic) { _, value in
                    Keychain.write(value.trimmingCharacters(in: .whitespacesAndNewlines), AlertSettings.ntfyTopicAccount)
                }
            if !cleanTopic.isEmpty {
                copyRow("Everything (recommended)", "\(cleanTopic)-all")
                DisclosureGroup("Only some alert types") {
                    ForEach(AlertKind.allCases) { kind in
                        copyRow(kind.settingName, "\(cleanTopic)-\(kind.slug)")
                    }
                }
                Button("Send a test alert through ntfy") { Task { await sendNtfyTest() } }
            }
        } header: {
            Text("Cloud alerts (ntfy)")
        } footer: {
            Text("""
            Cloud alerts reach you even when this app is closed. In the free ntfy app, tap + and subscribe to “<topic>-all”, or to the individual topics for just the alert types you want. \
            The topic is stored in this iPhone's Keychain. Keep it private: anyone who knows it can read your alerts.
            """)
        }
    }

    private var cleanTopic: String { topic.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func copyRow(_ title: String, _ value: String) -> some View {
        Button {
            UIPasteboard.general.string = value
            withAnimation { copied = value }
        } label: {
            HStack {
                Text(title).foregroundStyle(.primary)
                Spacer()
                Label(copied == value ? "Copied" : "Copy topic",
                      systemImage: copied == value ? "checkmark" : "doc.on.doc")
                    .font(.caption)
            }
        }
    }

    private func sendNtfyTest() async {
        let notifier = NtfyNotifier(topic: cleanTopic)
        do {
            try await notifier.publish(topic: "\(cleanTopic)-all", title: "🇨🇦 Canada IEC Tracker test",
                                       message: "Sent from the app. If this arrived in ntfy, cloud alerts will reach you.",
                                       priority: 3, click: OfficialSources.ukWorkingHolidayPage)
            message = "Test sent. It should appear in the ntfy app within a few seconds if you're subscribed to the “-all” topic."
        } catch {
            message = "Couldn't send the test: \(error.localizedDescription)"
        }
    }

    // MARK: Permission

    private var permissionSection: some View {
        Section {
            HStack {
                Text("Notifications")
                Spacer()
                Text(permissionText).foregroundStyle(.secondary)
            }
            if permission == .notDetermined {
                Button("Allow notifications") {
                    Task { await LocalNotifier.requestPermission(); permission = await LocalNotifier.authorizationStatus() }
                }
            } else if permission == .denied {
                Button("Open iPhone Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            } else {
                Button("Send a test notification from this iPhone") {
                    Task {
                        let ok = await LocalNotifier.postTest()
                        message = ok ? "A test notification will appear in a few seconds." : "iOS didn't accept the test notification."
                    }
                }
            }
        } header: {
            Text("This iPhone")
        } footer: {
            Text("iOS also checks in the background now and then, but it decides when (often hours apart). The cloud monitor is what makes alerts reliable.")
        }
    }

    private var permissionText: String {
        switch permission {
        case .authorized, .provisional, .ephemeral: "Allowed"
        case .denied: "Off"
        default: "Not asked yet"
        }
    }

    // MARK: About

    private var aboutSection: some View {
        Section("About") {
            LabeledContent("Tracking", value: "\(String(OfficialSources.trackedSeason)) · UK · Working Holiday")
            LabeledContent("Data source", value: "ircc.canada.ca")
            Link("Official rounds of invitations page", destination: OfficialSources.ukWorkingHolidayPage)
            Text("Not affiliated with the Government of Canada. Always confirm on the official site before acting.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

private struct AlertToggle: View {
    var kind: AlertKind
    @AppStorage private var isOn: Bool

    init(kind: AlertKind) {
        self.kind = kind
        _isOn = AppStorage(wrappedValue: true, AlertSettings.key(kind))
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(kind.settingName)
                    Text(kind.title).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            } icon: {
                Image(systemName: kind.symbol).foregroundStyle(kind.tint)
            }
        }
    }
}
