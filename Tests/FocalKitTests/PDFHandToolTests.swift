import AppKit
import PDFKit
import Testing
@testable import FocalKit

/// The hand in a PDF showed a hand but selected text: a 200 pt drag selected 730 characters and moved the page 0 pt.
@MainActor private final class PDFWindow {
    let document = PDFFileDocument()
    let markup = MarkupState()
    let controller: PDFViewerController
    let window: NSWindow

    /// Six pages of text in a 700 × 600 window; page 1 has a link to page 5 and a text field.
    init() throws {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let consumer = try #require(CGDataConsumer(data: data))
        let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
        let text = (0..<38).map { "Line \($0): the quick brown fox jumps over the lazy dog." }.joined(separator: "\n") as NSString
        for page in 0..<6 {
            context.beginPDFPage(nil)
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            text.draw(in: CGRect(x: 60, y: 40, width: 500, height: 690), withAttributes: [.font: NSFont.systemFont(ofSize: 14)])
            // Links through Core Graphics: PDFKit drops a new link's target page when it writes the file.
            if page == 0 { context.setDestination("five" as CFString, for: Self.link) }
            if page == 4 { context.addDestination("five" as CFString, at: CGPoint(x: 0, y: 792)) }
            context.endPDFPage()
        }
        context.closePDF()
        let pdf = try #require(PDFDocument(data: data as Data))
        let field = PDFAnnotation(bounds: Self.field, forType: .widget, withProperties: nil)
        field.widgetFieldType = .text
        field.fieldName = "name"
        try #require(pdf.page(at: 0)).addAnnotation(field)

        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: file) }
        try #require(pdf.write(to: file))
        try document.read(from: file, ofType: "com.adobe.pdf")
        document.fileType = "com.adobe.pdf"
        markup.isVisible = true
        controller = PDFViewerController(document: document, markup: markup)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = controller
        window.setContentSize(NSSize(width: 700, height: 600))
        controller.view.layoutSubtreeIfNeeded()
        controller.pdfView.scaleFactor = 1.5
        controller.pdfView.layoutDocumentView()
        controller.goTo(0)
    }

    static let link = CGRect(x: 55, y: 740, width: 170, height: 26)
    static let field = CGRect(x: 320, y: 740, width: 200, height: 26)

    var scroll: NSScrollView { get throws { try #require(controller.pdfView.documentView?.enclosingScrollView) } }

    func event(_ type: NSEvent.EventType, _ at: NSPoint, _ flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(with: type, location: at, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber,
                                        context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }

    func takes(_ at: NSPoint, _ type: NSEvent.EventType = .leftMouseDown, _ flags: NSEvent.ModifierFlags = []) throws -> Bool {
        controller.overlayTakesMouse(at: controller.pdfView.convert(at, from: nil), for: try event(type, at, flags))
    }

    func drag(from: NSPoint, to: NSPoint, middle: Bool = false) throws {
        controller.markupMouse(.down, try event(middle ? .otherMouseDown : .leftMouseDown, from))
        controller.markupMouse(.dragged, try event(middle ? .otherMouseDragged : .leftMouseDragged, to))
        controller.markupMouse(.up, try event(middle ? .otherMouseUp : .leftMouseUp, to))
    }

    func inWindow(_ p: CGPoint, page: Int = 0) throws -> NSPoint {
        let page = try #require(document.pdf.page(at: page))
        return controller.pdfView.convert(controller.pdfView.convert(p, from: page), to: nil)
    }

    func key(_ characters: String, code: UInt16 = 0) throws -> NSEvent {
        try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                      context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
    }
}

@MainActor @Test func pdfHandDragsThePageUnderThePointer() throws {
    let w = try PDFWindow(), clip = try w.scroll.contentView
    let before = clip.bounds.origin
    #expect(w.controller.activeTool == .select)
    #expect(try w.takes(NSPoint(x: 350, y: 300)))
    try w.drag(from: NSPoint(x: 350, y: 300), to: NSPoint(x: 320, y: 450))
    // 1.5× zoom: 150 window points are 100 page points.
    #expect(abs(clip.bounds.minY - before.y - 100) < 1)
    #expect(abs(clip.bounds.minX - before.x - 20) < 1)
    #expect(w.controller.pdfView.currentSelection == nil)
}

@MainActor @Test func pdfSelectTextToolLeavesTheMouseToPDFKit() throws {
    let w = try PDFWindow()
    w.markup.tool = .selectText
    #expect(try !w.takes(NSPoint(x: 350, y: 300)))
    // Space or the middle button still drags the page.
    #expect(try w.takes(NSPoint(x: 350, y: 300), .otherMouseDown))
    #expect(w.controller.toolKeyDown(try w.key(" ", code: 49)))
    #expect(try w.takes(NSPoint(x: 350, y: 300)))
}

@MainActor @Test func pdfHandLeavesFieldsScrollBarsWheelAndMenuAlone() throws {
    let w = try PDFWindow(), middle = NSPoint(x: 350, y: 300)
    #expect(try !w.takes(w.inWindow(CGPoint(x: PDFWindow.field.midX, y: PDFWindow.field.midY))))
    let bar = try #require(w.scroll.verticalScroller)
    #expect(try !w.takes(bar.convert(NSPoint(x: bar.bounds.midX, y: bar.bounds.midY), to: nil)))
    #expect(try !w.takes(middle, .rightMouseDown))
    #expect(try !w.takes(middle, .leftMouseDown, .control))
    let wheel = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 3, wheel2: 0, wheel3: 0).flatMap(NSEvent.init))
    #expect(!w.controller.overlayTakesMouse(at: w.controller.pdfView.convert(middle, from: nil), for: wheel))
}

