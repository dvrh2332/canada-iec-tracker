import SwiftUI

/// Canadian red and white, adjusted for dark mode.
extension Color {
    /// Flag red; slightly brighter in dark mode so it stays readable.
    static let maple = Color("AccentColor")
    static let mapleDeep = Color(red: 0.62, green: 0.05, blue: 0.08)
    static let cardBackground = Color(uiColor: .secondarySystemGroupedBackground)
    static let screenBackground = Color(uiColor: .systemGroupedBackground)
}

/// A rounded card, the building block of every screen.
struct CardStyle: ViewModifier {
    var padding: CGFloat = 16
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .shadow(color: .black.opacity(0.04), radius: 8, y: 2)
    }
}

extension View {
    func card(padding: CGFloat = 16) -> some View { modifier(CardStyle(padding: padding)) }
}

/// A small heading used at the top of cards.
struct CardHeader: View {
    var title: String
    var systemImage: String
    var body: some View {
        Label(title, systemImage: systemImage)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
    }
}

/// A coloured capsule, e.g. "Official source".
struct Badge: View {
    var text: String
    var systemImage: String
    var tint: Color
    var body: some View {
        Label(text, systemImage: systemImage)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .foregroundStyle(tint)
            .background(tint.opacity(0.12), in: Capsule())
    }
}

extension PoolStatus {
    var symbol: String {
        switch self {
        case .notAnnounced: "hourglass"
        case .openingSoon: "calendar.badge.clock"
        case .open: "door.left.hand.open"
        case .closed: "lock.fill"
        }
    }
}

extension AlertKind {
    var symbol: String {
        switch self {
        case .poolsOpened: "flag.fill"
        case .invitationsStarted: "envelope.open.fill"
        case .roundPublished: "bell.badge.fill"
        case .programmeChange: "exclamationmark.triangle.fill"
        case .statsChanged: "chart.bar.fill"
        case .monitorHealth: "wrench.and.screwdriver.fill"
        }
    }

    var tint: Color {
        switch self {
        case .poolsOpened, .invitationsStarted: .maple
        case .roundPublished: .blue
        case .programmeChange: .orange
        case .statsChanged: .purple
        case .monitorHealth: .gray
        }
    }
}

extension MonitorHealth {
    var color: Color {
        switch self {
        case .healthy: .green
        case .delayed: .yellow
        case .stale, .failing: .orange
        case .notSetUp: .gray
        }
    }

    var summary: String {
        switch self {
        case .healthy: "Working"
        case .delayed: "Running late"
        case .stale: "No recent check"
        case .failing: "Last check failed"
        case .notSetUp: "Not set up"
        }
    }
}

extension Date {
    /// "12 minutes ago"
    var relative: String { formatted(.relative(presentation: .named)) }
    /// "6 Dec, 21:37"
    var short: String { formatted(.dateTime.day().month(.abbreviated).hour().minute()) }
}
