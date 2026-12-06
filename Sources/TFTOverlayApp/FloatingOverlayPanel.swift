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
        let newY = max(screenVisible.minY + 8, topY - height)
        let newX: CGFloat
        if oldFrame.midX <= screenVisible.midX {
            newX = max(screenVisible.minX + 8, min(screenVisible.maxX - width - 8, oldFrame.minX))
        } else {
            let rightX = min(screenVisible.maxX - 8, max(screenVisible.minX + width + 8, oldFrame.maxX))
            newX = rightX - width
        }
        let newFrame = NSRect(origin: NSPoint(x: newX, y: newY), size: NSSize(width: width, height: height))
        if self.frame != newFrame {
            self.setFrame(newFrame, display: true, animate: false)
        }
    }

    public func snapToCorner(left: Bool) {
        let cur = self.frame
        let screenVisible = self.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1920, height: 1080)
        let newX = left ? (screenVisible.minX + 14) : (screenVisible.maxX - cur.width - 14)
        let newY = max(screenVisible.minY + 12, screenVisible.maxY - cur.height - 14)
        self.setFrameOrigin(NSPoint(x: newX, y: newY))
    }

    public func updateSizePreservingTopEdge(width: CGFloat, height: CGFloat, anchorCenter: Bool, animated: Bool = false) {
        updateSizePreservingTopRight(width: width, height: height, animated: false)
    }
}