@MainActor @Test func pdfHandClickFollowsALinkButADragFromItPans() throws {
    let w = try PDFWindow(), link = try w.inWindow(CGPoint(x: PDFWindow.link.midX, y: PDFWindow.link.midY))
    #expect(try w.takes(link))
    try w.drag(from: link, to: NSPoint(x: link.x, y: link.y + 90))
    #expect(w.controller.currentPageIndex == 0)
    let again = try w.inWindow(CGPoint(x: PDFWindow.link.midX, y: PDFWindow.link.midY))
    try w.drag(from: again, to: again)
    #expect(w.controller.currentPageIndex == 4)
}

@MainActor @Test func pdfHandAndTextToolWorkWithoutTheMarkupBar() throws {
    let w = try PDFWindow()
    w.markup.tool = .pen
    w.markup.isVisible = false
    #expect(w.controller.activeTool == .select)
    #expect(!w.controller.toolKeyDown(try w.key("p")))
    #expect(w.controller.toolKeyDown(try w.key("i")))
    #expect(w.controller.activeTool == .selectText)
    #expect(w.controller.toolKeyDown(try w.key("v")))
    #expect(w.controller.activeTool == .select)
    #expect(!w.controller.toolKeyDown(try w.key(" ", code: 49)))   // Space pages down while the hand is picked
}

/// PDFView's gesture recognizers (table-cell drag) see a subview's events first: inside the PDF view the overlay never
/// got the mouse once PDFKit had found a table, and the hand and the drawing tools selected text.
@MainActor @Test func pdfOverlayIsNotInsideThePDFView() throws {
    let c = try PDFWindow().controller
    #expect(!c.overlay.isDescendant(of: c.pdfView))
    #expect(c.overlay.frame == c.pdfView.frame)
    #expect(c.overlay.isFlipped == c.pdfView.isFlipped)
}

@MainActor @Test func pdfPointerMatchesTheTool() throws {
    let c = try PDFWindow().controller
    #expect(c.toolCursor(over: [.pageArea, .textArea]) == .openHand)
    #expect(c.toolCursor(over: [.pageArea, .linkArea]) == nil)   // PDFKit's pointing hand
    c.markup.tool = .selectText
    #expect(c.toolCursor(over: [.pageArea, .textArea]) == nil)   // PDFKit's I-beam
    c.spaceHeld = true
    #expect(c.toolCursor(over: [.pageArea, .textArea]) == .openHand)
    c.spaceHeld = false
    c.markup.tool = .pen
    #expect(c.toolCursor(over: [.pageArea, .textArea]) == .crosshair)
}

