import AppKit
import Looks
import SwiftUI

/// In full screen the Mac moves the title and the toolbar into a window of its own that lies over ours. There they get the
/// Mac's gray, whatever is behind the toolbar in our window. So this puts the color of the look into that window too.
struct FullScreenBar: NSViewRepresentable {
    @Environment(\.looked) private var looked

    func makeNSView(context: Context) -> Painter { Painter() }
    func updateNSView(_ painter: Painter, context: Context) { painter.shade = looked.tones[.bar] }

    final class Painter: NSView {
        var shade = Shade.black {
            didSet { if shade != oldValue { paint() } }
        }
        private let ground = Ground()

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            guard let window else { return ground.removeFromSuperview() }
            for name in [NSWindow.willEnterFullScreenNotification, NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(change), name: name, object: window)
            }
            paint()
        }

        @objc private func change() {
            paint()
            // While it says that it will, the bar is still in our window.
            Task { self.paint() }
        }

        private func paint() {
            guard let window, let bar = window.standardWindowButton(.closeButton)?.superview, let place = bar.window, place !== window else { return ground.removeFromSuperview() }
            ground.layer?.backgroundColor = NSColor(Color(shade)).cgColor
            guard ground.superview !== bar else { return }
            // Over the Mac's own background, and below the first view that holds a button or the title.
            let items = window.toolbar?.items.compactMap(\.view) ?? []
            let first = bar.subviews.first { view in view is NSControl || items.contains { $0.isDescendant(of: view) } }
            ground.frame = bar.bounds
            bar.addSubview(ground, positioned: .below, relativeTo: first)
        }
    }

    private final class Ground: NSView {
        init() {
            super.init(frame: .zero)
            wantsLayer = true
            autoresizingMask = [.width, .height]
        }

        required init?(coder: NSCoder) { nil }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
