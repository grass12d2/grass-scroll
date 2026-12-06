import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// The two ignore lists, one for auto-scroll and one for reverse scrolling, side by side in tabs.
struct IgnoredAppsView: View {
    let autoScroll: IgnoredAppList
    let reverseScrolling: IgnoredAppList

    var body: some View {
        TabView {
            IgnoredAppListView(list: autoScroll,
                               explanation: "Auto-scroll doesn't start in these apps. A middle click there works as usual.")
                .tabItem { Text("Auto-Scroll") }
            IgnoredAppListView(list: reverseScrolling,
                               explanation: "Scrolling in these apps isn't reversed and keeps the system's step size.")
                .tabItem { Text("Reverse Scrolling") }
        }
        .padding(20)
        .frame(minWidth: 460, minHeight: 380)
    }
}

/// One ignore list, with buttons to add a running app or any app, and to remove the selected ones.
struct IgnoredAppListView: View {
    @ObservedObject var list: IgnoredAppList
    let explanation: String
    @State private var selection: Set<IgnoredApp.ID> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(explanation)
                .font(.callout)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            List(selection: $selection) {
                ForEach(list.apps) { app in
                    HStack(spacing: 8) {
                        Image(nsImage: app.icon).resizable().frame(width: 20, height: 20)
                        Text(app.name)
                        Spacer()
                        Text(app.bundleIdentifier)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                    .tag(app.id)
                }
            }
            .overlay {
                if list.apps.isEmpty {
                    Text("No ignored apps").foregroundColor(.secondary)
                }
            }
            .onDeleteCommand(perform: removeSelected)
            HStack(spacing: 6) {
                Menu {
                    ForEach(runningApps, id: \.bundleIdentifier) { app in
                        Button(app.name) { list.add(app) }
                    }
                    if !runningApps.isEmpty { Divider() }
                    Button("Choose App…", action: chooseApps)
                } label: {
                    Image(systemName: "plus")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Add an app")
                Button(action: removeSelected) { Image(systemName: "minus") }
                    .disabled(selection.isEmpty)
                    .help("Remove the selected apps")
                Spacer()
            }
        }
        .padding(10)
    }

    /// Open apps with a window, not yet on the list.
    private var runningApps: [IgnoredApp] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != getpid() }
            .compactMap(IgnoredApp.init(running:))
            .filter { !list.contains($0.bundleIdentifier) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func removeSelected() {
        for identifier in selection { list.remove(identifier) }
        selection = []
    }

    private func chooseApps() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Ignore"
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            if let app = IgnoredApp(url: url) { list.add(app) }
        }
    }
}
