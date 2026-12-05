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

    override public var canBecomeKey: Bool { true }
    override public var canBecomeMain: Bool { false }

    public func updateSizePreservingTopRight(width: CGFloat, height: CGFloat, animated: Bool = true) {
        let oldFrame = self.frame
        let topY = oldFrame.maxY
        let rightX = oldFrame.maxX
        let newOrigin = NSPoint(x: rightX - width, y: topY - height)
        let newFrame = NSRect(origin: newOrigin, size: NSSize(width: width, height: height))
        self.setFrame(newFrame, display: true, animate: animated)
    }
}
