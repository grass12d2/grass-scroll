// Adapted from Scroll Reverser's tests by Nicholas Moore (Apache License 2.0), see NOTICE.

import Foundation
import IOKit.hid
import Testing
@testable import GrassScroll

private let wheelProperties: [String: Any] = [kIOHIDTransportKey: "USB", kIOHIDVendorIDKey: 1118, kIOHIDProductIDKey: 64]

private func device(_ properties: [String: Any], continuous: Bool = false) -> ScrollSource {
    ScrollSource.deviceSources(kind: .localDevice, properties: properties, trackpadDriver: false)[continuous ? 1 : 0]
}

struct ScrollSourceKeyTests {
    @Test func deviceWithSerial() {
        let source = device([kIOHIDTransportKey: "Bluetooth", kIOHIDVendorIDKey: 76, kIOHIDProductIDKey: 617,
                             kIOHIDSerialNumberKey: "A8:91:3D:31:4C:6A", kIOHIDProductKey: "My Mouse"])
        #expect(source.key == "device|Bluetooth|76|617|sn:A8:91:3D:31:4C:6A#discrete")
        #expect(source.name == "My Mouse")
        #expect(source.kind == .localDevice)
        #expect(!source.continuous)
    }

    @Test func deviceIsSplitByContinuity() {
        let sources = ScrollSource.deviceSources(kind: .localDevice,
                                                 properties: wheelProperties.merging([kIOHIDProductKey: "Mouse"]) { $1 },
                                                 trackpadDriver: false)
        #expect(sources.map(\.key) == ["device|USB|1118|64#discrete", "device|USB|1118|64#continuous"])
        #expect(sources.map(\.continuous) == [false, true])
        #expect(sources.allSatisfy { $0.category == .mouse && $0.name == "Mouse" })
    }

    @Test func deviceWithoutSerialOrIDsUsesName() {
        #expect(device(wheelProperties).key == "device|USB|1118|64#discrete")
        let builtIn = device([kIOHIDTransportKey: "FIFO", kIOHIDVendorIDKey: 0, kIOHIDProductIDKey: 0,
                              kIOHIDProductKey: "Apple Internal Keyboard / Trackpad"])
        #expect(builtIn.key == "device|FIFO|0|0|Apple Internal Keyboard / Trackpad#discrete")
        #expect(device([:]).key == "device||||#discrete")
    }

    @Test func emptySerialIsIgnored() {
        let source = device([kIOHIDTransportKey: "USB", kIOHIDVendorIDKey: 1, kIOHIDProductIDKey: 2,
                             kIOHIDSerialNumberKey: ""])
        #expect(source.key == "device|USB|1|2#discrete")
    }

    @Test func remoteDevice() {
        let source = ScrollSource.deviceSources(kind: .remoteDevice,
                                                properties: [kIOHIDTransportKey: "Virtual", kIOHIDVendorIDKey: 76,
                                                             kIOHIDProductIDKey: 613],
                                                trackpadDriver: false)[1]
        #expect(source.key == "remote|Virtual|76|613#continuous")
        #expect(source.kind == .remoteDevice)
    }

    @Test func separatorsInFieldsAreEscaped() {
        let serial = device([kIOHIDTransportKey: "a|b", kIOHIDVendorIDKey: 1, kIOHIDProductIDKey: 2,
                             kIOHIDSerialNumberKey: "x#y%z|"])
        #expect(serial.key == "device|a%7Cb|1|2|sn:x%23y%25z%7C#discrete")
        let product = device([kIOHIDTransportKey: "SPI", kIOHIDProductKey: "100% #1 | best"])
        #expect(product.key == "device|SPI|||100%25 %231 %7C best#discrete")
        #expect(device([kIOHIDTransportKey: "%7C"]).key == "device|%257C|||#discrete")
    }

    @Test func category() {
        #expect(device(["HIDScrollAccelerationType": "HIDTrackpadScrollAcceleration"]).category == .trackpad)
        #expect(device(["HIDScrollAccelerationType": "HIDMouseScrollAcceleration"]).category == .mouse)
        #expect(device([:]).category == .mouse)
        #expect(ScrollSource.deviceSources(kind: .localDevice, properties: [:], trackpadDriver: true)[1].category == .trackpad)
    }

