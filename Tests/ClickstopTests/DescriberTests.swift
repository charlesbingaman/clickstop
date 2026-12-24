import Foundation
import Library
import Shoots
import Testing
@testable import Clickstop

/// Captions written by hand are work that nobody wants to do twice.
@MainActor @Suite struct DescriberTests {
    private let place = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    private let shoot = ShootFolder(folder: URL(fileURLWithPath: "/shoots/2026.12.24 Pears", isDirectory: true))

    private func record(_ name: String) -> PhotoRecord {
        let photo = shoot.folder.appendingPathComponent(name)
        return PhotoRecord(id: photo, files: [photo.appendingPathExtension("CR3")], size: 1, modified: Date(timeIntervalSince1970: 0))
    }

    private func describer() -> Describer { Describer(place: place, isKept: false) }

    @Test func keepsWhatSomeoneWrote() async {
        defer { try? FileManager.default.removeItem(at: place) }
        let first = describer(), a = record("A"), b = record("B")
        first.write(caption: "Three pears", keywords: ["pear", "still life"], for: a.id, of: shoot)
        first.save()

        // The file of a shoot is written as a whole. A second caption, before the shoot was opened, must not cost the first.
        let second = describer()
        second.write(caption: "A plum", keywords: [], for: b.id, of: shoot)
        second.save()

        let third = describer()
        await third.know([a, b], of: shoot)
        #expect(third[a.id]?.caption == "Three pears" && third[a.id]?.keywords == ["pear", "still life"] && third[a.id]?.isEdited == true)
        #expect(third[b.id]?.caption == "A plum" && third.left == 0)
    }

    @Test func keepsTheWordsUntilThereAreNewOnes() async throws {
        defer { try? FileManager.default.removeItem(at: place) }
        let describer = describer(), a = record("A"), b = record("B")
        await describer.know([b], of: shoot)
        describer.write(caption: "Three pears", keywords: [], for: a.id, of: shoot)
        // There is no such file, so the Mac cannot describe it.
        describer.again(a, of: shoot)
        #expect(describer.isAsked(for: a.id) && describer[a.id]?.caption == "Three pears")
        for _ in 0..<500 where describer.isAsked(for: a.id) { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!describer.isAsked(for: a.id) && describer.hasFailed(on: a.id) && describer[a.id]?.caption == "Three pears")
        // Describing is off, so the other photo still waits.
        #expect(describer.left == 1 && !describer.hasFailed(on: b.id))
    }
}
