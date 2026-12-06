// Adapted from Scroll Reverser by Nicholas Moore (Apache License 2.0), see NOTICE.

import Foundation
import IOKit
import IOKit.hid
import Darwin

/// What a scroll event tells us about where it came from, from most to least specific.
enum ScrollSourceKind: Int {
    case localDevice = 0      // HID event from a service in the IORegistry
    case remoteDevice         // HID event from a virtual service, such as Universal Control's
    case unidentifiedDevice   // HID event, but the sender is 0 or can't be found
    case app                  // no HID event, posted by another process
    case unidentified         // no HID event and pid 0 (Sidecar, in practice)

    var hasDeviceDirection: Bool { self == .localDevice || self == .remoteDevice || self == .unidentifiedDevice }
}

/// The broad type of a source, for display and defaults.
enum ScrollSourceCategory: Int {
    case trackpad = 0
    case mouse
    case other
}

/// A source of scroll events, which gets its own row of settings. Continuous and non-continuous
/// scrolling from the same device or app are separate sources.
final class ScrollSource {
    /// Stable identifier for the source's row, built from device properties, a bundle ID or an
    /// executable path, never from a sender ID or pid.
    let key: String
    let kind: ScrollSourceKind
    let category: ScrollSourceCategory
    let name: String?
    let path: String?
    let continuous: Bool

    private init(key: String, kind: ScrollSourceKind, category: ScrollSourceCategory,
                 name: String?, path: String?, continuous: Bool) {
        self.key = key
        self.kind = kind
        self.category = category
        self.name = name
        self.path = path
        self.continuous = continuous
    }

    static let identityPropertyKeys = [kIOHIDProductKey, kIOHIDTransportKey, kIOHIDVendorIDKey,
                                       kIOHIDProductIDKey, kIOHIDSerialNumberKey, scrollAccelerationTypeKey]
    static let scrollAccelerationTypeKey = "HIDScrollAccelerationType"
    static let trackpadScrollAcceleration = "HIDTrackpadScrollAcceleration"

    /// The non-continuous and continuous sources for a key, in that order.
    static func sources(key: String, kind: ScrollSourceKind, category: ScrollSourceCategory,
                        name: String?, path: String?) -> [ScrollSource] {
        [false, true].map { continuous in
            ScrollSource(key: key + (continuous ? "#continuous" : "#discrete"), kind: kind, category: category,
                         name: name, path: path, continuous: continuous)
        }
    }

    /// A device is identified by its reported properties, not its sender ID, which changes on every
    /// reconnect. The product name is used only when there is nothing better.
    static func deviceSources(kind: ScrollSourceKind, properties: [String: Any], trackpadDriver: Bool) -> [ScrollSource] {
        let product = stringValue(properties[kIOHIDProductKey])
        let transport = stringValue(properties[kIOHIDTransportKey])
        let vendorID = properties[kIOHIDVendorIDKey] as? NSNumber
        let productID = properties[kIOHIDProductIDKey] as? NSNumber
        var parts = [kind == .localDevice ? "device" : "remote", transport.map(escaped) ?? "",
                     vendorID?.stringValue ?? "", productID?.stringValue ?? ""]
        if let serial = stringValue(properties[kIOHIDSerialNumberKey]) {
            parts.append("sn:" + escaped(serial))
        } else if (vendorID?.intValue ?? 0) == 0 && (productID?.intValue ?? 0) == 0 {
            // such as the built-in trackpad, which has a fixed name
            parts.append(product.map(escaped) ?? "")
        }
        let trackpad = trackpadDriver
            || stringValue(properties[scrollAccelerationTypeKey]) == trackpadScrollAcceleration
        return sources(key: parts.joined(separator: "|"), kind: kind,
                       category: trackpad ? .trackpad : .mouse, name: product, path: nil)
    }

    /// Apps are identified by bundle ID or executable path.
    static func appSources(identifier: String, name: String?, path: String) -> [ScrollSource] {
        sources(key: "app|" + escaped(identifier), kind: .app, category: .other, name: name, path: path)
    }

    /// Keys are fields joined by "|", with "#continuous" or "#discrete" at the end, so escape those
    /// separators, and the escape character, inside a field.
    static func escaped(_ field: String) -> String {
        field.replacingOccurrences(of: "%", with: "%25")
            .replacingOccurrences(of: "|", with: "%7C")
            .replacingOccurrences(of: "#", with: "%23")
    }

    static func stringValue(_ value: Any?) -> String? {
        guard let string = value as? String, !string.isEmpty else { return nil }
        return string
    }
}

// MARK: - Lookups

/// Maps scroll events to sources. Lookups happen only the first time a HID sender or pid is seen,
/// so it is cheap to call for every event. Main thread only.
@MainActor
final class ScrollSourceIdentifier {
    private var senderSources: [IOHIDEventSenderID: [ScrollSource]] = [:]
    private var senderRetryTimes: [IOHIDEventSenderID: UInt64] = [:]
    private var pidSources: [pid_t: [ScrollSource]] = [:]
    private var pidExitSources: [pid_t: DispatchSourceProcess] = [:]
    private var eventSystemClient: IOHIDEventSystemClient?
    private let unidentifiedDeviceSources = ScrollSource.sources(key: "unidentified-device", kind: .unidentifiedDevice,
                                                                 category: .other, name: nil, path: nil)
    private let unknownAppSources = ScrollSource.sources(key: "unknown-app", kind: .app, category: .other,
                                                         name: nil, path: nil)
    private let unidentifiedSources = ScrollSource.sources(key: "unidentified", kind: .unidentified,
                                                           category: .other, name: nil, path: nil)

