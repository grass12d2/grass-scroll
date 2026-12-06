// Adapted from Scroll Reverser by Nicholas Moore (Apache License 2.0), see NOTICE.

import AppKit

/// The names and descriptions of a source, for the settings window.
extension SourceRow {
    /// The custom name if there is one, or else the default name.
    var displayName: String {
        if let customName, !customName.isEmpty { return customName }
        return defaultName
    }

    /// A name made from what the source reported, or a description of it if it reported nothing.
    var defaultName: String {
        switch kind {
        case .localDevice:
            return reportedName ?? "Unnamed device"
        case .remoteDevice:
            // Universal Control names its virtual devices "V-" and the original device's name
            var name = reportedName
            if let reported = name, reported.hasPrefix("V-"), reported.count > 2 { name = String(reported.dropFirst(2)) }
            return "\(name ?? "Unnamed device") (Universal Control)"
        case .unidentifiedDevice:
            return "Unidentified device"
        case .app:
            return reportedName ?? "Unknown app"
        case .unidentified:
            return "Unidentified source"
        }
    }

    /// The app's own icon, if it is an app that still exists.
    var appIcon: NSImage? {
        guard kind == .app, let path, FileManager.default.fileExists(atPath: path) else { return nil }
        return NSWorkspace.shared.icon(forFile: path)
    }

    var symbolName: String {
        switch kind {
        case .localDevice, .remoteDevice:
            if category == .trackpad { return "rectangle.and.hand.point.up.left" }
            // continuous scrolling from a mouse comes from a touch surface, like the Magic Mouse's
            return continuous ? "magicmouse" : "computermouse"
        case .app:
            return "app"
        case .unidentifiedDevice, .unidentified:
            return "questionmark.circle"
        }
    }

    var kindDescription: String {
        let trackpad = category == .trackpad
        switch kind {
        case .localDevice: return trackpad ? "Trackpad" : "Mouse"
        case .remoteDevice: return trackpad ? "Trackpad (Universal Control)" : "Mouse (Universal Control)"
        case .unidentifiedDevice: return "Unidentified device"
        case .app: return "App"
        case .unidentified: return "Unidentified source"
        }
    }

    var scrollingTypeDescription: String { continuous ? "Continuous" : "Discrete" }

    var systemDirectionDescription: String {
        // events posted by apps never have natural scrolling applied by the system
        guard hasDeviceDirection else { return "Unknown" }
        guard seenNatural || seenClassic else { return "—" }
        return (lastNatural ? ScrollDirectionMode.natural : .classic).title
    }

    /// The direction choices for each axis: an app chooses its own direction, so all that can be done
    /// is reverse it.
    var directionModes: [ScrollDirectionMode] {
        hasDeviceDirection ? [.natural, .classic, .unchanged] : [.reversed, .unchanged]
    }
}
