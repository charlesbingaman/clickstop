import AppKit
import Manual
import SwiftUI

/// Where the things are that the tour points at.
@MainActor
enum TourSpots {
    private static var views: [TourSpot: NSHashTable<NSView>] = [:]
    /// What stands in the toolbar is found there. SwiftUI may draw such an item anew at any time.
    private static let items: [TourSpot: String] = [
        .shoot: "shoot", .place: "place", .importing: "import", .mode: "mode", .client: "client", .setups: "setups", .camera: "camera",
        .cameraSettings: "image", .series: "series", .onSet: "onSet",
    ]

    fileprivate static func add(_ view: NSView, for spot: TourSpot) {
        // Not with a default value: calling a method of an object only reads it, and it would never be kept.
        let table = views[spot] ?? .weakObjects()
        table.add(view)
        views[spot] = table
    }

    /// Measured from the window's lower left. Nil if it is not on screen.
    static func frame(of spot: TourSpot, in window: NSWindow) -> CGRect? {
        if let item = item(for: spot, in: window), let view = item.view, let frame = frame(of: view, in: window) { return frame }
        // The dials are several views.
        return views[spot]?.allObjects.compactMap { frame(of: $0, in: window) }.reduce(CGRect?.none) { $0?.union($1) ?? $1 }
    }

    static func isInToolbar(_ spot: TourSpot) -> Bool { items[spot] != nil || spot == .search }

    /// Whether its button has no room in the toolbar and stands in the menu at the toolbar's end.
    static func isInMoreMenu(_ spot: TourSpot, in window: NSWindow) -> Bool {
        guard let toolbar = window.toolbar, toolbar.isVisible else { return false }
        return item(for: spot, among: toolbar.visibleItems ?? []) == nil && item(for: spot, among: toolbar.items) != nil
    }

    private static func item(for spot: TourSpot, in window: NSWindow) -> NSToolbarItem? { item(for: spot, among: window.toolbar?.visibleItems ?? []) }

    private static func item(for spot: TourSpot, among all: [NSToolbarItem]) -> NSToolbarItem? {
        if spot == .search { return all.first { $0 is NSSearchToolbarItem } }
        guard let name = items[spot] else { return nil }
        return all.first { $0.itemIdentifier.rawValue == name } ?? all.first { $0.itemIdentifier.rawValue.hasSuffix(name) }
    }

    private static func frame(of view: NSView, in window: NSWindow) -> CGRect? {
        guard view.window === window, !view.isHiddenOrHasHiddenAncestor else { return nil }
        let frame = view.convert(view.bounds, to: nil)
        return frame.width > 4 && frame.height > 4 ? frame : nil
    }
}

private struct SpotMarker: NSViewRepresentable {
    let spot: TourSpot

    final class Marker: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> Marker {
        let view = Marker()
        TourSpots.add(view, for: spot)
        return view
    }

    func updateNSView(_ view: Marker, context: Context) {}
}

extension View {
    /// The tour can draw a ring around this.
    func tourSpot(_ spot: TourSpot) -> some View { background(SpotMarker(spot: spot)) }
}