    @Test func appIsSplitByContinuityAndEscaped() {
        let sources = ScrollSource.appSources(identifier: "com.logi.cp-dev-mgr", name: "Logi Options+",
                                              path: "/Applications/logioptionsplus.app")
        #expect(sources.map(\.key) == ["app|com.logi.cp-dev-mgr#discrete", "app|com.logi.cp-dev-mgr#continuous"])
        #expect(sources.allSatisfy { $0.kind == .app && $0.category == .other && $0.name == "Logi Options+" })
        let path = ScrollSource.appSources(identifier: "/opt/tools #2/scroll|er", name: nil, path: "/opt/tools #2/scroll|er")
        #expect(path[1].key == "app|/opt/tools %232/scroll%7Cer#continuous")
    }
}

@MainActor
@Suite(.serialized)
struct SourceTableTests {
    let suiteName = "com.grassscroll.tests.\(UUID().uuidString)"
    let defaults: UserDefaults
    let table: SourceTable

    init() {
        defaults = UserDefaults(suiteName: suiteName)!
        table = SourceTable(defaults: defaults)
    }

    private func trackpad() -> SourceRow {
        table.record(device([kIOHIDTransportKey: "FIFO", kIOHIDProductKey: "Trackpad",
                             "HIDScrollAccelerationType": "HIDTrackpadScrollAcceleration"], continuous: true),
                     natural: true, amount: 1)
    }

    private func wheelMouse(natural: Bool = true, amount: Double = 1) -> SourceRow {
        table.record(device(wheelProperties), natural: natural, amount: amount)
    }

    private func app() -> SourceRow {
        table.record(ScrollSource.appSources(identifier: "com.example.app", name: "Example",
                                             path: "/Applications/Example.app")[0], natural: false, amount: 1)
    }

    @Test func defaultsForNewSources() {
        let trackpad = trackpad()
        #expect(trackpad.verticalMode == .natural)
        #expect(trackpad.horizontalMode == .natural)
        #expect(trackpad.hasDeviceDirection)
        let mouse = wheelMouse()
        #expect(mouse.verticalMode == .classic && mouse.horizontalMode == .classic)
        #expect(mouse.stepSizeEnabled && mouse.stepSize == 3)
        let magicMouse = table.record(device(wheelProperties, continuous: true), natural: true, amount: 1)
        #expect(magicMouse.verticalMode == .classic)
        let app = app()
        #expect(app.verticalMode == .unchanged)
        #expect(app.horizontalMode == .unchanged)
        #expect(!app.hasDeviceDirection)
        defaults.removePersistentDomain(forName: suiteName)
    }

    @Test func reversingRule() {
        let row = wheelMouse()
        row.verticalMode = .natural
        #expect(!row.adjustment(natural: true).reverseVertical)
        #expect(row.adjustment(natural: false).reverseVertical)
        row.verticalMode = .classic
        #expect(row.adjustment(natural: true).reverseVertical)
        #expect(!row.adjustment(natural: false).reverseVertical)
        row.verticalMode = .reversed
        #expect(row.adjustment(natural: true).reverseVertical && row.adjustment(natural: false).reverseVertical)
        row.verticalMode = .unchanged
        row.horizontalMode = .unchanged
        for natural in [true, false] {
            let adjustment = row.adjustment(natural: natural)
            #expect(!adjustment.reverseVertical && !adjustment.reverseHorizontal)
        }
        defaults.removePersistentDomain(forName: suiteName)
    }

    @Test func horizontalModes() {
        let row = wheelMouse()
        for vertical in [ScrollDirectionMode.natural, .classic, .reversed, .unchanged] {
            row.verticalMode = vertical
            for natural in [true, false] {
                let reverseVertical = vertical.reverses(natural: natural)
                for horizontal in [ScrollDirectionMode.natural, .classic] {
                    row.horizontalMode = horizontal
                    #expect(row.adjustment(natural: natural).reverseHorizontal == horizontal.reverses(natural: natural))
                    #expect(row.adjustment(natural: natural).reverseVertical == reverseVertical)
                }
                row.horizontalMode = .reversed
                #expect(row.adjustment(natural: natural).reverseHorizontal)
                #expect(row.adjustment(natural: natural).reverseVertical == reverseVertical)
                row.horizontalMode = .unchanged
                #expect(!row.adjustment(natural: natural).reverseHorizontal)
            }
        }
        defaults.removePersistentDomain(forName: suiteName)
    }

