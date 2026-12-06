// Adapted from Scroll Reverser by Nicholas Moore (Apache License 2.0), see NOTICE.

import AppKit
import CoreGraphics

/// The event tap that reverses scrolling. Each event's source is looked up and recorded in the
/// source table, and the event is changed according to the source's row.
@MainActor
final class ScrollReverserTap {
    /// Put in eventSourceUserData of Grass Scroll's own auto-scroll events, which are passed through untouched.
    nonisolated static let ownEventMarker: Int64 = 0x4752_4153_53 // "GRASS"
    private let sourceTable: SourceTable
    private let sourceIdentifier = ScrollSourceIdentifier()
    private var port: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    /// Receives one line per event while the debug console is open.
    var log: ReverserLog?
    /// Asked before re-enabling the tap after macOS disables it. Return false to leave it disabled.
    var shouldReenable: (() -> Bool)?
    /// The user's switches for each direction. Step size applies either way.
    var reversesVertical = true
    var reversesHorizontal = true
    /// Scrolling in these apps passes through untouched.
    var ignoredApps: IgnoredAppList?
    private let targetApps = TargetAppCache()

    init(sourceTable: SourceTable) {
        self.sourceTable = sourceTable
    }

    var isActive: Bool { port != nil && runLoopSource != nil }

    func setActive(_ active: Bool) {
        if active { start() } else { stop() }
    }

    private func start() {
        guard !isActive else { return }
        let mask = CGEventMask(1 << CGEventType.scrollWheel.rawValue)
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap,
                                           options: .defaultTap, eventsOfInterest: mask,
                                           callback: reverserTapCallback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            log?.append("Tap failed to start", special: true)
            return
        }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        self.port = port
        runLoopSource = source
        log?.append("Tap started", special: true)
    }

    private func stop() {
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
            self.runLoopSource = nil
        }
        if let port {
            CFMachPortInvalidate(port)
            self.port = nil
            log?.append("Tap stopped", special: true)
        }
    }

    /// Re-enables the tap if macOS has disabled it.
    func enableIfNeeded() {
        if let port, !CGEvent.tapIsEnabled(tap: port) {
            CGEvent.tapEnable(tap: port, enable: true)
        }
    }

    fileprivate func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // Tap-disabled notifications are control messages, not scroll events.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if shouldReenable?() ?? true { enableIfNeeded() }
            log?.append("Tap disabled by macOS (type \(type.rawValue))", special: true)
            return Unmanaged.passUnretained(event)
        }
        guard type == .scrollWheel,
              event.getIntegerValueField(.eventSourceUserData) != Self.ownEventMarker else {
            return Unmanaged.passUnretained(event)
        }

        let hidEvent = CGEventCopyIOHIDEvent(event)
        let pid = pid_t(truncatingIfNeeded: event.getIntegerValueField(.eventSourceUnixProcessID))
        // Grass Scroll's own auto-scroll events have their own direction setting.
        if hidEvent == nil && pid == getpid() { return Unmanaged.passUnretained(event) }

        // Whether the system has applied natural scrolling to this event.
        let natural = NSEvent(cgEvent: event)?.isDirectionInvertedFromDevice ?? false
        let continuous = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
        let axis1 = event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        let axis2 = event.getIntegerValueField(.scrollWheelEventDeltaAxis2)
        let pointAxis1 = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
        let pointAxis2 = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2)
        let fixedAxis1 = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
        let fixedAxis2 = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2)
        let hidAxis1 = hidEvent.map { IOHIDEventGetFloatValue($0, kGrassScrollHIDEventFieldScrollY) } ?? 0
        let hidAxis2 = hidEvent.map { IOHIDEventGetFloatValue($0, kGrassScrollHIDEventFieldScrollX) } ?? 0

        let source = sourceIdentifier.source(senderID: hidEvent.map(IOHIDEventGetSenderID), pid: pid,
                                             continuous: continuous)
        let row = sourceTable.record(source, natural: natural, amount: Double(abs(pointAxis1) + abs(pointAxis2)))
        // Scrolling goes to the window under the pointer.
        let ignored = ignoredApps.map { list in
            !list.isEmpty && list.contains(targetApps.bundleIdentifier(at: event.location))
        } ?? false
        var adjustment = row.adjustment(natural: natural)
        adjustment.reverseVertical = adjustment.reverseVertical && reversesVertical
        adjustment.reverseHorizontal = adjustment.reverseHorizontal && reversesHorizontal
        if ignored { adjustment = SourceAdjustment(reverseVertical: false, reverseHorizontal: false, stepSize: 0) }

        /* Even a step size of 1 is applied: setting the line delta makes macOS recompute the point
         deltas from it, so each step scrolls one whole line rather than macOS's accelerated amount. */
        let stepSize = Int64(adjustment.stepSize)
        let verticalSteps = stepSize > 0 && abs(axis1) == 1
        let horizontalSteps = stepSize > 0 && abs(axis2) == 1
        let verticalMultiplier = (verticalSteps ? stepSize : 1) * (adjustment.reverseVertical ? -1 : 1)
        let horizontalMultiplier = (horizontalSteps ? stepSize : 1) * (adjustment.reverseHorizontal ? -1 : 1)

        /* Set the point values second, or smooth scrolling is lost: setting DeltaAxis makes macOS
         recompute PointDeltaAxis and FixedPtDeltaAxis from it. */
        if verticalSteps || verticalMultiplier != 1 {
            event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: axis1 * verticalMultiplier)
        }
        if !verticalSteps && verticalMultiplier != 1 {
            event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: fixedAxis1 * Double(verticalMultiplier))
            event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: pointAxis1 * verticalMultiplier)
            if let hidEvent {
                IOHIDEventSetFloatValue(hidEvent, kGrassScrollHIDEventFieldScrollY, hidAxis1 * Double(verticalMultiplier))
            }
        }
        if horizontalSteps || horizontalMultiplier != 1 {
            event.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: axis2 * horizontalMultiplier)
        }
        if !horizontalSteps && horizontalMultiplier != 1 {
            event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: fixedAxis2 * Double(horizontalMultiplier))
            event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: pointAxis2 * horizontalMultiplier)
            if let hidEvent {
                IOHIDEventSetFloatValue(hidEvent, kGrassScrollHIDEventFieldScrollX, hidAxis2 * Double(horizontalMultiplier))
            }
        }

        if let log, log.isCapturing {
            let sender = hidEvent.map { String(format: "0x%llx", IOHIDEventGetSenderID($0)) } ?? "-"
            log.append("""
                natural=\(natural) continuous=\(continuous) y=\(axis1) x=\(axis2) y_pt=\(pointAxis1) \
                x_pt=\(pointAxis2) y_fp=\(fixedAxis1) x_fp=\(fixedAxis2) y_hid=\(hidAxis1) x_hid=\(hidAxis2) \
                pid=\(pid) sender=\(sender) source=\(source.key) reverseV=\(adjustment.reverseVertical) \
                reverseH=\(adjustment.reverseHorizontal) step=\(adjustment.stepSize) ignoredApp=\(ignored)
                """)
        }
        return Unmanaged.passUnretained(event)
    }
}

private let reverserTapCallback: CGEventTapCallBack = { _, type, event, userInfo in
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let tap = Unmanaged<ScrollReverserTap>.fromOpaque(userInfo).takeUnretainedValue()
    // The tap's run loop source is on the main run loop.
    return MainActor.assumeIsolated { tap.handle(type: type, event: event) }
}
