import AppKit
import CoreGraphics

/// An event tap on mouse button presses that can keep a click from reaching the app under the
/// pointer, as on Windows, where the click that starts or stops auto-scroll does nothing else.
@MainActor
final class MouseClickTap {
    /// Returns true to swallow the event.
    typealias Handler = (CGEventType, CGEvent) -> Bool

    private let handler: Handler
    private var port: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    init(handler: @escaping Handler) {
        self.handler = handler
    }

    var isActive: Bool { port != nil }

    /// Returns whether the tap is running. It needs Accessibility permission.
    @discardableResult
    func start() -> Bool {
        guard port == nil else { return true }
        let types: [CGEventType] = [.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp,
                                    .otherMouseDown, .otherMouseUp]
        let mask = types.reduce(CGEventMask(0)) { $0 | CGEventMask(1) << $1.rawValue }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                           options: .defaultTap, eventsOfInterest: mask,
                                           callback: mouseClickTapCallback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        self.port = port
        runLoopSource = source
        return true
    }

    func stop() {
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        if let port { CFMachPortInvalidate(port) }
        runLoopSource = nil
        port = nil
    }

    fileprivate func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        return handler(type, event) ? nil : Unmanaged.passUnretained(event)
    }
}

private let mouseClickTapCallback: CGEventTapCallBack = { _, type, event, userInfo in
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let tap = Unmanaged<MouseClickTap>.fromOpaque(userInfo).takeUnretainedValue()
    // The tap's run loop source is on the main run loop.
    return MainActor.assumeIsolated { tap.handle(type: type, event: event) }
}

/// Which presses to swallow: a press that starts or stops auto-scroll, and then its release.
struct ClickSwallowing {
    private var swallowedButtons: Set<Int> = []

    /// Call after handling a press. Returns whether to swallow it.
    mutating func press(button: Int, wasAutoScrolling: Bool, isAutoScrolling: Bool) -> Bool {
        guard wasAutoScrolling != isAutoScrolling else {
            swallowedButtons.remove(button)
            return false
        }
        swallowedButtons.insert(button)
        return true
    }

    /// Returns whether to swallow a release, because its press was.
    mutating func release(button: Int) -> Bool {
        swallowedButtons.remove(button) != nil
    }
}