    @Test func stepSize() {
        let row = wheelMouse()
        row.stepSize = 5
        #expect(row.adjustment(natural: true).stepSize == 5)
        #expect(trackpad().adjustment(natural: true).stepSize == 0, "step size is only for non-continuous scrolling")
        row.stepSize = 0
        #expect(row.adjustment(natural: true).stepSize == SourceRow.stepSizeRange.lowerBound)
        row.stepSize = 1000
        #expect(row.adjustment(natural: true).stepSize == SourceRow.stepSizeRange.upperBound)
        row.stepSize = 1
        #expect(row.adjustment(natural: true).stepSize == 1)
        row.stepSizeEnabled = false
        #expect(row.adjustment(natural: true).stepSize == 0)
        defaults.removePersistentDomain(forName: suiteName)
    }

    @Test func sightings() {
        let row = wheelMouse()
        #expect(row.seenNatural && !row.seenClassic && row.lastNatural)
        #expect(wheelMouse(natural: false, amount: 10) === row)
        #expect(row.seenClassic && !row.lastNatural)
        _ = wheelMouse(natural: true, amount: 0)
        #expect(row.lastNatural)
        #expect(row.scrollTotal == 11)
        #expect(table.rows.count == 1)
        // continuous scrolling from the same device has its own row
        let continuousRow = table.record(device(wheelProperties, continuous: true), natural: false, amount: 1)
        #expect(continuousRow !== row && continuousRow.continuous)
        #expect(table.rows.count == 2)
        defaults.removePersistentDomain(forName: suiteName)
    }

    @Test func movedAppKeepsItsRow() {
        let row = app()
        let moved = ScrollSource.appSources(identifier: "com.example.app", name: "Example 2",
                                            path: "/Applications/Utilities/Example.app")[0]
        #expect(table.record(moved, natural: false, amount: 1) === row)
        #expect(row.reportedName == "Example 2")
        #expect(row.path == "/Applications/Utilities/Example.app")
        defaults.removePersistentDomain(forName: suiteName)
    }

    @Test func saveAndLoad() {
        let mouse = wheelMouse()
        mouse.verticalMode = .unchanged
        mouse.horizontalMode = .reversed
        mouse.stepSize = 7
        mouse.customName = "Wheel"
        _ = wheelMouse(natural: false)
        table.remove(trackpad())
        table.save()

        let loaded = SourceTable(defaults: defaults)
        #expect(loaded.rows.count == 1)
        let row = loaded.rows[0]
        #expect(row.key == mouse.key)
        #expect(row.kind == .localDevice && row.category == .mouse && !row.continuous)
        #expect(row.verticalMode == .unchanged && row.horizontalMode == .reversed)
        #expect(row.stepSize == 7 && row.customName == "Wheel" && row.displayName == "Wheel")
        #expect(row.seenNatural && row.seenClassic && !row.lastNatural)
        #expect(abs(row.lastSeenTime - mouse.lastSeenTime) < 0.001)
        defaults.removePersistentDomain(forName: suiteName)
    }

    @Test func savedMatchVerticalTakesTheVerticalMode() {
        let mouse = wheelMouse()
        let app = app()
        mouse.verticalMode = .natural
        app.verticalMode = .reversed
        table.save()
        // rows saved before vertical and horizontal were separate: 4 was Match vertical
        var saved = defaults.dictionary(forKey: SourceTable.defaultsKey)!
        for key in [mouse.key, app.key] {
            var row = saved[key] as! [String: Any]
            row["HorizontalMode"] = 4
            saved[key] = row
        }
        defaults.set(saved, forKey: SourceTable.defaultsKey)
        let loaded = SourceTable(defaults: defaults)
        #expect(loaded.rows.first { $0.key == mouse.key }?.horizontalMode == .natural)
        #expect(loaded.rows.first { $0.key == app.key }?.horizontalMode == .reversed)
        defaults.removePersistentDomain(forName: suiteName)
    }

    @Test func removedSourceGetsNewRow() {
        let row = wheelMouse()
        row.verticalMode = .natural
        table.remove(row)
        #expect(table.rows.isEmpty)
        let again = wheelMouse()
        #expect(again !== row)
        #expect(again.verticalMode == .classic)
        defaults.removePersistentDomain(forName: suiteName)
    }

