import AppKit
import Library

/// Answers Copy and Paste in the Edit menu for photos. It comes after the window in the chain that the Mac asks, so a field that
/// someone types in always goes first, and it works wherever a photo is large and nothing has the focus.
@MainActor
final class PhotoClipboard: NSResponder, NSMenuItemValidation {
    var actions: AppActions?

    /// Call when the window is known.
    func join(_ window: NSWindow) {
        guard window.nextResponder !== self else { return }
        nextResponder = window.nextResponder
        window.nextResponder = self
    }

    @objc func copy(_ sender: Any?) { actions?.copyPhotos?() }
    @objc func paste(_ sender: Any?) { actions?.pastePhotos?() }

    /// As in the Finder, where a click on a folder and Command-A select what is in it.
    /// - Returns: false if the photos of a shoot do not show.
    func selectAll() -> Bool {
        guard let actions, !actions.hasSheet, actions.isGrid else { return false }
        actions.library.selectAll()
        return true
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(copy(_:)): actions?.copyPhotos != nil
        case #selector(paste(_:)): actions?.pastePhotos != nil
        default: true
        }
    }
}

extension NSEvent {
    /// Command-A.
    var isSelectAll: Bool { charactersIgnoringModifiers == "a" && modifierFlags.intersection([.command, .shift, .option, .control]) == .command }
}

extension AppActions {
    /// The selected photos of the library, or those that are large. Nil if there are none.
    var copyPhotos: (() -> Void)? {
        guard !hasSheet else { return nil }
        let desk = shown
        let photos = (desk.combined?.items ?? (isGrid ? library.selectedItems : desk.isComparing ? desk.compared : [desk.current].compactMap { $0 })).filter { !$0.record.files.isEmpty }
        return photos.isEmpty ? nil : { library.putOnClipboard(photos) }
    }

    /// Into the shoot that shows in the library. Nil if there is nothing to paste.
    var pastePhotos: (() -> Void)? {
        !hasSheet && isGrid && LibraryModel.holdsFiles() ? { library.paste() } : nil
    }
}