/// What PDFKit returns for cells of a table it has found: the right characters, no position.
private final class UnplacedSelection: PDFSelection {
    var wrapped: PDFSelection?
    override var pages: [PDFPage] { wrapped?.pages ?? [] }
    override func selectionsByLine() -> [PDFSelection] { [self] }
    override func bounds(for page: PDFPage) -> NSRect { .null }
    override func numberOfTextRanges(on page: PDFPage) -> Int { wrapped?.numberOfTextRanges(on: page) ?? 0 }
    override func range(at index: Int, on page: PDFPage) -> NSRange { wrapped?.range(at: index, on: page) ?? NSRange() }
}

@MainActor @Test func pdfTableSelectionsCanBeHighlighted() throws {
    let w = try PDFWindow(), page = try #require(w.document.pdf.page(at: 0))
    let placed = try #require(page.selection(for: NSRange(location: 120, length: 20)))
    let lost = UnplacedSelection(document: w.document.pdf)
    lost.wrapped = placed
    let boxes = PDFMarks.lineBoxes(of: lost)
    #expect(boxes.map(\.box) == [placed.bounds(for: page)])
    #expect(boxes.first?.page === page)
}

@MainActor @Test func pdfDeleteAndReturnKeysReachTheMarks() throws {
    let w = try PDFWindow(), page = try #require(w.document.pdf.page(at: 0))
    let mark = PDFMarks.redaction(CGRect(x: 100, y: 100, width: 50, height: 50))
    w.document.add(mark, to: page, name: "Add Redaction")
    #expect(!w.controller.toolKeyDown(try w.key("\u{7f}", code: 51)))   // nothing selected: not ours
    w.controller.selectedMark = (mark, page)
    #expect(w.controller.toolKeyDown(try w.key("\u{7f}", code: 51)))
    #expect(!page.annotations.contains(mark))
    w.controller.pendingCrop = (page, CGRect(x: 100, y: 100, width: 300, height: 400))
    #expect(w.controller.toolKeyDown(try w.key("\r", code: 36)))
    #expect(page.bounds(for: .cropBox) == CGRect(x: 100, y: 100, width: 300, height: 400))
}

@Test func markupToolKeysAreUnique() {
    for tools in [MarkupState.Tool.imageTools, MarkupState.Tool.pdfTools] {
        #expect(Set(tools.map(\.shortcut)).count == tools.count)
    }
}

@MainActor @Test func scrollBarsAreHalfAgainAsThick() throws {
    let standard = NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
    #expect(ThickScroller.width == (standard * 1.5).rounded(.up))
    func bars(_ type: NSScroller.Type?) throws -> NSScrollView {
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 300, height: 300))
        scroll.scrollerStyle = .legacy
        scroll.hasVerticalScroller = true
        if type != nil { scroll.useThickScrollers() }
        scroll.documentView = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 2000))
        scroll.tile()
        return scroll
    }
    let plain = try bars(nil), thick = try bars(ThickScroller.self)
    #expect(!thick.hasHorizontalScroller)
    thick.scrollerStyle = .overlay
    #expect(thick.scrollerStyle == .legacy)   // always visible, whatever the system setting
    let a = try #require(plain.verticalScroller), b = try #require(thick.verticalScroller)
    #expect(abs(b.rect(for: .knob).width - a.rect(for: .knob).width * 1.5) < 0.01)
    #expect(b.bounds.contains(b.rect(for: .knob)))
    let pdf = try PDFWindow()
    #expect(try pdf.scroll.verticalScroller is ThickScroller)
    #expect(try pdf.scroll.horizontalScroller is ThickScroller)
}