    deinit {
        for source in pidExitSources.values { source.cancel() }
    }

    func source(senderID: IOHIDEventSenderID?, pid: pid_t, continuous: Bool) -> ScrollSource {
        let sources: [ScrollSource]
        if let senderID {
            sources = senderID != 0 ? sourcesForSender(senderID) : unidentifiedDeviceSources
        } else if pid != 0 {
            sources = sourcesForPID(pid)
        } else {
            sources = unidentifiedSources
        }
        return sources[continuous ? 1 : 0]
    }

    /// Registry entry IDs are not reused within a boot, so the result can be cached per sender. A new
    /// virtual service can send events before the HID event system lists it, so look up unidentified
    /// senders again, at most every 250 ms.
    private func sourcesForSender(_ senderID: IOHIDEventSenderID) -> [ScrollSource] {
        let now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        if let cached = senderSources[senderID],
           cached[0] !== unidentifiedDeviceSources[0] || now < senderRetryTimes[senderID, default: 0] {
            return cached
        }
        let sources: [ScrollSource]
        if let found = localDeviceSources(senderID) ?? remoteDeviceSources(senderID) {
            senderRetryTimes[senderID] = nil
            NSLog("HID sender 0x%llx is %@", senderID, found[0].key)
            sources = found
        } else {
            senderRetryTimes[senderID] = now + 250_000_000
            sources = unidentifiedDeviceSources
        }
        senderSources[senderID] = sources
        return sources
    }

    /// The sender of a HID event is the registry entry ID of the HID event service.
    private func localDeviceSources(_ senderID: IOHIDEventSenderID) -> [ScrollSource]? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(senderID))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var properties: [String: Any] = [:]
        for key in ScrollSource.identityPropertyKeys {
            properties[key] = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue()
        }
        // for a trackpad whose node lacks the scroll acceleration type
        let trackpadDriver = Self.conformsToSelfOrParent(service, "AppleMultitouchTrackpadHIDEventDriver")
        return ScrollSource.deviceSources(kind: .localDevice, properties: properties, trackpadDriver: trackpadDriver)
    }

    /// The multitouch drivers publish a child that sends the events, so check the parent's class too.
    private static func conformsToSelfOrParent(_ service: io_service_t, _ className: String) -> Bool {
        if IOObjectConformsTo(service, className) != 0 { return true }
        var parent: io_registry_entry_t = 0
        guard IORegistryEntryGetParentEntry(service, kIOServicePlane, &parent) == KERN_SUCCESS else { return false }
        defer { IOObjectRelease(parent) }
        return IOObjectConformsTo(parent, className) != 0
    }

    /// Services created in user space, such as the ones Universal Control creates to mirror the other
    /// Mac's devices, are not in the IORegistry, so look for them in the HID event system.
    private func remoteDeviceSources(_ senderID: IOHIDEventSenderID) -> [ScrollSource]? {
        if eventSystemClient == nil {
            eventSystemClient = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
        }
        guard let client = eventSystemClient,
              let services = IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] else { return nil }
        for service in services {
            guard let registryID = IOHIDServiceClientGetRegistryID(service) as? NSNumber,
                  registryID.uint64Value == senderID else { continue }
            var properties: [String: Any] = [:]
            for key in ScrollSource.identityPropertyKeys {
                properties[key] = IOHIDServiceClientCopyProperty(service, key as CFString)
            }
            return ScrollSource.deviceSources(kind: .remoteDevice, properties: properties, trackpadDriver: false)
        }
        return nil
    }

    /// Resolve a pid the first time it is seen, while the process still exists, and forget it when the
    /// process exits, since the pid may be reused.
    private func sourcesForPID(_ pid: pid_t) -> [ScrollSource] {
        if let cached = pidSources[pid] { return cached }
        guard let sources = Self.appSources(pid) else { return unknownAppSources }
        NSLog("pid %d is %@", pid, sources[0].key)
        pidSources[pid] = sources
        let exitSource = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
        exitSource.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.pidSources[pid] = nil
                self?.pidExitSources.removeValue(forKey: pid)?.cancel()
            }
        }
        pidExitSources[pid] = exitSource
        exitSource.resume()
        return sources
    }

    /// Apps are identified by bundle ID, or by executable path if the executable is not in a bundle.
    static func appSources(_ pid: pid_t) -> [ScrollSource]? {
        guard let executablePath = executablePath(of: pid) else { return nil }
        let executableURL = URL(fileURLWithPath: executablePath)
        let macOS = executableURL.deletingLastPathComponent()
        let contents = macOS.deletingLastPathComponent()
        if macOS.lastPathComponent == "MacOS", contents.lastPathComponent == "Contents",
           let bundle = Bundle(url: contents.deletingLastPathComponent()),
           let bundleID = ScrollSource.stringValue(bundle.bundleIdentifier) {
            let name = ScrollSource.stringValue(bundle.object(forInfoDictionaryKey: "CFBundleDisplayName"))
                ?? ScrollSource.stringValue(bundle.object(forInfoDictionaryKey: kCFBundleNameKey as String))
                ?? FileManager.default.displayName(atPath: bundle.bundlePath)
            return ScrollSource.appSources(identifier: bundleID, name: name, path: bundle.bundlePath)
        }
        return ScrollSource.appSources(identifier: executablePath, name: executableURL.lastPathComponent,
                                       path: executablePath)
    }

    static func executablePath(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return FileManager.default.string(withFileSystemRepresentation: buffer, length: strlen(buffer))
    }
}
