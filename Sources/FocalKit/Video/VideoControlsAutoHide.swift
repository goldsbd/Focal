import AppKit
import AVKit

/// Hides the floating controls when AVPlayerView doesn't. AVKit keeps them up for as long as it believes the pointer is
/// over them, and that belief has no timeout: a pointer resting where the bar appears, or a window that moves away from
/// under it (no exit event), held the bar over the movie for good. After a few seconds of playback without any input
/// this fades the bar out the way AVKit does; the next pointer move, click, scroll or key brings it back.
/// (`controlsStyle = .none` is no substitute: it leaves the bar's empty glass pane on the movie.)
final class VideoControlsAutoHide: NSResponder {
    /// Just after AVKit's own 3 s, so its fade runs whenever it works.
    static let delay: TimeInterval = 3.5

    private weak var playerView: AVPlayerView?
    private var timer: Timer?
    private var monitor: Any?
    private var rateObservation: NSKeyValueObservation?
    private var hidByUs = false
    private var lastPointer = NSEvent.mouseLocation
    /// Trimming and AVKit's full screen need the controls left alone.
    var isSuspended = false { didSet { inputHappened() } }

    init(playerView: AVPlayerView, player: AVPlayer) {
        self.playerView = playerView
        super.init()
        playerView.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp, .rightMouseDown, .scrollWheel, .keyDown]) { [weak self] event in
            MainActor.assumeIsolated {
                if let self, event.window === self.playerView?.window { self.inputHappened() }
            }
            return event
        }
        // A pause or the end of the movie brings back a bar hidden here; playing starts the countdown.
        rateObservation = player.observe(\.rate) { [weak self] _, _ in
            DispatchQueue.main.async { self?.inputHappened() }
        }
        inputHappened()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func stop() {
        timer?.invalidate()
        timer = nil
        rateObservation = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        for area in playerView?.trackingAreas ?? [] where area.owner === self { playerView?.removeTrackingArea(area) }
        playerView = nil
    }

    override func mouseEntered(with event: NSEvent) { inputHappened() }
    override func mouseExited(with event: NSEvent) {}

    override func mouseMoved(with event: NSEvent) {
        // A window moving or changing under a resting pointer can report a "move" too.
        let pointer = NSEvent.mouseLocation
        guard pointer != lastPointer else { return }
        lastPointer = pointer
        inputHappened()
    }

    private func inputHappened() {
        guard let playerView else { return }
        if hidByUs {
            hidByUs = false
            Self.controls(in: playerView)?.animator().alphaValue = 1
        }
        if let timer, timer.isValid {
            timer.fireDate = Date(timeIntervalSinceNow: Self.delay)
        } else {
            // Default run-loop mode only: an open controls menu or a drag of the scrubber holds it back.
            timer = Timer.scheduledTimer(withTimeInterval: Self.delay, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.hideIfStuck() }
            }
        }
    }

    private func hideIfStuck() {
        guard let playerView, !isSuspended, !hidByUs, (playerView.player?.rate ?? 0) != 0, NSEvent.pressedMouseButtons == 0,
              let controls = Self.controls(in: playerView), controls.alphaValue > 0 else { return }
        lastPointer = NSEvent.mouseLocation
        hidByUs = true
        controls.animator().alphaValue = 0
        Log.event("video controls hidden (AVKit had left them up)")
    }

    /// The view AVPlayerView fades to hide its controls, found by name (no public API).
    /// Nil until the window has been active: AVKit makes the controls then.
    static func controls(in view: NSView) -> NSView? {
        if String(describing: type(of: view)) == "AVEventPassthroughView" { return view }
        return view.subviews.lazy.compactMap { controls(in: $0) }.first
    }
}
