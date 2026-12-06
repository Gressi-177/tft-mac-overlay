import AppKit
import SwiftUI

@MainActor
public final class FloatingOverlayPanel: NSPanel {
    public init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        self.isFloatingPanel = true
        self.level = .statusBar
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        self.hidesOnDeactivate = false
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
        self.sharingType = .none
        self.isMovableByWindowBackground = true
        self.titleVisibility = .hidden
        self.titlebarAppearsTransparent = true
    }

    override public var canBecomeKey: Bool { !ignoresMouseEvents }
    override public var canBecomeMain: Bool { false }

    public func setGhostMode(_ enabled: Bool) {
        self.ignoresMouseEvents = enabled
        self.isMovableByWindowBackground = !enabled
    }

    public func updateSizePreservingTopRight(width: CGFloat, height: CGFloat, animated: Bool = false) {
        let oldFrame = self.frame
        let screenVisible = self.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1920, height: 1080)
        let topY = min(screenVisible.maxY - 6, oldFrame.maxY)
        let rightX = min(screenVisible.maxX - 8, max(screenVisible.minX + width + 8, oldFrame.maxX))
        let newY = max(screenVisible.minY + 8, topY - height)
        let newOrigin = NSPoint(x: rightX - width, y: newY)
        let newFrame = NSRect(origin: newOrigin, size: NSSize(width: width, height: height))
        self.setFrame(newFrame, display: true, animate: false)
    }

    public func updateSizePreservingTopEdge(width: CGFloat, height: CGFloat, anchorCenter: Bool, animated: Bool = false) {
        updateSizePreservingTopRight(width: width, height: height, animated: false)
    }
}
