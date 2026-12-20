import AppKit
import Testing
@testable import FocalKit

/// An auto-hiding scroll bar made AppKit loop forever inside one layout pass (bar appears → text narrows →
/// lines re-wrap → height changes → bar hides …): a 4 KB tqdm log hung Focal at 100% CPU and 1.7 GB.
/// Reproduced 10/10 with classic scroll bars before the fix, 0/10 after. Keep the bar fixed.
@MainActor @Test func textScrollBarNeverAutoHides() throws {
    for type in ["public.plain-text", "public.rtf"] {
        let doc = TextDocument()
        try doc.read(from: Data("line\n".utf8), ofType: "public.plain-text")
        doc.fileType = type
        let controller = TextViewController(document: doc)
        _ = controller.view
        #expect(controller.scrollView.autohidesScrollers == false, "\(type)")
    }
}

/// AppKit scrolls a resized text view to its first character, and misplaces one resized while it joins the scroll view:
/// text opened without its top margin (Markdown without its title), an RTF in the middle of the document.
@MainActor @Test func textOpensAtTheTop() throws {
    Prefs.registerDefaults()   // wrapping on, 18 pt, as in the app (registered values are never written to disk)
    // Every line length from short to several lines, so some always wrap differently when the width changes.
    let long = (0..<300).map { String(repeating: "word ", count: 1 + $0 % 60) }.joined(separator: "\n")
    for type in ["public.plain-text", "net.daringfireball.markdown", "public.rtf"] {
        for second in [false, true] {   // with a mouse attached, windows after the first start with classic scroll bars
            let doc = TextDocument()
            if type == "public.rtf" {
                let text = NSAttributedString(string: long, attributes: [.font: NSFont.systemFont(ofSize: 12)])
                try doc.read(from: try #require(text.rtf(from: NSRange(location: 0, length: text.length))), ofType: type)
            } else {
                try doc.read(from: Data(long.utf8), ofType: type)
            }
            doc.fileType = type
            let controller = TextViewController(document: doc)
            if second { controller.scrollView.scrollerStyle = .legacy }
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 500), styleMask: [.titled, .resizable], backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            window.contentView = controller.view
            window.layoutIfNeeded()
            #expect(controller.textView.frame.origin == .zero, "\(type), second window: \(second), \(controller.textView.frame.origin) \(controller.scrollView.contentView.bounds.origin)")
            #expect(controller.scrollView.contentView.bounds.origin == .zero, "\(type), second window: \(second), \(controller.textView.frame.origin) \(controller.scrollView.contentView.bounds.origin)")
            window.setContentSize(NSSize(width: 700, height: 500))
            window.layoutIfNeeded()
            #expect(controller.scrollView.contentView.bounds.minY == 0, "\(type), narrower window")
            window.close()
            controller.teardown()
        }
    }
}
