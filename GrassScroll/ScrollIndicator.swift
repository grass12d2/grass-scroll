import AppKit

/// The auto-scroll origin mark: a black dot where auto-scroll started, and one black arrow, out of
/// eight, for the direction it is scrolling. The system pointer is never hidden.
@MainActor
final class ScrollIndicator {
    static let diameter: CGFloat = 32

    static func frame(at point: NSPoint) -> NSRect {
        NSRect(x: (point.x - diameter / 2).rounded(), y: (point.y - diameter / 2).rounded(),
               width: diameter, height: diameter)
    }

    private var panel: NSPanel?
    private var glyph: ScrollIndicatorGlyph?
    private var horizontalEnabled = false
    private var direction = ScrollDirection()

    var isVisible: Bool { panel?.isVisible ?? false }

    func show(at point: NSPoint, horizontalEnabled: Bool) {
        hide()
        let frame = Self.frame(at: point)
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]

        let glyph = ScrollIndicatorGlyph(frame: NSRect(origin: .zero, size: frame.size))
        panel.contentView = glyph
        self.panel = panel
        self.glyph = glyph
        update(horizontalEnabled: horizontalEnabled)
        panel.orderFrontRegardless()
    }

    func update(horizontalEnabled: Bool) {
        self.horizontalEnabled = horizontalEnabled
        if !horizontalEnabled { direction.horizontal = 0 }
        refresh()
    }

    func updateDirection(_ nextDirection: ScrollDirection) {
        guard direction != nextDirection, glyph != nil else { return }
        direction = nextDirection
        refresh()
    }

    private func refresh() {
        guard let glyph else { return }
        let label = (horizontalEnabled ? "Horizontal and vertical" : "Vertical") + " auto-scroll anchor"
        glyph.setAccessibilityLabel(direction.label.map { "\(label), scrolling \($0)" } ?? label)
        glyph.update(horizontalEnabled: horizontalEnabled, direction: direction)
    }

    func hide() {
        panel?.close()
        panel = nil
        glyph = nil
        direction = ScrollDirection()
    }
}

@MainActor
final class ScrollIndicatorGlyph: NSView {
    private(set) var horizontalEnabled = false
    private(set) var direction = ScrollDirection()

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
    }

    required init?(coder: NSCoder) { nil }

    /// The one arrow drawn, out of eight: the current direction, including diagonals, or none while still.
    var shownArrow: (x: Int, y: Int)? {
        let x = horizontalEnabled ? direction.horizontal : 0
        guard x != 0 || direction.vertical != 0 else { return nil }
        return (x, direction.vertical)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let radius = bounds.width * 0.07
        var shapes = [NSBezierPath(ovalIn: NSRect(x: center.x - radius, y: center.y - radius,
                                                  width: radius * 2, height: radius * 2))]
        if let arrow = shownArrow { shapes.append(arrowPath(x: CGFloat(arrow.x), y: CGFloat(arrow.y), center: center)) }
        // No badge behind them, so a thin white edge keeps them visible over dark content.
        NSColor.white.setStroke()
        for shape in shapes {
            shape.lineWidth = 2
            shape.lineJoinStyle = .round
            shape.stroke()
        }
        NSColor.black.setFill()
        for shape in shapes { shape.fill() }
    }

    /// A solid triangle pointing away from the centre, in one of eight directions.
    private func arrowPath(x: CGFloat, y: CGFloat, center: CGPoint) -> NSBezierPath {
        let length = (x * x + y * y).squareRoot()
        let (dx, dy) = (x / length, y / length)
        let tipDistance = bounds.width * 0.42
        let baseDistance = bounds.width * 0.18
        let halfWidth = bounds.width * 0.17
        let tip = CGPoint(x: center.x + dx * tipDistance, y: center.y + dy * tipDistance)
        let base = CGPoint(x: center.x + dx * baseDistance, y: center.y + dy * baseDistance)
        let wing = CGPoint(x: -dy * halfWidth, y: dx * halfWidth)
        let path = NSBezierPath()
        path.move(to: tip)
        path.line(to: CGPoint(x: base.x + wing.x, y: base.y + wing.y))
        path.line(to: CGPoint(x: base.x - wing.x, y: base.y - wing.y))
        path.close()
        return path
    }

    func update(horizontalEnabled: Bool, direction: ScrollDirection) {
        self.horizontalEnabled = horizontalEnabled
        self.direction = direction
        needsDisplay = true
    }
}
