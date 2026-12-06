// Adapted from Scroll Reverser by Nicholas Moore (Apache License 2.0), see NOTICE.

import SwiftUI
import Combine

/// The rows in the order shown, most recently used first, and a clock for the times shown.
@MainActor
final class SourcesListModel: ObservableObject {
    @Published private(set) var rows: [SourceRow] = []
    @Published private(set) var now = Date()
    private let table: SourceTable
    private var subscriptions: Set<AnyCancellable> = []
    private var clock: Timer?

    init(table: SourceTable) {
        self.table = table
    }

    func start() {
        guard clock == nil else { return }
        rows = table.rows.sorted { $0.lastSeenTime > $1.lastSeenTime }
        // New rows go at the top, and removed rows go.
        table.$rows.dropFirst().sink { [weak self] current in
            guard let self else { return }
            let kept = rows.filter { row in current.contains { $0 === row } }
            let added = current.filter { row in !kept.contains { $0 === row } }
            rows = added + kept
        }.store(in: &subscriptions)
        // A source that starts scrolling moves to the top.
        NotificationCenter.default.publisher(for: .sourceRowDidStartScrolling).sink { [weak self] note in
            guard let self, let row = note.object as? SourceRow,
                  let index = rows.firstIndex(where: { $0 === row }) else { return }
            if index > 0 { rows.insert(rows.remove(at: index), at: 0) }
            now = Date()
        }.store(in: &subscriptions)
        let clock = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                // Redraw often only while something scrolls, to show and clear its highlight.
                if self.rows.contains(where: \.isScrolling) || Date().timeIntervalSince(self.now) >= 10 { self.now = Date() }
            }
        }
        clock.tolerance = 0.05
        RunLoop.main.add(clock, forMode: .common)
        self.clock = clock
    }

    func stop() {
        subscriptions.removeAll()
        clock?.invalidate()
        clock = nil
    }

    func remove(_ row: SourceRow) { table.remove(row) }
}

struct ScrollDirectionSettingsView: View {
    @ObservedObject var reverser: ScrollReverser
    @StateObject private var list: SourcesListModel
    @State private var selection: SourceRow.ID?
    let showTestWindow: () -> Void

    init(reverser: ScrollReverser, showTestWindow: @escaping () -> Void) {
        self.reverser = reverser
        self.showTestWindow = showTestWindow
        _list = StateObject(wrappedValue: SourcesListModel(table: reverser.sourceTable))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 24) {
                Toggle("Reverse vertical scrolling", isOn: Binding(get: { reverser.reversesVertical },
                                                                   set: { reverser.setReversesVertical($0) }))
                Toggle("Reverse horizontal scrolling", isOn: Binding(get: { reverser.reversesHorizontal },
                                                                     set: { reverser.setReversesHorizontal($0) }))
            }
            .toggleStyle(.switch)
            Text("Choose the vertical and horizontal scrolling direction for each trackpad, mouse and app. Sources appear here when they scroll.")
                .font(.callout)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if !reverser.hasAccessibility {
                permissionsBox
            }

            sourcesTable
                .disabled(!reverser.isEnabled)
                .opacity(reverser.isEnabled ? 1 : 0.6)

