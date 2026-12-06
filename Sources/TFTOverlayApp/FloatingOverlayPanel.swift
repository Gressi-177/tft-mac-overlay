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
        self.hasShadow = true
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

    public func updateSizePreservingTopRight(width: CGFloat, height: CGFloat, animated: Bool = true) {
        let oldFrame = self.frame
        let topY = oldFrame.maxY
        let rightX = oldFrame.maxX
        let newOrigin = NSPoint(x: rightX - width, y: topY - height)
        let newFrame = NSRect(origin: newOrigin, size: NSSize(width: width, height: height))
        self.setFrame(newFrame, display: true, animate: animated)
    }

    /// Preserves the top edge of the Top Dock while centering or keeping horizontal alignment within screen bounds.
    public func updateSizePreservingTopEdge(width: CGFloat, height: CGFloat, anchorCenter: Bool, animated: Bool = false) {
        let oldFrame = self.frame
        let topY = oldFrame.maxY
        let screenVisible = self.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1920, height: 1080)

        var newX: CGFloat = anchorCenter ? (oldFrame.midX - width * 0.5) : (oldFrame.maxX - width)
        newX = max(screenVisible.minX + 8, min(screenVisible.maxX - width - 8, newX))
        let newY = max(screenVisible.minY + 8, topY - height)

        let newFrame = NSRect(origin: NSPoint(x: newX, y: newY), size: NSSize(width: width, height: height))
        self.setFrame(newFrame, display: true, animate: animated)
    }
}
