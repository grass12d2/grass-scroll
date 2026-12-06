// Adapted from Scroll Reverser by Nicholas Moore (Apache License 2.0), see NOTICE.

import SwiftUI
import AppKit
import Combine

/// The debug console: app events, and a line per scroll event while it's open and not paused.
struct DebugConsoleView: View {
    let reverser: ScrollReverser
    let showTestWindow: () -> Void
    @State private var entries: [ReverserLog.Entry] = []
    @State private var generation = -1
    @State private var paused = false
    private let refresh = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()
    private static let shownLimit = 2_000
    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.S"
        return formatter
    }()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Toggle("Pause", isOn: $paused)
                Button("Clear") {
                    reverser.log.clear()
                    reload()
                }
                Button("Copy All") {
                    let text = reverser.log.entries.map(line).joined(separator: "\n")
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }
                Spacer()
                Text(reverser.isActive ? "Tap active" : "Tap inactive")
                    .foregroundColor(reverser.isActive ? .green : .secondary)
                Button("Test Scrolling…", action: showTestWindow)
            }
            .padding(8)
            Divider()
            ScrollViewReader { proxy in
                ScrollView([.vertical, .horizontal]) {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(entries) { entry in
                            Text(line(entry))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(entry.special ? .accentColor : .primary)
                                .fixedSize()
                                .id(entry.id)
                        }
                    }
                    .padding(6)
                    .textSelection(.enabled)
                }
                .onChange(of: generation) { _ in
                    if !paused, let last = entries.last { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
        }
        .frame(minWidth: 600, minHeight: 260)
        .onAppear {
            reverser.setCapturesEvents(true)
            reload()
        }
        .onDisappear { reverser.setCapturesEvents(false) }
        .onChange(of: paused) { reverser.setCapturesEvents(!$0) }
        .onReceive(refresh) { _ in
            if !paused && reverser.log.generation != generation { reload() }
        }
    }

    private func reload() {
        entries = Array(reverser.log.entries.suffix(Self.shownLimit))
        generation = reverser.log.generation
    }

    private func line(_ entry: ReverserLog.Entry) -> String {
        "\(Self.timeFormatter.string(from: entry.date))  \(entry.message)"
    }
}

/// A window with a large pattern to scroll around in, to try out the scrolling settings.
final class ScrollTestWindowController: NSWindowController {
    convenience init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 360),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: true)
        window.title = "Scrolling Test"
        window.minSize = NSSize(width: 200, height: 200)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        self.init(window: window)

        let image = Self.testImage()
        let imageView = NSImageView(frame: NSRect(origin: .zero, size: image.size))
        imageView.image = image
        let scrollView = NSScrollView(frame: window.contentView?.frame ?? .zero)
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.borderType = .noBorder
        scrollView.autoresizingMask = [.width, .height]
        scrollView.documentView = imageView
        window.contentView = scrollView
        imageView.scroll(NSPoint(x: 0, y: image.size.height))
    }

    /// A random pattern of grass-coloured tiles.
    private static func testImage() -> NSImage {
        let tiles = 256, side: CGFloat = 16
        let colors: [NSColor] = [.white, .white, .white,
                                 NSColor(srgbRed: 0.86, green: 0.95, blue: 0.80, alpha: 1),
                                 NSColor(srgbRed: 0.86, green: 0.95, blue: 0.80, alpha: 1),
                                 NSColor(srgbRed: 0.48, green: 0.80, blue: 0.31, alpha: 1),
                                 NSColor(srgbRed: 0.86, green: 0.95, blue: 0.80, alpha: 1),
                                 NSColor(srgbRed: 0.12, green: 0.42, blue: 0.16, alpha: 1),
                                 NSColor(srgbRed: 0.12, green: 0.42, blue: 0.16, alpha: 1)]
        let size = NSSize(width: CGFloat(tiles) * side, height: CGFloat(tiles) * side)
        // drawn once into a bitmap, so the pattern stays the same as it scrolls
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return NSImage(size: size) }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        for column in 0..<tiles {
            for row in 0..<tiles {
                colors.randomElement()!.setFill()
                NSRect(x: CGFloat(column) * side, y: CGFloat(row) * side, width: side, height: side).fill()
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: size)
        image.addRepresentation(bitmap)
        return image
    }

    override func showWindow(_ sender: Any?) {
        window?.level = .floating
        if window?.isVisible != true { window?.center() }
        super.showWindow(sender)
    }
}
