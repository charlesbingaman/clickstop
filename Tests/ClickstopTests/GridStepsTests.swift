import AppKit
import Library
import Shoots
import SwiftUI
import Testing
@testable import Clickstop

/// The arrow keys in the library, in a window that never comes on screen.
@MainActor
@Suite(.serialized) struct GridStepsTests {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("Grid \(UUID())", isDirectory: true)

    /// Two shoots of this many photos each.
    private func open(_ count: Int) async throws -> (library: LibraryModel, window: NSWindow) {
        _ = NSApplication.shared
        let picture = DemoPicture.jpeg(width: 60, phase: 0)
        for day in 1...2 {
            let folder = root.appendingPathComponent("2026.11.0\(day) Shoot", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for number in 0..<count { try (picture + Data("\(day) \(number)".utf8)).write(to: folder.appendingPathComponent(String(format: "2026.11.0\(day)_Shoot_%05d.JPG", number))) }
        }
        let model = ShootingModel(), marks = MarkBook(file: root.appendingPathComponent("marks/marks.json"))
        let library = LibraryModel(shoots: ShootBook(), marks: marks, loader: PhotoLoader(), only: root)
        library.describer.choices.isOn = false
        library.isOpen = true
        for _ in 0..<1500 where library.counts.all != 2 * count { try await Task.sleep(for: .milliseconds(20)) }
        try #require(library.counts.all == 2 * count)
        let view = LibraryView(model: model, library: library, settings: ScreenSettings(), choice: library.choice, input: InputMonitor()).frame(width: 1100, height: 700)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        for _ in 0..<250 where handles(in: window).isEmpty { try await rest(window) }
        try #require(!handles(in: window).isEmpty)
        return (library, window)
    }

    private func rest(_ window: NSWindow) async throws {
        window.contentView?.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(20))
    }

    private func handles(in window: NSWindow) -> [PhotoHandleView] {
        func all(_ view: NSView) -> [PhotoHandleView] { [view as? PhotoHandleView].compactMap { $0 } + view.subviews.flatMap(all) }
        return window.contentView.map(all) ?? []
    }

    /// Whether all of the chosen photo shows, below the name of its shoot.
    private func isShown(_ library: LibraryModel, _ window: NSWindow) -> Bool {
        guard let photo = library.activeItem?.record.files, let handle = handles(in: window).first(where: { $0.files() == photo }),
              let scroll = handle.enclosingScrollView else { return false }
        let place = handle.convert(handle.bounds, to: nil), page = scroll.contentView.convert(scroll.contentView.bounds, to: nil)
        return place.maxY <= page.maxY - 35 && place.minY >= page.minY - 2
    }

    @Test func anArrowKeyBringsItsPhotoIntoSight() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let (library, window) = try await open(Int(ProcessInfo.processInfo.environment["GRID"] ?? "") ?? 400)
        var hidden: [String] = [], stall = 0.0, sums: [String: [Double]] = [:]
        func go(_ name: String, _ step: () -> Void) async throws {
            let began = ContinuousClock.now; var last = began; stall = 0
            step()
            window.contentView?.layoutSubtreeIfNeeded(); stall = (ContinuousClock.now - last) / .milliseconds(1)
            for _ in 0..<50 where !isShown(library, window) { last = .now; try await rest(window); stall = max(stall, (ContinuousClock.now - last) / .milliseconds(1)) }
            sums[name, default: []].append(stall); if name == "end" || name == "home" { print("STRESS \(name): \(Int((ContinuousClock.now - began) / .milliseconds(1))) ms, stall \(Int(stall))") }
            if !isShown(library, window) { print("STRESS hidden", handles(in: window).count, handles(in: window).map { $0.convert($0.bounds, to: nil).minY }.min() ?? 0, handles(in: window).first?.enclosingScrollView.map { ($0.documentView!.frame, $0.contentView.bounds, $0.contentView.convert($0.contentView.bounds, to: nil)) } as Any); hidden.append("\(name) to \(library.active?.lastPathComponent ?? "none")") }
        }
        try await go("first") { library.move(.right, columns: 4, extends: false) }
        for _ in 0..<30 { try await go("right") { library.move(.right, columns: 4, extends: false) } }
        for _ in 0..<30 { try await go("down") { library.move(.down, columns: 4, extends: false) } }
        for _ in 0..<30 { try await go("up") { library.move(.up, columns: 4, extends: false) } }
        try await go("end") { library.move(.last, columns: 4, extends: false) }
        for _ in 0..<10 { try await go("up from the end") { library.move(.up, columns: 4, extends: false) } }
        try await go("home") { library.move(.first, columns: 4, extends: false) }
        for (name, all) in sums { print("STRESS \(name): median \(Int(all.sorted()[all.count / 2])), most \(Int(all.max() ?? 0)) ms") }
        print("STRESS hidden \(hidden.count)", hidden.prefix(4))
        #expect(hidden.isEmpty)
        window.close()
    }
}
