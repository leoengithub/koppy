import AppKit
import SwiftUI

@MainActor
final class PanelController {
    let window: NSPanel
    private weak var owner: KoppyController?
    private var compactFrame: NSRect = .zero
    private var resignObserver: NSObjectProtocol?

    init(owner: KoppyController) {
        self.owner = owner
        // Non-activating so the panel takes keyboard focus without asking macOS to
        // activate Koppy; that request can be declined, leaving the panel unfocused.
        // A titled window keeps the system's rounded window shape, which is also the shape
        // the window server blurs behind it; a borderless one blurs a plain rectangle and
        // shows light wedges past the rounded content corners.
        window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 350),
                         styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
                         backing: .buffered, defer: false)
        window.title = "Koppy"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.standardWindowButton(.closeButton)?.isHidden = true
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.isMovableByWindowBackground = false
        window.isFloatingPanel = true
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.backgroundColor = .clear
        window.isOpaque = false
        // The system shadow is cast from the window's alpha, so under a translucent panel it
        // darkens the edge into a ring and follows the shape unevenly at the corners. The
        // panel draws its own hairline outline instead.
        window.hasShadow = false
        window.contentView = NSHostingView(rootView: HistoryPanelView(controller: owner))
        // Koppy is usually not the active app, so hide when focus moves elsewhere.
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.hide() }
        }
    }

    var isShowing: Bool { window.isVisible && window.isKeyWindow }

    func showCompact() {
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
        guard let screen else { return }
        let bounds = screen.visibleFrame
        let size = NSSize(width: min(360, bounds.width - 24), height: min(350, bounds.height - 24))
        let x = min(max(pointer.x + 14, bounds.minX + 12), bounds.maxX - size.width - 12)
        let y = min(max(pointer.y - size.height + 20, bounds.minY + 12), bounds.maxY - size.height - 12)
        compactFrame = NSRect(origin: NSPoint(x: x, y: y), size: size)
        window.setFrame(compactFrame, display: true, animate: false)
        window.makeKeyAndOrderFront(nil)
    }

    func expand() {
        let screen = window.screen ?? NSScreen.main
        guard let screen else { return }
        let bounds = screen.visibleFrame
        let width = min(440, bounds.width - 24)
        let frame = NSRect(x: bounds.maxX - width - 12,
                           y: bounds.minY + 12,
                           width: width,
                           height: bounds.height - 24)
        window.setFrame(frame, display: true,
                        animate: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        window.makeKeyAndOrderFront(nil)
    }

    func collapse() {
        window.setFrame(compactFrame, display: true,
                        animate: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        window.makeKeyAndOrderFront(nil)
    }

    /// Moves keyboard focus into the search field. The field may not be in the view
    /// tree yet (compact reveals it on demand), so retry briefly.
    func focusSearchField() {
        for delay in [0.0, 0.05, 0.12] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, let field = self.searchField() else { return }
                if !(self.window.firstResponder is NSText) {
                    self.window.makeFirstResponder(field)
                }
                // Seeded text must not be selected, or the next key would replace it.
                if let editor = self.window.firstResponder as? NSText,
                   editor.selectedRange.length > 0,
                   editor.selectedRange.length == (editor.string as NSString).length {
                    editor.selectedRange = NSRange(location: editor.selectedRange.length, length: 0)
                }
            }
        }
    }

    func blurSearch() {
        if window.firstResponder is NSText { window.makeFirstResponder(nil) }
    }

    private func searchField() -> NSTextField? {
        func find(in view: NSView) -> NSTextField? {
            if let field = view as? NSTextField, field.isEditable { return field }
            for sub in view.subviews { if let found = find(in: sub) { return found } }
            return nil
        }
        return window.contentView.flatMap(find(in:))
    }

    func hide() {
        window.orderOut(nil)
    }
}
