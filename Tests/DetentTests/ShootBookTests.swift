import Cameras
import Foundation
import Shoots
import Testing
@testable import Detent

/// Where new shoots go.
@MainActor @Suite struct ShootBookTests {
    @Test func aChosenFolderIsForNewShoots() {
        // Nothing here waits, so no other test sees what is saved in between.
        let before = Storage.defaults.data(forKey: "shoots")
        defer { Storage.defaults.set(before, forKey: "shoots") }
        Storage.defaults.removeObject(forKey: "shoots")
        let first = URL(fileURLWithPath: "/tmp/first", isDirectory: true), second = URL(fileURLWithPath: "/tmp/second", isDirectory: true)

        let book = ShootBook()
        let pears = Shoot(name: "Pears", root: first)
        book.start(pears)
        #expect(book.root == first)

        book.keepShoots(in: second)
        #expect(book.root == second && book.draft(sendsToLightroom: false).root == second)
        #expect(book.folder.path.hasPrefix("/tmp/first/"), "The current shoot goes on where it is")
        book.start(set: "Bowl")
        #expect(book.current?.root == first && book.root == second)

        book.start(Shoot(name: "Apples", root: second))
        book.start(pears)
        #expect(book.current?.root == first && book.root == second, "Going on with an older shoot does not move the next one")
        #expect(ShootBook().root == second, "The choice is there after a restart")
    }

    /// A test that opens the marks of the app in use could lose one.
    @Test func testsKeepAwayFromRealFiles() {
        let temporary = FileManager.default.temporaryDirectory.path
        #expect([Storage.folder, Storage.caches, Storage.photos].allSatisfy { $0.path.hasPrefix(temporary) })
    }

    @Test func rowsHaveOneCapitalLetter() {
        #expect([CameraSetting.whiteBalance, .iso, .pictureStyle, .noiseReduction].map(\.rowTitle) == ["White balance", "ISO", "Picture style", "High ISO noise reduction"])
    }
}

/// How the controls share a row below the picture.
@Suite struct ControlRowTests {
    @Test func showsAllButtonsWhereThereIsRoom() {
        #expect(ControlRow(width: 1488, dials: 3, tiles: 6).shown == 6)
        #expect(ControlRow(width: 1076, dials: 3, tiles: 6).shown == 6)
        #expect(ControlRow(width: 1488, dials: 5, tiles: 9).shown == 9)
    }

    @Test func aLowColumnKeepsItsDials() {
        #expect(ControlColumn(height: 860, dials: 3, tiles: 6, hasWide: true).shown == 6)
        #expect(ControlColumn(height: 640, dials: 3, tiles: 6, hasWide: true).shown == 6)
        #expect(ControlColumn(height: 640, dials: 5, tiles: 9, hasWide: true).shown == 2)
    }

    @Test(arguments: [1076.0, 1100, 1280, 1488, 1728], 0...5)
    func neverSqueezesADial(width: Double, dials: Int) {
        for tiles in 1...9 {
            let row = ControlRow(width: width, dials: dials, tiles: tiles)
            #expect(row.shown == tiles || row.shown == row.columns * 2 - 1)
            #expect(width - row.shutter - row.tiles - Double(dials + 1) * Theme.gap >= Double(dials) * 112)
        }
    }
}
