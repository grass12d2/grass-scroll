// Adapted from Scroll Reverser by Nicholas Moore (Apache License 2.0), see NOTICE.

import Foundation

/// The debug console's log. The tap writes a line per event while the console is open, so appending
/// is cheap and doesn't notify observers: the console reads new entries on a timer.
@MainActor
final class ReverserLog {
    struct Entry: Identifiable {
        let id: Int
        let date: Date
        let message: String
        /// App events, as opposed to per-event lines.
        let special: Bool
    }

    static let limit = 50_000
    private(set) var entries: [Entry] = []
    private(set) var generation = 0
    private var nextID = 0
    /// Whether per-event lines are recorded: while the console is open and not paused.
    var isCapturing = false

    func append(_ message: String, special: Bool = false) {
        if special { NSLog("Scroll direction: %@", message) }
        entries.append(Entry(id: nextID, date: Date(), message: message, special: special))
        nextID += 1
        generation += 1
        if entries.count > Self.limit + Self.limit / 10 {
            entries.removeFirst(entries.count - Self.limit)
        }
    }

    func clear() {
        entries.removeAll()
        generation += 1
    }
}
