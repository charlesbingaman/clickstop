import Foundation
import Testing
@testable import Automation

@Suite struct PhotoWishTests {
    private func photo(_ number: Int, set: String = "Set A", stars: Int = 0, flag: FlagName = .none, label: LabelName = .none) -> PhotoNote {
        PhotoNote(id: "/Shoot/\(set)/IMG_\(number)", files: [], file: nil, shoot: "Shoot", set: set, taken: Date(timeIntervalSince1970: Double(number)), stars: stars, flag: flag, label: label)
    }

    @Test func findsWhatIsAskedFor() {
        // Newest first, as the app gives them.
        let photos = [photo(6, stars: 5), photo(5, set: "Set B", flag: .pick), photo(4, label: .red), photo(3, stars: 3, flag: .reject), photo(2, stars: 3, flag: .pick), photo(1)]
        func names(_ wish: PhotoWish) -> String { String(wish.find(in: photos).compactMap(\.name.last)) }

        #expect(names(PhotoWish()) == "654321")
        #expect(names(PhotoWish(kind: .picked)) == "52")
        #expect(names(PhotoWish(kind: .rejected)) == "3")
        #expect(names(PhotoWish(kind: .notRejected)) == "65421")
        #expect(names(PhotoWish(kind: .unmarked)) == "1")
        #expect(names(PhotoWish(stars: 3)) == "632")
        #expect(names(PhotoWish(kind: .notRejected, stars: 3, set: "Set A", most: 1)) == "6")
        #expect(names(PhotoWish(set: "Set B")) == "5")
        #expect(names(PhotoWish(set: "")) == "")
        #expect(names(PhotoWish(most: 2)) == "65")
    }

    @Test func aChangeOfNothingIsEmpty() {
        #expect(MarkChange().isEmpty)
        #expect(!MarkChange(flag: FlagName.none).isEmpty && !MarkChange(stars: 0).isEmpty)
    }
}
