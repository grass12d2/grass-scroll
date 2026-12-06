import AppKit
import ApplicationServices

@MainActor
enum LinkHitTest {
    /// Whether a link is under the point, so a middle click there opens it rather than starting auto-scroll.
    static func containsLink(at point: CGPoint) -> Bool {
        guard AXIsProcessTrusted() else { return false }
        let system = AXUIElementCreateSystemWide()
        // Browsers can take a moment to answer for a large page; a missed link starts auto-scroll.
        AXUIElementSetMessagingTimeout(system, 0.3)
        /* Chromium browsers and Electron apps build their accessibility tree only when asked, and
         turn it off again when nothing has used it for a while, so ask before every look. */
        let builtOnRequest = WindowOwner.processIdentifier(at: point).map(AccessibilityEnabler.enable(pid:)) ?? false
        // A tree that was off takes a moment to build: until then only the window is found.
        for attempt in 0..<(builtOnRequest ? 4 : 1) {
            if attempt > 0 { usleep(80_000) }
            guard let element = element(at: point, in: system) else { continue }
            switch look(from: element) {
            case .link: return true
            case .page: return false
            case .unknown: continue
            }
        }
        return false
    }

    private static func element(at point: CGPoint, in system: AXUIElement) -> AXUIElement? {
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &element) == .success else {
            return nil
        }
        return element
    }

    /// How far up to look. Pages often wrap a link's content in many layers, such as YouTube thumbnails.
    static let maximumDepth = 64

    private enum Finding { case link, page, unknown }

    /// Browsers may return the text or image inside a link as the hit element, so look up the parents
    /// as far as the page. `unknown` if neither a link nor a page or window was found.
    private static func look(from hit: AXUIElement) -> Finding {
        var element: AXUIElement? = hit
        for _ in 0..<maximumDepth {
            guard let current = element else { break }
            var role: CFTypeRef?
            let result = AXUIElementCopyAttributeValue(current, kAXRoleAttribute as CFString, &role)
            if result == .cannotComplete { break }
            let roleName = role as? String
            if roleName == NSAccessibility.Role.link.rawValue { return .link }
            // The page itself has a URL too, so stop there.
            if roleName == "AXWebArea" { return .page }
            // Reaching the window means no page was found: a browser's tree may still be building.
            if roleName == NSAccessibility.Role.window.rawValue { return .unknown }
            var url: CFTypeRef?
            if AXUIElementCopyAttributeValue(current, kAXURLAttribute as CFString, &url) == .success, url != nil,
               roleName != NSAccessibility.Role.application.rawValue {
                return .link
            }

            var parent: CFTypeRef?
            guard AXUIElementCopyAttributeValue(current, kAXParentAttribute as CFString, &parent) == .success,
                  let parent, CFGetTypeID(parent) == AXUIElementGetTypeID() else { break }
            element = (parent as! AXUIElement)
        }
        return .unknown
    }
}

/// Turns on the accessibility tree of Chromium browsers and Electron apps, which build it only on request.
@MainActor
enum AccessibilityEnabler {
    /// Returns whether the app takes the request, so it is one that builds its tree on request.
    @discardableResult
    static func enable(pid: pid_t) -> Bool {
        guard pid > 0, pid != getpid() else { return false }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.1)
        return AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue) == .success
    }
}
