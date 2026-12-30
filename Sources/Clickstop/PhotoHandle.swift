import AppKit
import SwiftUI

/// Lies over a photo and takes clicks, drags and the menu. Photos can be dragged to the Finder and to other apps,
/// always as copies: SwiftUI alone would let the Finder move them out of their shoot.
struct PhotoHandle<Items: View>: NSViewRepresentable {
    /// What a drag that starts here takes along.
    let files: () -> [URL]
    let picture: () -> CGImage?
    /// The keys that are held, and how many clicks.
    let click: (NSEvent.ModifierFlags, Int) -> Void
    /// Told where the photo is on screen.
    var seat: (PhotoHandleView) -> Void = { _ in }
    @ViewBuilder let menu: () -> Items

    func makeNSView(context: Context) -> PhotoHandleView { PhotoHandleView() }

    func updateNSView(_ view: PhotoHandleView, context: Context) {
        view.files = files
        seat(view)
        view.picture = picture
        view.click = click
        view.menuMaker = {
            guard #available(macOS 14.4, *) else { return nil }
            return NSHostingMenu(rootView: menu())
        }
    }
}

final class PhotoHandleView: NSView, NSDraggingSource {
    fileprivate(set) var files: () -> [URL] = { [] }
    fileprivate(set) var picture: () -> CGImage? = { nil }
    fileprivate(set) var click: (NSEvent.ModifierFlags, Int) -> Void = { _, _ in }
    fileprivate(set) var menuMaker: () -> NSMenu? = { nil }
    private var pressed: NSEvent?

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func isAccessibilityElement() -> Bool { false }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { return super.mouseDown(with: event) }
        pressed = event
    }

    override func mouseUp(with event: NSEvent) {
        guard pressed != nil else { return }
        pressed = nil
        click(event.modifierFlags, event.clickCount)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let pressed else { return }
        let travel = hypot(event.locationInWindow.x - pressed.locationInWindow.x, event.locationInWindow.y - pressed.locationInWindow.y)
        guard travel > 5 else { return }
        self.pressed = nil
        let picture = picture().map { NSImage(cgImage: $0, size: NSSize(width: $0.width / 4, height: $0.height / 4)) }
        let place = convert(event.locationInWindow, from: nil)
        let items = files().prefix(1000).enumerated().map { index, file -> NSDraggingItem in
            let item = NSDraggingItem(pasteboardWriter: file as NSURL)
            let image = index < 4 ? picture ?? NSWorkspace.shared.icon(forFile: file.path) : nil
            let size = image?.size ?? NSSize(width: 1, height: 1)
            item.setDraggingFrame(NSRect(x: place.x - size.width / 2, y: place.y - size.height / 2, width: size.width, height: size.height), contents: image)
            return item
        }
        guard !items.isEmpty else { return }
        beginDraggingSession(with: Array(items), event: pressed, source: self).draggingFormation = .pile
    }

    /// Scrolls as little as it takes to show all of the photo, and this much above it. False if it is not on screen just now.
    func bringIntoSight(roomAbove: CGFloat) -> Bool {
        guard window != nil, let page = enclosingScrollView?.documentView, bounds.height > 0 else { return false }
        var place = page.convert(bounds, from: self)
        place.size.height += roomAbove
        if page.isFlipped { place.origin.y -= roomAbove }
        page.scrollToVisible(place)
        return true
    }

    var pageHeight: CGFloat { enclosingScrollView?.contentView.bounds.height ?? 0 }

    /// Brings what is this far below the photo to the middle of the page.
    func scroll(by distance: CGFloat) {
        guard let scroll = enclosingScrollView, let page = scroll.documentView else { return }
        let place = page.convert(bounds, from: self), seen = scroll.contentView.bounds
        let y = (page.isFlipped ? place.midY + distance : place.midY - distance) - seen.height / 2
        scroll.contentView.scroll(to: NSPoint(x: seen.minX, y: min(max(y, page.frame.minY), max(page.frame.minY, page.frame.maxY - seen.height))))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    override func menu(for event: NSEvent) -> NSMenu? { menuMaker() }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }
    /// Command would otherwise turn the copy into a move.
    func ignoreModifierKeys(for session: NSDraggingSession) -> Bool { true }
}
