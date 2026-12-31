import AppKit
import Foundation
import Library
import Merging
import Shoots
import Testing
@testable import Clickstop

@MainActor private func until(_ isDone: () -> Bool) async throws {
    for _ in 0..<1000 {
        if isDone() { return }
        try await Task.sleep(for: .milliseconds(10))
    }
    Issue.record("Waited for too long")
}

/// AppKit has a Picture of its own.
private typealias Shown = Clickstop.Picture

/// Focus stacks and brackets seen as one photo, without a window.
@MainActor @Suite struct CombinedPreviewTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let undo = UndoManager()

    /// Squares of many shades, as bright as an exposure makes them. The right side is lit by a window.
    nonisolated private static func picture(stops: Double) -> CGImage {
        let (width, height) = (900, 600), space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        var number: UInt64 = 7
        for y in stride(from: 0, to: height, by: 12) {
            for x in stride(from: 0, to: width, by: 12) {
                number = number &* 6_364_136_223_846_793_005 &+ 1
                let shade = 0.05 + Double(number >> 40 & 255) / 255 * 0.35, light = shade * (x > 600 ? 9 : 1) * pow(2, stops)
                let level = CGFloat(pow(min(light, 1), 1 / 2.2))
                context.setFillColor(CGColor(colorSpace: space, components: [level, level, level, 1])!)
                context.fill(CGRect(x: x, y: y, width: 12, height: 12))
            }
        }
        return context.makeImage()!
    }

    /// Three exposures, and a photo of something else a minute later.
    private func desk() -> PhotoDesk {
        undo.groupsByEvent = false
        let marks = MarkBook(file: folder.appendingPathComponent("marks.json"))
        marks.undo = undo
        let desk = PhotoDesk(marks: marks, loader: PhotoLoader())
        desk.fill([(0.0, 0.0), (1, -2), (2, 2), (60, 0)].enumerated().map { index, shot in
            var facts = PhotoFacts()
            (facts.taken, facts.width, facts.height) = (Date(timeIntervalSince1970: 1_797_984_000 + shot.0), 900, 600)
            (facts.shutter, facts.aperture, facts.iso) = (0.01 * pow(2, shot.1), 8, 100)
            let photo = PhotoRecord(id: folder.appendingPathComponent("P\(index)"), files: [], size: 1, modified: Date(), facts: facts), stops = shot.1
            return CullItem(photo) { _ in Self.picture(stops: stops) }
        })
        desk.previewFolder = { [folder] _ in folder.appendingPathComponent(ShootFiles.previewFolder, isDirectory: true) }
        return desk
    }

    @Test func showsABracketAsOnePhoto() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let desk = desk()
        desk.show(at: 1)
        let series = try #require(desk.series)
        #expect(series.items.map(\.name) == ["P0", "P1", "P2"] && series.kind == .bracket && series.isSure)
        #expect(CombinedPreview.order(series.items, .bracket).first?.name == "P0")
        desk.toggleCombined()
        let preview = try #require(desk.combined)
        try await until { preview.isDone }
        #expect(preview.title == "HDR preview of 3 photos")
        #expect(preview.findings.map(\.words) == ["Highlights hold", "Shadows hold"])
        // The window is white in the middle exposure, and not here.
        let single = try #require(Shown(Self.picture(stops: 0))), picture = try #require(preview.picture)
        func white(_ picture: Shown) -> Int { stride(from: 0.7, to: 0.97, by: 0.01).count { (picture.color(at: CGPoint(x: $0, y: 0.5))?.patch.red ?? 0) > 250 } }
        #expect(white(single) > 5 && white(picture) < white(single) / 2, "\(white(single)) \(white(picture))")
        // Escape goes back to the photo that was open.
        #expect(desk.stepBack() && desk.combined == nil && desk.current?.name == "P1")
    }

    @Test func anotherPhotoEndsIt() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let desk = desk()
        desk.show(at: 0)
        desk.toggleCombined()
        #expect(desk.combined != nil)
        desk.next(1)
        #expect(desk.combined == nil && desk.current?.name == "P1")
        // One that stands alone cannot be combined.
        desk.show(at: 3)
        desk.toggleCombined()
        #expect(desk.combined == nil && desk.said != nil)
    }

    /// The key goes another way than the button and the menu.
    @Test func theFreeVersionOffersPremium() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let desk = desk(), settings = ScreenSettings()
        var offers = 0
        settings.offer = { offers += 1 }
        settings.isBasic = true
        desk.show(at: 0)
        #expect(desk.perform(.combine, settings) && desk.combined == nil && offers == 1)
        settings.isBasic = false
        #expect(desk.perform(.combine, settings) && desk.combined != nil && offers == 1)
    }

    @Test func savesCopiesAndNeverReplacesOne() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let desk = desk()
        desk.show(at: 0)
        desk.toggleCombined()
        let preview = try #require(desk.combined)
        try await until { preview.isDone }
        let target = desk.previewFolder(desk.items[0].id)
        let first = try await preview.save(in: target, turn: .none), bytes = try Data(contentsOf: first), second = try await preview.save(in: target, turn: .right)
        #expect(first.lastPathComponent == "P0 HDR preview.jpg" && second.lastPathComponent == "P0 HDR preview 2.jpg")
        #expect(try Data(contentsOf: first) == bytes)
        #expect(ShootFiles.isPreview(first))
        let turned = try #require(PhotoDecoder.picture(of: second, maxPixels: nil))
        #expect(turned.width == 600 && turned.height == 900)
    }

    @Test func marksGoToAllOfThem() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let desk = desk()
        desk.show(at: 0)
        desk.toggleCombined()
        undo.beginUndoGrouping()
        desk.run(.flag(.pick))
        undo.endUndoGrouping()
        #expect(desk.items.map { desk.marks[$0.id].flag } == [.pick, .pick, .pick, nil])
        undo.undo()
        #expect(desk.items.allSatisfy { desk.marks[$0.id].isEmpty })
        // The sliders are for one photo.
        desk.adjust(.exposure, to: 1)
        #expect(desk.adjustment.isEmpty)
    }

    @Test func saysWhatIsMissing() {
        var gaps = FocusStack.Check()
        (gaps.hasDetail, gaps.between, gaps.wanted) = (true, 0.64, 14)
        let words = CombinedPreview.findings(gaps, count: 7, strays: 1)
        #expect(words.map(\.tone) == [.missing, .missing])
        #expect(words[0].advice?.contains("about 14 photos") == true && words[1].words == "1 photo was left out")
        var lost = Bracket.Check()
        lost.burnt = 0.034
        #expect(CombinedPreview.findings(lost, count: 3, strays: 0).map(\.words) == ["3% is white in every photo", "Shadows hold"])
    }

    @Test func symbolsExist() {
        for name in [ToolSymbol.combined, ToolSymbol.combinedMap, CombinedCard.symbol(.good), CombinedCard.symbol(.missing), CombinedCard.symbol(.note)] {
            #expect(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil, "\(name)")
        }
    }
}
