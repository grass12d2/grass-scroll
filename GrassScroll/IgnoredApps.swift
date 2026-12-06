import AppKit
import Combine

/// An app on an ignore list, found by its bundle identifier.
struct IgnoredApp: Hashable, Identifiable {
    let bundleIdentifier: String
    var name: String
    var path: String?

    var id: String { bundleIdentifier }

    init(bundleIdentifier: String, name: String, path: String?) {
        self.bundleIdentifier = bundleIdentifier
        self.name = name
        self.path = path
    }

    /// The app bundle at a URL, or nil if it isn't one.
    init?(url: URL) {
        guard let bundle = Bundle(url: url), let identifier = bundle.bundleIdentifier else { return nil }
        let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? url.deletingPathExtension().lastPathComponent
        self.init(bundleIdentifier: identifier, name: name, path: url.path)
    }

    init?(running app: NSRunningApplication) {
        guard let identifier = app.bundleIdentifier else { return nil }
        self.init(bundleIdentifier: identifier, name: app.localizedName ?? identifier, path: app.bundleURL?.path)
    }

    fileprivate init?(dictionary: [String: Any]) {
        guard let identifier = dictionary["BundleIdentifier"] as? String, !identifier.isEmpty else { return nil }
        self.init(bundleIdentifier: identifier, name: dictionary["Name"] as? String ?? identifier,
                  path: dictionary["Path"] as? String)
    }

    fileprivate var dictionary: [String: Any] {
        var dictionary: [String: Any] = ["BundleIdentifier": bundleIdentifier, "Name": name]
        dictionary["Path"] = path
        return dictionary
    }

    var icon: NSImage {
        if let path, FileManager.default.fileExists(atPath: path) { return NSWorkspace.shared.icon(forFile: path) }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSWorkspace.shared.icon(for: .application)
    }
}

/// A saved list of apps that a feature leaves alone, sorted by name.
@MainActor
final class IgnoredAppList: ObservableObject {
    let defaultsKey: String
    @Published private(set) var apps: [IgnoredApp] = []
    private var identifiers: Set<String> = []
    private let defaults: UserDefaults

    init(defaultsKey: String, defaults: UserDefaults = .standard) {
        self.defaultsKey = defaultsKey
        self.defaults = defaults
        let saved = defaults.array(forKey: defaultsKey) as? [[String: Any]] ?? []
        set(saved.compactMap(IgnoredApp.init(dictionary:)))
    }

    var isEmpty: Bool { identifiers.isEmpty }

    func contains(_ bundleIdentifier: String?) -> Bool {
        guard let bundleIdentifier else { return false }
        return identifiers.contains(bundleIdentifier)
    }

    func add(_ app: IgnoredApp) {
        guard !identifiers.contains(app.bundleIdentifier) else { return }
        set(apps + [app])
        save()
    }

    func remove(_ bundleIdentifier: String) {
        guard identifiers.contains(bundleIdentifier) else { return }
        set(apps.filter { $0.bundleIdentifier != bundleIdentifier })
        save()
    }

    private func set(_ list: [IgnoredApp]) {
        var seen: Set<String> = []
        apps = list.filter { seen.insert($0.bundleIdentifier).inserted }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        identifiers = seen
    }

    private func save() {
        defaults.set(apps.map(\.dictionary), forKey: defaultsKey)
    }
}

/// Finds the app that owns the window under a point, which is the app a click or scroll there goes to.
enum WindowOwner {
    /// The process owning the frontmost window at a point in global display coordinates (top left
    /// origin), leaving out this process's own windows, such as the auto-scroll mark.
    static func processIdentifier(at point: CGPoint) -> pid_t? {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                       kCGNullWindowID) as? [[String: Any]] else { return nil }
        let ownPID = getpid()
        for window in windows {
            guard let pid = window[kCGWindowOwnerPID as String] as? pid_t, pid != ownPID,
                  (window[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let boundsDictionary = window[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDictionary),
                  bounds.contains(point) else { continue }
            return pid
        }
        return nil
    }

    static func bundleIdentifier(at point: CGPoint) -> String? {
        processIdentifier(at: point).flatMap { NSRunningApplication(processIdentifier: $0)?.bundleIdentifier }
    }
}

/// The app under the pointer for scroll events, which come many times a second: the window list is
/// read again only when the pointer moves or a moment has passed.
@MainActor
final class TargetAppCache {
    private static let lifetime: CFTimeInterval = 0.5
    private var point = CGPoint(x: CGFloat.nan, y: .nan)
    private var time: CFAbsoluteTime = 0
    private var identifier: String?

    func bundleIdentifier(at point: CGPoint) -> String? {
        let now = CFAbsoluteTimeGetCurrent()
        if point == self.point && now - time < Self.lifetime { return identifier }
        self.point = point
        time = now
        identifier = WindowOwner.bundleIdentifier(at: point)
        return identifier
    }
}
