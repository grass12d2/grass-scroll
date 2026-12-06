// Adapted from Scroll Reverser by Nicholas Moore (Apache License 2.0), see NOTICE.

import Foundation
import Combine

/// What to do with a source's scrolling direction. Natural and Classic are for sources whose events
/// come from HID devices, where the system says whether it applied natural scrolling. Events posted
/// by apps don't say, so those sources are just Reversed or not.
enum ScrollDirectionMode: Int, CaseIterable {
    case unchanged = 0     // as the system delivers it
    case natural
    case classic
    case reversed
    // 4 was "Match vertical" for horizontal scrolling; saved rows with it take the vertical mode.

    var title: String {
        switch self {
        case .unchanged: "Unchanged"
        case .natural: "Natural"
        case .classic: "Classic"
        case .reversed: "Reversed"
        }
    }

    /// Whether the mode reverses an event.
    func reverses(natural: Bool) -> Bool {
        self == .reversed || (self == .natural && !natural) || (self == .classic && natural)
    }
}

/// How to change one scroll event.
struct SourceAdjustment: Equatable {
    var reverseVertical: Bool
    var reverseHorizontal: Bool
    /// Lines per wheel step, or 0 to leave steps as macOS delivers them.
    var stepSize: Int
}

extension Notification.Name {
    /// Posted, with the row as the object, when a source starts scrolling.
    static let sourceRowDidStartScrolling = Notification.Name("GrassScrollSourceRowDidStartScrolling")
}

/// The settings and history for one source. Settings changes are saved automatically.
@MainActor
final class SourceRow: ObservableObject, Identifiable {
    static let stepSizeRange = 1...30
    /// A source counts as scrolling for this long after its last event.
    static let scrollingInterval: CFTimeInterval = 0.25

    nonisolated var id: String { key }
    nonisolated let key: String
    let kind: ScrollSourceKind
    let category: ScrollSourceCategory
    /// Whether the source scrolls continuously, like a trackpad, rather than in steps, like a wheel.
    let continuous: Bool
    var hasDeviceDirection: Bool { kind.hasDeviceDirection }
    weak var table: SourceTable?

    @Published private(set) var reportedName: String? { didSet { table?.rowSettingsDidChange() } }
    @Published private(set) var path: String? { didSet { table?.rowSettingsDidChange() } }
    /// The user's name for the source, or nil (or empty) to use the reported one.
    @Published var customName: String? { didSet { table?.rowSettingsDidChange() } }
    @Published var verticalMode: ScrollDirectionMode { didSet { table?.rowSettingsDidChange() } }
    /// Set apart from vertical, with the same choices.
    @Published var horizontalMode: ScrollDirectionMode { didSet { table?.rowSettingsDidChange() } }
    @Published var stepSizeEnabled: Bool { didSet { table?.rowSettingsDidChange() } }
    /// Lines per wheel step. Clamped to stepSizeRange when used.
    @Published var stepSize: Int { didSet { table?.rowSettingsDidChange() } }
    @Published private(set) var seenNatural = false
    @Published private(set) var seenClassic = false

    let firstSeen: Date
    // Changed on every event, so not published: views read them on a timer.
    private(set) var lastSeenTime: CFAbsoluteTime
    private(set) var scrollTotal: Double = 0
    /// Whether the system delivered the most recent event with natural scrolling applied.
    private(set) var lastNatural = false

    var lastSeen: Date { Date(timeIntervalSinceReferenceDate: lastSeenTime) }
    var isScrolling: Bool { CFAbsoluteTimeGetCurrent() - lastSeenTime < Self.scrollingInterval }

    /// Defaults, both directions: trackpads natural, other devices classic, and apps unchanged.
    /// Wheels scroll 3 lines a step.
    init(source: ScrollSource, table: SourceTable?) {
        self.table = table
        key = source.key
        kind = source.kind
        category = source.category
        continuous = source.continuous
        reportedName = source.name
        path = source.path
        let mode: ScrollDirectionMode = !source.kind.hasDeviceDirection ? .unchanged
            : source.category == .trackpad ? .natural : .classic
        verticalMode = mode
        horizontalMode = mode
        stepSizeEnabled = true
        stepSize = 3
        lastSeenTime = CFAbsoluteTimeGetCurrent()
        firstSeen = Date(timeIntervalSinceReferenceDate: lastSeenTime)
    }