    @Test func startedScrollingIsPostedOncePerBurst() async {
        var posted: [SourceRow] = []
        let observer = NotificationCenter.default.addObserver(forName: .sourceRowDidStartScrolling, object: nil,
                                                              queue: nil) { note in
            if let row = note.object as? SourceRow { MainActor.assumeIsolated { posted.append(row) } }
        }
        let row = wheelMouse()
        _ = wheelMouse()
        _ = wheelMouse()
        // the notifications are posted asynchronously on the main queue
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        NotificationCenter.default.removeObserver(observer)
        #expect(posted.count == 1 && posted.first === row)
        defaults.removePersistentDomain(forName: suiteName)
    }
}

struct ExecutableStateTests {
    private let launch = ExecutableState.FileID(device: 1, inode: 100)

    @Test func states() {
        #expect(ExecutableState.of(launch: launch, current: launch, runningFileExists: true) == .current)
        // moved, with nothing at the launch path
        #expect(ExecutableState.of(launch: launch, current: nil, runningFileExists: true) == .moved)
        // moved aside, and a new copy put in its place
        #expect(ExecutableState.of(launch: launch, current: .init(device: 1, inode: 200), runningFileExists: true) == .replaced)
        #expect(ExecutableState.of(launch: launch, current: .init(device: 2, inode: 100), runningFileExists: true) == .replaced)
        // the running executable was deleted
        #expect(ExecutableState.of(launch: launch, current: nil, runningFileExists: false) == .replaced)
        #expect(ExecutableState.of(launch: launch, current: launch, runningFileExists: false) == .replaced)
    }
}

@MainActor
@Suite(.serialized)
struct ReverseSwitchTests {
    let suiteName = "com.grassscroll.tests.\(UUID().uuidString)"
    let defaults: UserDefaults

    init() {
        defaults = UserDefaults(suiteName: suiteName)!
    }

    @Test func theOldSwitchTurnsOnBothDirections() {
        defaults.set(true, forKey: ScrollReverser.enabledDefaultsKey)
        let reverser = ScrollReverser(defaults: defaults)
        #expect(reverser.reversesVertical && reverser.reversesHorizontal && reverser.isEnabled)
        defaults.removePersistentDomain(forName: suiteName)
    }

    @Test func directionsAreSavedSeparately() {
        let reverser = ScrollReverser(defaults: defaults)
        #expect(!reverser.isEnabled)
        reverser.setReversesHorizontal(true)
        #expect(reverser.isEnabled && reverser.reversesHorizontal && !reverser.reversesVertical)
        let loaded = ScrollReverser(defaults: defaults)
        #expect(loaded.reversesHorizontal && !loaded.reversesVertical)
        reverser.setReversesHorizontal(false)
        #expect(!reverser.isEnabled)
        defaults.removePersistentDomain(forName: suiteName)
    }
}

@MainActor
@Suite(.serialized)
struct IgnoredAppListTests {
    let suiteName = "com.grassscroll.tests.\(UUID().uuidString)"
    let defaults: UserDefaults

    init() {
        defaults = UserDefaults(suiteName: suiteName)!
    }

    @Test func addRemoveAndSave() {
        let list = IgnoredAppList(defaultsKey: "ignored", defaults: defaults)
        #expect(list.isEmpty && !list.contains("com.example.b") && !list.contains(nil))
        list.add(IgnoredApp(bundleIdentifier: "com.example.b", name: "Beta", path: nil))
        list.add(IgnoredApp(bundleIdentifier: "com.example.a", name: "alpha", path: "/Applications/Alpha.app"))
        list.add(IgnoredApp(bundleIdentifier: "com.example.b", name: "Beta again", path: nil))
        #expect(list.apps.map(\.name) == ["alpha", "Beta"])
        #expect(list.contains("com.example.b"))
        let other = IgnoredAppList(defaultsKey: "other", defaults: defaults)
        #expect(other.isEmpty, "each list is saved on its own")

        list.remove("com.example.b")
        let loaded = IgnoredAppList(defaultsKey: "ignored", defaults: defaults)
        #expect(loaded.apps == [IgnoredApp(bundleIdentifier: "com.example.a", name: "alpha", path: "/Applications/Alpha.app")])
        defaults.removePersistentDomain(forName: suiteName)
    }

    @Test func appFromBundle() {
        let app = IgnoredApp(url: URL(fileURLWithPath: "/System/Applications/TextEdit.app"))
        #expect(app?.bundleIdentifier == "com.apple.TextEdit")
        #expect(IgnoredApp(url: URL(fileURLWithPath: "/tmp")) == nil)
    }
}
