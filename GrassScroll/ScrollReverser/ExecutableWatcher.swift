// Adapted from Scroll Reverser by Nicholas Moore (Apache License 2.0), see NOTICE.

import Foundation
@preconcurrency import Security
import Darwin

/// Whether the running executable is still the one at the path it was launched from.
enum ExecutableState: Equatable {
    case current   // the launch path still holds the running executable
    case moved     // the app was moved, and nothing else is at the launch path
    case replaced  // a different file is at the launch path, or the running executable was deleted

    struct FileID: Equatable {
        var device: dev_t
        var inode: ino_t
    }

    /// `current` is the launch path's file now, or nil if nothing is there.
    static func of(launch: FileID, current: FileID?, runningFileExists: Bool) -> ExecutableState {
        guard runningFileExists else { return .replaced }
        guard let current else { return .moved }
        return current == launch ? .current : .replaced
    }
}

/// Notices when the app is replaced on disk while it runs, for example by an updater that doesn't
/// quit the app first. After that, macOS stops trusting this process at the next permissions change,
/// and then rejects every event the tap returns, which blocks scrolling and typing everywhere.
@MainActor
final class ExecutableWatcher {
    private(set) var isReplaced = false
    /// The app bundle's path at launch, where an updated copy would be.
    let launchBundleURL = Bundle.main.bundleURL
    private let executablePath = Bundle.main.executablePath ?? ""
    private var launchID: ExecutableState.FileID?
    private var requirement: SecRequirement?
    private var handler: (() -> Void)?
    private var fileSource: DispatchSourceFileSystemObject?
    private var timer: DispatchSourceTimer?

    /// Starts watching straight away. The handler is called once, on the main queue, when the
    /// executable is first found to be replaced.
    init(handler: @escaping () -> Void) {
        self.handler = handler
        guard let launchID = Self.fileID(executablePath) else {
            NSLog("ExecutableWatcher: can't read %@, not watching", executablePath)
            return
        }
        self.launchID = launchID
        // Take the signing requirement now, while the code still validates: an updated copy must
        // meet the same requirement to be relaunched.
        var code: SecCode?
        if SecCodeCopySelf([], &code) == errSecSuccess, let code {
            var staticCode: SecStaticCode?
            if SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode {
                SecCodeCopyDesignatedRequirement(staticCode, [], &requirement)
            }
        }
        startWatching()
    }

    private static func fileID(_ path: String) -> ExecutableState.FileID? {
        var info = stat()
        guard stat(path, &info) == 0 else { return nil }
        return ExecutableState.FileID(device: info.st_dev, inode: info.st_ino)
    }

    private func startWatching() {
        // Immediate notice when the running executable is deleted or renamed. This doesn't fire when an
        // updater moves the whole bundle aside, so the timer covers that.
        let descriptor = open(executablePath, O_EVTONLY)
        if descriptor >= 0 {
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor,
                                                                   eventMask: [.delete, .rename, .revoke], queue: .main)
            source.setEventHandler { [weak self] in MainActor.assumeIsolated { _ = self?.check() } }
            source.setCancelHandler { close(descriptor) }
            source.resume()
            fileSource = source
        }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + 5, repeating: 5, leeway: .seconds(1))
        timer.setEventHandler { [weak self] in MainActor.assumeIsolated { _ = self?.check() } }
        timer.resume()
        self.timer = timer
    }

    private func stopWatching() {
        fileSource?.cancel()
        fileSource = nil
        timer?.cancel()
        timer = nil
    }

    private var state: ExecutableState {
        guard let launchID else { return .current }
        // proc_pidpath follows the running executable wherever it has moved, and fails once it's deleted
        let runningFileExists = ScrollSourceIdentifier.executablePath(of: getpid()) != nil
        return ExecutableState.of(launch: launchID, current: Self.fileID(executablePath),
                                  runningFileExists: runningFileExists)
    }

    /// Checks now, and calls the handler if this is the first time it's found replaced. Cheap.
    @discardableResult
    func check() -> Bool {
        if isReplaced { return true }
        guard timer != nil, state == .replaced else { return false }
        isReplaced = true
        stopWatching()
        let handler = self.handler
        self.handler = nil
        // async, because this can be called from inside the tap's callback
        DispatchQueue.main.async { handler?() }
        return true
    }

    /// Whether the bundle now at the launch path is a complete copy of this app, signed by the same
    /// developer. Slow, since it validates the whole bundle.
    nonisolated static func replacementIsValid(at url: URL, requirement: SecRequirement?) -> Bool {
        let info = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist"))
        guard info?["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier else { return false }
        guard let requirement else { return true } // unsigned, so there's nothing to compare the copy against
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code else { return false }
        // a copy that is still being written fails this, so the caller can try again shortly
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
    }

    var signingRequirement: SecRequirement? { requirement }
}
