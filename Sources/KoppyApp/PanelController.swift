import AppKit
import SwiftUI

@MainActor
final class PanelController {
    let window: NSPanel
    private weak var owner: KoppyController?
    private var compactFrame: NSRect = .zero

    init(owner: KoppyController) {
        self.owner = owner
        window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 350),
                         styleMask: [.titled, .fullSizeContentView],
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
        window.hidesOnDeactivate = true
        window.isReleasedWhenClosed = false
        window.backgroundColor = .clear
        window.contentView = NSHostingView(rootView: HistoryPanelView(controller: owner))
    }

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
        NSApp.activate(ignoringOtherApps: true)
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

    func hide() {
        window.orderOut(nil)
    }
}
