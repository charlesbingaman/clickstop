import Library
import Testing
@testable import Assist

@Suite struct GroupCastTests {
    private func face(_ x: Double, _ y: Double = 0.4, shut: Bool = false, turn: Double = 0, sharpness: Double = 20, quality: Double = 0.6, print: [Float] = []) -> GroupCast.Face {
        GroupCast.Face(area: .init(x: x, y: y, width: 0.08, height: 0.12), hasClosedEyes: shut, sharpness: sharpness, turn: turn, quality: quality, print: print)
    }

    private func words(_ shots: [[GroupCast.Face]?]) -> String? { GroupCast(shots).words { "photo \($0 + 1)" } }

    @Test func namesWhoIsMissing() {
        let shots = [[face(0.2, shut: true), face(0.45), face(0.7)], [face(0.21, shut: true), face(0.46), face(0.71, turn: 60)], [face(0.19, sharpness: 4, quality: 0.2), face(0.45), face(0.7)]]
        #expect(words(Array(shots.prefix(2))) == "Everyone has a good photo except the person on the left. Take one more")
        #expect(words(shots + [[face(0.2), face(0.45), face(0.7)]]) == "Everyone looks good in photo 4")
    }

    @Test func saysWhenNoPhotoHasThemAll() {
        let cast = GroupCast([[face(0.2, shut: true), face(0.6)], [face(0.2), face(0.6, shut: true)]])
        #expect(cast.words { "\($0)" } == "Everyone has a good photo, but not in the same one. Take one more")
        #expect(cast.people.map(\.best) == [1, 0] && !cast.isDone)
    }

    @Test func followsPeopleWhoChangePlaces() {
        let (anna, ben): ([Float], [Float]) = ([0, 0, 1], [1, 0, 0])
        let cast = GroupCast([[face(0.3, print: anna), face(0.42, print: ben)], [face(0.3, print: ben), face(0.42, print: anna)]])
        #expect(cast.people.count == 2 && cast.people.allSatisfy { $0.faces[0] != $0.faces[1] }, "\(cast)")
    }

    @Test func followsPeopleWhenTheCameraIsTurned() {
        // Four people upright, then the same four in a wide photo: each face takes less of the width and more of the height.
        let upright = [0.14, 0.38, 0.62, 0.86].map { GroupCast.Face(area: .init(x: $0 - 0.08, y: 0.4, width: 0.16, height: 0.107), quality: 0.6) }
        let wide = [0.29, 0.43, 0.57, 0.71].map { GroupCast.Face(area: .init(x: $0 - 0.045, y: 0.25, width: 0.09, height: 0.135), quality: 0.6) }
        let cast = GroupCast([upright, wide])
        #expect(cast.people.count == 4 && cast.people.allSatisfy { $0.faces[0] == $0.faces[1] }, "\(cast)")
    }

    @Test func leavesOutPassersBy() {
        let shots = [[face(0.2), face(0.5)], [face(0.2), face(0.5), face(0.9)], [face(0.2), face(0.5)], [face(0.2), face(0.5)]]
        #expect(GroupCast(shots).people.count == 2)
    }

    @Test func namesPlacesInARow() {
        let row = [0.05, 0.2, 0.35, 0.5, 0.65, 0.8].map { face($0) }
        #expect(GroupCast([row]).people.map(\.place) == ["on the far left", "second from the left", "third from the left", "third from the right", "second from the right", "on the far right"])
    }

    @Test func isNoGroupWithOnePerson() {
        #expect(words([[face(0.4)], [face(0.4)]]) == nil && words([]) == nil && words([nil, []]) == nil)
    }
}
