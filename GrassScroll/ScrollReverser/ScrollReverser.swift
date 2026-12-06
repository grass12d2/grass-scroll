// Adapted from Scroll Reverser by Nicholas Moore (Apache License 2.0), see NOTICE.

import AppKit
import ApplicationServices
@preconcurrency import Security

/// Reverses scrolling per device and app: the master switch, the tap, permissions, and what happens
/// when this copy of the app is replaced on disk.
@MainActor
final class ScrollReverser: ObservableObject {
    /// Before vertical and horizontal were separate, one setting covered both.
    static let enabledDefaultsKey = "reverseScrollingEnabled"
    static let verticalDefaultsKey = "reverseVerticalScrollingEnabled"
    static let horizontalDefaultsKey = "reverseHorizontalScrollingEnabled"

    let sourceTable: SourceTable
    /// Apps whose scrolling is never changed.
    let ignoredApps: IgnoredAppList
    let log = ReverserLog()
    /// The user's settings, one for each direction.
    @Published private(set) var reversesVertical: Bool
    @Published private(set) var reversesHorizontal: Bool
    /// Whether either direction is reversed.
    var isEnabled: Bool { reversesVertical || reversesHorizontal }
    /// Whether the tap is running: enabled, with permission, and not replaced on disk.
    @Published private(set) var isActive = false
    @Published private(set) var hasAccessibility = AXIsProcessTrusted()
    private let tap: ScrollReverserTap
    private let defaults: UserDefaults
    private var watcher: ExecutableWatcher?
    private var permissionTimer: Timer?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        sourceTable = SourceTable(defaults: defaults)
        ignoredApps = IgnoredAppList(defaultsKey: "reverseScrollingIgnoredApps", defaults: defaults)
        tap = ScrollReverserTap(sourceTable: sourceTable)
        let both = defaults.bool(forKey: Self.enabledDefaultsKey)
        reversesVertical = defaults.object(forKey: Self.verticalDefaultsKey) as? Bool ?? both
        reversesHorizontal = defaults.object(forKey: Self.horizontalDefaultsKey) as? Bool ?? both
        tap.log = log
        tap.ignoredApps = ignoredApps
        tap.reversesVertical = reversesVertical
        tap.reversesHorizontal = reversesHorizontal
    }

    /// Starts watching the executable and permissions, and starts the tap if it's enabled.
    func start() {
        watcher = ExecutableWatcher { [weak self] in self?.executableWasReplaced() }
        tap.shouldReenable = { [weak self] in !(self?.watcher?.check() ?? false) }
        // Accessibility can be granted or revoked at any time, and the check is fast.
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshPermissions() }
        }
        RunLoop.main.add(timer, forMode: .common)
        permissionTimer = timer
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil,
                                                          queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { _ = self?.watcher?.check() }
        }
        update()
    }

    /// Turns both directions on or off.
    func setEnabled(_ enabled: Bool) {
        setReverses(vertical: enabled, horizontal: enabled)
    }

    func setReversesVertical(_ reverses: Bool) {
        setReverses(vertical: reverses, horizontal: reversesHorizontal)
    }

    func setReversesHorizontal(_ reverses: Bool) {
        setReverses(vertical: reversesVertical, horizontal: reverses)
    }

    private func setReverses(vertical: Bool, horizontal: Bool) {
        guard vertical != reversesVertical || horizontal != reversesHorizontal else { return }
        reversesVertical = vertical
        reversesHorizontal = horizontal
        tap.reversesVertical = vertical
        tap.reversesHorizontal = horizontal
        // A replaced copy turns itself off, but the setting should carry over to the new copy.
        if !(watcher?.isReplaced ?? false) {
            defaults.set(vertical, forKey: Self.verticalDefaultsKey)
            defaults.set(horizontal, forKey: Self.horizontalDefaultsKey)
            defaults.removeObject(forKey: Self.enabledDefaultsKey)
        }
        log.append("Reverse vertical scrolling \(vertical ? "on" : "off"), horizontal \(horizontal ? "on" : "off")",
                   special: true)
        update()
    }

    func refreshPermissions() {
        let trusted = AXIsProcessTrusted()
        if trusted != hasAccessibility { hasAccessibility = trusted }
        update()
    }

    func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    func saveNow() { sourceTable.save() }

    /// Attaches or detaches the log from the tap, for the debug console.
    func setCapturesEvents(_ captures: Bool) {
        log.isCapturing = captures
    }

    private func update() {
        let shouldRun = isEnabled && hasAccessibility && !(watcher?.isReplaced ?? false)
        if shouldRun != tap.isActive { tap.setActive(shouldRun) }
        if tap.isActive != isActive { isActive = tap.isActive }
    }

    // MARK: Replaced on disk

    /// macOS will stop trusting this process at the next permissions change anywhere, and then the
    /// tap would block all input, so remove the tap now and switch to the new copy.
    private func executableWasReplaced() {
        log.append("Grass Scroll was replaced on disk while running; removed the event tap", special: true)
        update()
        if let watcher { relaunchWhenValid(watcher: watcher, attempts: 30) }
    }

    /// An installer may still be copying the new bundle into place, so check once a second for a while.
    private func relaunchWhenValid(watcher: ExecutableWatcher, attempts: Int) {
        let url = watcher.launchBundleURL
        let requirement = watcher.signingRequirement
        Task { [weak self] in
            for _ in 0..<attempts {
                // validating the whole bundle is slow
                let valid = await Task.detached(priority: .utility) {
                    ExecutableWatcher.replacementIsValid(at: url, requirement: requirement)
                }.value
                if valid {
                    self?.relaunch(from: url)
                    return
                }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
            self?.log.append("No valid copy at \(url.path); staying off until reopened", special: true)
        }
    }

    private func relaunch(from url: URL) {
        log.append("Relaunching from \(url.path)", special: true)
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.activates = false
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { app, error in
            DispatchQueue.main.async {
                if app != nil {
                    // the new copy also quits other instances when it starts
                    NSApplication.shared.terminate(nil)
                } else {
                    MainActor.assumeIsolated {
                        self.log.append("Relaunch failed (\(error?.localizedDescription ?? "unknown error"))",
                                        special: true)
                    }
                }
            }
        }
    }
}