            HStack {
                Button {
                    if let row = list.rows.first(where: { $0.id == selection }) { list.remove(row) }
                } label: {
                    Image(systemName: "minus")
                }
                .disabled(selection == nil)
                .help("Remove the selected source. It will be added again if it scrolls.")
                Spacer()
                Button("Test Scrolling…", action: showTestWindow)
            }
        }
        .padding(20)
        .frame(minWidth: 800, minHeight: 420)
        .onAppear {
            list.start()
            reverser.refreshPermissions()
        }
        .onDisappear { list.stop() }
    }

    private var permissionsBox: some View {
        GroupBox {
            VStack(spacing: 10) {
                Text("Grass Scroll needs Accessibility permission to change your scrolling.")
                    .font(.callout)
                    .foregroundColor(.secondary)
                HStack {
                    Button("Request Accessibility Permission") { reverser.requestAccessibility() }
                    Button("Open Accessibility Settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(6)
        }
    }

    private var sourcesTable: some View {
        Table(list.rows, selection: $selection) {
            TableColumn("") { row in SourceIconCell(row: row, now: list.now) }
                .width(26)
            TableColumn("Source") { row in SourceNameCell(row: row) }
                .width(min: 160, ideal: 240)
            TableColumn("Vertical") { row in
                SourceDirectionCell(row: row, axis: \.verticalMode, enabled: reverser.reversesVertical)
            }
            .width(110)
            TableColumn("Horizontal") { row in
                SourceDirectionCell(row: row, axis: \.horizontalMode, enabled: reverser.reversesHorizontal)
            }
            .width(110)
            TableColumn("Step size") { row in SourceStepSizeCell(row: row) }
                .width(110)
            TableColumn("Last used") { row in
                Text(lastUsed(row))
                    .font(.caption)
                    .foregroundColor(row.isScrolling ? .accentColor : .secondary)
            }
            .width(90)
            TableColumn("") { row in SourceInfoButton(row: row) }
                .width(26)
        }
        .overlay {
            if list.rows.isEmpty {
                Text("Start scrolling to see your devices here.")
                    .foregroundColor(.secondary)
            }
        }
        .frame(minHeight: 200)
    }

    private func lastUsed(_ row: SourceRow) -> String {
        if row.isScrolling { return "Scrolling" }
        if list.now.timeIntervalSince(row.lastSeen) < 60 { return "Just now" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: row.lastSeen, relativeTo: list.now)
    }
}

private struct SourceIconCell: View {
    @ObservedObject var row: SourceRow
    let now: Date

    var body: some View {
        Group {
            if let icon = row.appIcon {
                Image(nsImage: icon).resizable().frame(width: 18, height: 18)
            } else {
                Image(systemName: row.symbolName)
                    .foregroundColor(row.isScrolling ? .accentColor : .primary)
            }
        }
        .help(row.kindDescription)
    }
}

private struct SourceNameCell: View {
    @ObservedObject var row: SourceRow

    var body: some View {
        Text(row.displayName)
            .lineLimit(1)
            .truncationMode(.tail)
            .help(row.displayName)
    }
}

/// The direction picker for one axis of a source.
private struct SourceDirectionCell: View {
    @ObservedObject var row: SourceRow
    let axis: ReferenceWritableKeyPath<SourceRow, ScrollDirectionMode>
    /// Whether this direction is reversed at all.
    let enabled: Bool

    var body: some View {
        Picker("Scrolling", selection: Binding(get: { row[keyPath: axis] }, set: { row[keyPath: axis] = $0 })) {
            ForEach(row.directionModes, id: \.self) { Text($0.title).tag($0) }
        }
        .labelsHidden()
        .controlSize(.small)
        .disabled(!enabled)
    }
}

private struct SourceStepSizeCell: View {
    @ObservedObject var row: SourceRow

    var body: some View {
        if row.continuous {
            Text("Continuous").font(.caption).foregroundColor(.secondary)
        } else {
            HStack(spacing: 4) {
                Toggle("Step size", isOn: $row.stepSizeEnabled).labelsHidden()
                TextField("Step size", value: $row.stepSize, format: .number)
                    .frame(width: 30)
                    .multilineTextAlignment(.trailing)
                    .disabled(!row.stepSizeEnabled)
                Stepper("Step size", value: $row.stepSize, in: SourceRow.stepSizeRange)
                    .labelsHidden()
                    .disabled(!row.stepSizeEnabled)
            }
            .controlSize(.small)
            .help("Lines scrolled per step of the scroll wheel")
        }
    }
}

private struct SourceInfoButton: View {
    let row: SourceRow
    @State private var showsInfo = false

    var body: some View {
        Button { showsInfo = true } label: { Image(systemName: "gearshape") }
            .buttonStyle(.borderless)
            .help("Details and name")
            .popover(isPresented: $showsInfo, arrowEdge: .trailing) { SourceInfoView(row: row) }
    }
}

/// A source's details and name.
struct SourceInfoView: View {
    @ObservedObject var row: SourceRow

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            infoRow("Name:") {
                TextField("Name", text: Binding(get: { row.customName ?? "" },
                                                set: { row.customName = $0.isEmpty ? nil : $0 }),
                          prompt: Text(row.defaultName))
                    .frame(width: 240)
            }
            infoRow("Kind:") { value(row.kindDescription) }
            infoRow("Reported name:") { value(row.reportedName ?? "—") }
            infoRow("Identifier:") { value(row.key) }
            if let path = row.path {
                infoRow("Path:") { value(path) }
            }
            infoRow("Scrolling type:") { value(row.scrollingTypeDescription) }
            // These change with every event, without notifications, so look again often.
            TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                VStack(alignment: .leading, spacing: 6) {
                    infoRow("System direction:") { value(row.systemDirectionDescription) }
                    infoRow("Points scrolled:") {
                        value(NumberFormatter.localizedString(from: NSNumber(value: row.scrollTotal.rounded()),
                                                              number: .decimal))
                    }
                }
            }
            infoRow("First seen:") { value(Self.dateFormatter.string(from: row.firstSeen)) }
        }
        .padding(14)
    }

    private func infoRow<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
                .frame(width: 130, alignment: .trailing)
            content()
        }
    }

    private func value(_ string: String) -> some View {
        Text(string)
            .font(.caption)
            .textSelection(.enabled)
            .frame(maxWidth: 320, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}
