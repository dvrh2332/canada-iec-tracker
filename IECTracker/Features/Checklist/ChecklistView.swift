import SwiftUI

struct ChecklistView: View {
    @Environment(ChecklistStore.self) private var checklist

    var body: some View {
        NavigationStack {
            List {
                Section {
                    DeadlineCard()
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }

                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("\(checklist.doneCount) of \(Checklist.items.count) done").font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(Double(checklist.doneCount) / Double(Checklist.items.count), format: .percent.precision(.fractionLength(0)))
                                .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        ProgressView(value: Double(checklist.doneCount), total: Double(Checklist.items.count))
                            .animation(.smooth, value: checklist.doneCount)
                    }
                    .padding(.vertical, 4)
                }

                ForEach(ChecklistItem.Stage.allCases, id: \.self) { stage in
                    Section(stage.rawValue) {
                        ForEach(Checklist.items.filter { $0.stage == stage }) { item in
                            ChecklistRow(item: item)
                        }
                        if stage == .invitation { AcceptedDateRow() }
                    }
                }
            }
            .navigationTitle("Checklist")
        }
    }
}

/// The prominent reminder, plus a countdown once you've accepted an invitation.
private struct DeadlineCard: View {
    @Environment(ChecklistStore.self) private var checklist

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("20-day deadline", systemImage: "timer")
                .font(.footnote.weight(.bold)).textCase(.uppercase).opacity(0.9)
            if let deadline = checklist.workPermitDeadline {
                let days = Checklist.daysLeft(until: deadline)
                Text(days >= 0 ? "\(days) day\(days == 1 ? "" : "s") left" : "Deadline passed")
                    .font(.system(.largeTitle, design: .rounded).weight(.bold))
                    .contentTransition(.numericText())
                Text("Submit your work permit application by \(deadline.formatted(date: .complete, time: .omitted)).")
                    .font(.subheadline)
            } else {
                Text("The clock starts when you accept your invitation, not when the pool opens.")
                    .font(.title3.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Text("After accepting an ITA you have \(Checklist.workPermitDays) days to submit your work permit application. Add the date you accepted below to see a countdown.")
                    .font(.footnote).opacity(0.9)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(.white)
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [.maple, .mapleDeep], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

private struct ChecklistRow: View {
    @Environment(ChecklistStore.self) private var checklist
    var item: ChecklistItem

    var body: some View {
        let done = checklist.isDone(item)
        HStack(alignment: .top, spacing: 12) {
            Button {
                withAnimation(.snappy) { checklist.toggle(item) }
            } label: {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(done ? Color.maple : Color.secondary)
                    .symbolEffect(.bounce, value: done)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(done ? "Mark \(item.title) as not done" : "Mark \(item.title) as done")

            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .strikethrough(done, color: .secondary)
                    .foregroundStyle(done ? .secondary : .primary)
                Text(item.detail).font(.footnote).foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    if let date = checklist.completedOn(item) {
                        Text("Done \(date.formatted(date: .abbreviated, time: .omitted))").font(.caption2).foregroundStyle(.tertiary)
                    }
                    if let link = item.link {
                        Link(destination: link) {
                            HStack(spacing: 3) { Text("Official guidance"); Image(systemName: "arrow.up.right") }.font(.caption)
                        }
                            .buttonStyle(.borderless)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}

private struct AcceptedDateRow: View {
    @Environment(ChecklistStore.self) private var checklist

    var body: some View {
        @Bindable var checklist = checklist
        let accepted = Binding(
            get: { checklist.acceptedInvitationOn != nil },
            set: { checklist.acceptedInvitationOn = $0 ? (checklist.acceptedInvitationOn ?? Date()) : nil }
        )
        Toggle("I've accepted my invitation", isOn: accepted.animation())
        if accepted.wrappedValue {
            DatePicker("Accepted on", selection: Binding(
                get: { checklist.acceptedInvitationOn ?? Date() },
                set: { checklist.acceptedInvitationOn = $0 }
            ), in: ...Date(), displayedComponents: .date)
        }
    }
}