    /// A saved row, or nil if the saved data is unusable.
    init?(key: String, dictionary: [String: Any], table: SourceTable?) {
        guard let kindValue = dictionary[Keys.kind] as? Int, let kind = ScrollSourceKind(rawValue: kindValue),
              let categoryValue = dictionary[Keys.category] as? Int,
              let category = ScrollSourceCategory(rawValue: categoryValue) else { return nil }
        self.table = table
        self.key = key
        self.kind = kind
        self.category = category
        continuous = dictionary[Keys.continuous] as? Bool ?? false
        reportedName = ScrollSource.stringValue(dictionary[Keys.reportedName])
        path = ScrollSource.stringValue(dictionary[Keys.path])
        customName = ScrollSource.stringValue(dictionary[Keys.customName])
        let vertical = (dictionary[Keys.verticalMode] as? Int).flatMap(ScrollDirectionMode.init) ?? .unchanged
        let horizontal = (dictionary[Keys.horizontalMode] as? Int).flatMap(ScrollDirectionMode.init)
        verticalMode = vertical
        horizontalMode = horizontal.map { kind.hasDeviceDirection || $0 == .reversed ? $0 : .unchanged } ?? vertical
        stepSizeEnabled = dictionary[Keys.stepSizeEnabled] as? Bool ?? true
        stepSize = min(max(dictionary[Keys.stepSize] as? Int ?? 3, Self.stepSizeRange.lowerBound),
                       Self.stepSizeRange.upperBound)
        let lastSeen = dictionary[Keys.lastSeen] as? Date ?? Date()
        lastSeenTime = lastSeen.timeIntervalSinceReferenceDate
        firstSeen = dictionary[Keys.firstSeen] as? Date ?? lastSeen
        scrollTotal = dictionary[Keys.scrollTotal] as? Double ?? 0
        seenNatural = dictionary[Keys.seenNatural] as? Bool ?? false
        seenClassic = dictionary[Keys.seenClassic] as? Bool ?? false
        lastNatural = dictionary[Keys.lastNatural] as? Bool ?? seenNatural
    }

    var dictionaryRepresentation: [String: Any] {
        var dictionary: [String: Any] = [
            Keys.kind: kind.rawValue, Keys.category: category.rawValue, Keys.continuous: continuous,
            Keys.verticalMode: verticalMode.rawValue, Keys.horizontalMode: horizontalMode.rawValue,
            Keys.stepSizeEnabled: stepSizeEnabled, Keys.stepSize: stepSize,
            Keys.firstSeen: firstSeen, Keys.lastSeen: lastSeen, Keys.scrollTotal: scrollTotal,
            Keys.seenNatural: seenNatural, Keys.seenClassic: seenClassic, Keys.lastNatural: lastNatural,
        ]
        dictionary[Keys.reportedName] = reportedName
        dictionary[Keys.path] = path
        dictionary[Keys.customName] = customName?.isEmpty == false ? customName : nil
        return dictionary
    }

    /// The reversing rule. `natural` is whether the system applied natural scrolling to the event.
    /// Step size applies only to non-continuous scrolling.
    func adjustment(natural: Bool) -> SourceAdjustment {
        SourceAdjustment(
            reverseVertical: verticalMode.reverses(natural: natural),
            reverseHorizontal: horizontalMode.reverses(natural: natural),
            stepSize: continuous || !stepSizeEnabled ? 0
                : min(max(stepSize, Self.stepSizeRange.lowerBound), Self.stepSizeRange.upperBound))
    }

    /// Called for every event. Returns whether the source has started scrolling.
    func recordSighting(at time: CFAbsoluteTime, natural: Bool, amount: Double) -> Bool {
        let started = time - lastSeenTime >= Self.scrollingInterval
        lastSeenTime = time
        scrollTotal += amount
        lastNatural = natural
        if natural && !seenNatural { seenNatural = true }
        if !natural && !seenClassic { seenClassic = true }
        return started
    }

