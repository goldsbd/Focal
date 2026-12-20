import AppKit

/// Scroll bars half again as thick as the system's (26 pt with a 16.5 pt knob instead of 17 and 11), easy to find
/// and grab on a big display, and always visible: a custom scroller that doesn't opt in to the overlay style makes
/// its scroll view use the classic bars whatever the system setting.
final class ThickScroller: NSScroller {
    private static let factor: CGFloat = 1.5

    /// Width the bar takes beside the content, for sizing windows.
    static var width: CGFloat { scrollerWidth(for: .regular, scrollerStyle: .legacy) }

    override class func scrollerWidth(for controlSize: NSControl.ControlSize, scrollerStyle: NSScroller.Style) -> CGFloat {
        (super.scrollerWidth(for: controlSize, scrollerStyle: scrollerStyle) * factor).rounded(.up)
    }

    /// The knob and its track, thickened across the bar; AppKit's own hit testing and dragging follow these.
    override func rect(for part: NSScroller.Part) -> NSRect {
        let r = super.rect(for: part)
        guard part == .knob || part == .knobSlot, !r.isEmpty else { return r }
        if bounds.height >= bounds.width {
            let w = r.width * Self.factor
            return NSRect(x: bounds.midX - w / 2, y: r.minY, width: w, height: r.height)
        }
        let h = r.height * Self.factor
        return NSRect(x: r.minX, y: bounds.midY - h / 2, width: r.width, height: h)
    }

    // AppKit draws the knob and track into private layers of the standard thickness, which cut a thicker knob off
    // (measured: the outer half only). So those stay empty and the bar draws itself.
    override var wantsUpdateLayer: Bool { false }
    override func drawKnob() {}
    override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {}

    override func draw(_ dirtyRect: NSRect) {
        for (part, alpha) in [(NSScroller.Part.knobSlot, 0.06), (.knob, 0.5)] {
            let r = rect(for: part), radius = min(r.width, r.height) / 2
            NSColor.labelColor.withAlphaComponent(alpha).setFill()
            NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill()
        }
    }
}

extension NSScrollView {
    /// Swap in thick bars. Which bars show (`hasVerticalScroller`…) stays as it was.
    func useThickScrollers() {
        let shows = (vertical: hasVerticalScroller, horizontal: hasHorizontalScroller)
        verticalScroller = ThickScroller()
        horizontalScroller = ThickScroller()
        hasVerticalScroller = shows.vertical
        hasHorizontalScroller = shows.horizontal
    }

    /// Drag-to-pan: scroll so the spot grabbed at `start` follows the pointer (window points; `origin` is where the
    /// clip view was then).
    func pan(from start: NSPoint, origin: NSPoint, to current: NSPoint) {
        let clip = contentView
        // Window y grows upward, the document is flipped: dragging up reveals what is below.
        let target = NSPoint(x: origin.x - (current.x - start.x) / magnification, y: origin.y + (current.y - start.y) / magnification)
        clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: target, size: clip.bounds.size)).origin)
        reflectScrolledClipView(clip)
    }
}