    /// What a source reports can change: a Bluetooth device can be renamed, and an app can move.
    func update(from source: ScrollSource) {
        if let name = source.name, name != reportedName { reportedName = name }
        if let path = source.path, path != self.path { self.path = path }
    }

    private enum Keys {
        static let kind = "Kind", category = "Category", continuous = "Continuous"
        static let reportedName = "ReportedName", path = "Path", customName = "CustomName"
        static let verticalMode = "VerticalMode", horizontalMode = "HorizontalMode"
        static let stepSizeEnabled = "StepSizeEnabled", stepSize = "StepSize"
        static let firstSeen = "FirstSeen", lastSeen = "LastSeen", scrollTotal = "ScrollTotal"
        static let seenNatural = "SeenNatural", seenClassic = "SeenClassic", lastNatural = "LastNatural"
    }
}

/// The saved table of sources, keyed by ScrollSource.key and stored in user defaults. A row is
/// created the first time its source is seen. Main thread only.
@MainActor
final class SourceTable: ObservableObject {
    static let defaultsKey = "ScrollReverserSources"
    // New rows and settings changes are saved soon. Sightings alone are saved at most once a minute.
    private static let changeSaveDelay: CFTimeInterval = 1
    private static let sightingSaveDelay: CFTimeInterval = 60

    @Published private(set) var rows: [SourceRow] = []
    private let defaults: UserDefaults
    private var rowsByKey: [String: SourceRow] = [:]
    // the row for the most recent source, since consecutive events nearly always share one
    private var lastSource: ScrollSource?
    private var lastRow: SourceRow?
    private var saveTime: CFAbsoluteTime = 0
    private var saveTimer: Timer?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        for (key, value) in defaults.dictionary(forKey: Self.defaultsKey) ?? [:] {
            guard let dictionary = value as? [String: Any],
                  let row = SourceRow(key: key, dictionary: dictionary, table: self) else { continue }
            rowsByKey[key] = row
        }
        rows = Array(rowsByKey.values)
    }

    /// Called for every scroll event, so it is cheap: sightings are saved in batches.
    @discardableResult
    func record(_ source: ScrollSource, natural: Bool, amount: Double) -> SourceRow {
        let now = CFAbsoluteTimeGetCurrent()
        var started = false
        let row: SourceRow
        if source === lastSource, let lastRow {
            row = lastRow
        } else {
            if let existing = rowsByKey[source.key] {
                row = existing
                row.update(from: source)
            } else {
                row = SourceRow(source: source, table: self)
                rowsByKey[source.key] = row
                rows.append(row)
                rowSettingsDidChange()
                started = true
            }
            lastSource = source
            lastRow = row
        }
        started = row.recordSighting(at: now, natural: natural, amount: amount) || started
        setNeedsSave(by: now + Self.sightingSaveDelay)
        if started {
            // after the event has been handled, since observers may update the settings window
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .sourceRowDidStartScrolling, object: row)
            }
        }
        return row
    }

    func remove(_ row: SourceRow) {
        guard rowsByKey[row.key] === row else { return }
        if lastRow === row {
            lastSource = nil
            lastRow = nil
        }
        rowsByKey[row.key] = nil
        rows.removeAll { $0 === row }
        rowSettingsDidChange()
    }

    func rowSettingsDidChange() {
        setNeedsSave(by: CFAbsoluteTimeGetCurrent() + Self.changeSaveDelay)
    }

    /// Schedule a save for the given time, unless one is already due by then.
    private func setNeedsSave(by time: CFAbsoluteTime) {
        if saveTime != 0 && saveTime <= time { return }
        saveTime = time
        saveTimer?.invalidate()
        let timer = Timer(timeInterval: max(0, time - CFAbsoluteTimeGetCurrent()), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.save() }
        }
        saveTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    /// Write any unsaved changes now.
    func save() {
        guard saveTime != 0 else { return }
        saveTime = 0
        saveTimer?.invalidate()
        saveTimer = nil
        defaults.set(rowsByKey.mapValues(\.dictionaryRepresentation), forKey: Self.defaultsKey)
    }
}
