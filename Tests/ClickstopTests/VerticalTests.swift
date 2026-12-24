import CanonPTP
import CameraSimulator
import Foundation
import ImageIO
import LiveTools
import SwiftUI
import Testing
@testable import Clickstop

/// The live view that turns with the camera, and the window that follows it.
@MainActor
@Suite(.serialized) struct VerticalTests {
    private func until(_ isDone: () -> Bool) async throws {
        for _ in 0..<400 where !isDone() { try await Task.sleep(for: .milliseconds(20)) }
        try #require(isDone())
    }

    @Test func choicesOfAnOlderVersionStay() throws {
        let old = #"{"layout":"photosLeft","sizes":{"photos":300,"controls":200},"turn":90}"#
        let choices = try JSONDecoder().decode(ScreenChoices.self, from: Data(old.utf8))
        #expect(choices.turn == .right && choices.rotatesWithCamera && choices.movesPhotosAside)
        #expect(choices.sizes.size(.photos, in: .photosLeft) == 300 && choices.sizes.size(.controls, in: .photosLeft) == 200)
        #expect(choices.sizes.size(.controls, in: choices.layout.upright) == PanelSizes.standard(.controls, in: .controlsRight))
        #expect(try JSONDecoder().decode(ScreenChoices.self, from: JSONEncoder().encode(choices)) == choices)
    }

    @Test func thePictureIsUprightAndTheWindowFollows() async throws {
        let model = ShootingModel(), settings = ScreenSettings()
        settings.choices = ScreenChoices()
        model.rotate(by: settings.choices)
        let camera = SimulatedCamera(photo: Data(), frame: DemoPicture.jpeg(width: 480, phase: 0))
        model.startDemo(with: camera)
        try await until { model.hasFrame }
        #expect(model.turn == .none && !model.isUpright)
        await camera.hold(roll: -90)
        try await until { model.turn == .right }
        // Both at once: no picture lies in a window that is arranged for an upright one.
        let frame = try #require(model.frame)
        #expect(model.isUpright && frame.height > frame.width)

        // By hand, until the camera is held another way.
        settings.turnLiveView(by: 90, on: model)
        try await until { model.turn == .half }
        #expect(!model.isUpright && !model.followsCamera && settings.choices.turn == .none)
        await camera.hold(roll: 90)
        try await until { model.turn == .left }
        #expect(model.isUpright && model.followsCamera)

        // Off, it stays as it is.
        settings.toggleAutoRotation(of: model)
        #expect(!settings.choices.rotatesWithCamera && settings.choices.turn == .left && !model.followsCamera)
        await camera.hold(roll: 0)
        try await Task.sleep(for: .milliseconds(700))
        #expect(model.turn == .left)
        settings.toggleAutoRotation(of: model)
        try await until { model.turn == .none }
        #expect(!model.isUpright && settings.choices.rotatesWithCamera)
        await model.shutDown()
    }

    @Test func withoutACameraItIsTurnedAtOnce() {
        let model = ShootingModel(), settings = ScreenSettings()
        settings.choices = ScreenChoices()
        model.rotate(by: settings.choices)
        settings.turnLiveView(by: 90, on: model)
        // Kept for a camera that does not say how it is held.
        #expect(model.turn == .right && model.isUpright && settings.choices.turn == .right)
        settings.rotate(model, to: LiveTurn.none)
        #expect(model.turn == .none && !model.isUpright && !settings.choices.rotatesWithCamera)
    }

    @Test func theHistogramStaysBesideAnUprightPicture() throws {
        let picture = CGSize(width: 640, height: 960)
        // The usual window: 220 points are free on each side, with 16 between the histogram and the edge.
        let usual = try #require(Readouts.margin(of: picture, in: CGSize(width: 1004, height: 846)))
        #expect(usual == 220 && 16 + LiveScopePanel.width(beside: usual) < usual)
        // In a large window it is as wide as over a level picture, and in the smallest one it can still be read.
        #expect(LiveScopePanel.width(beside: Readouts.margin(of: picture, in: CGSize(width: 1800, height: 1000))) == LiveScopePanel.standard)
        #expect(LiveScopePanel.width(beside: Readouts.margin(of: picture, in: CGSize(width: 608, height: 696))) == LiveScopePanel.least)
        #expect(Readouts.margin(of: CGSize(width: 960, height: 640), in: CGSize(width: 1004, height: 846)) == nil)
        #expect(LiveScopePanel.width(beside: nil) == LiveScopePanel.standard)
    }

    @Test func aGroupInTheColumnIsOneShape() {
        func corners(_ index: Int, _ columns: Int) -> [CGFloat] {
            let radii = GroupGround(index, in: 0..<3, columns).shape.cornerRadii
            return [radii.topLeading, radii.topTrailing, radii.bottomTrailing, radii.bottomLeading]
        }
        #expect((0..<3).map { corners($0, 1) } == [[10, 10, 0, 0], [0, 0, 0, 0], [0, 0, 10, 10]])
        // Two in the first line and one below: no corner where the lines meet.
        #expect((0..<3).map { corners($0, 2) } == [[10, 0, 0, 0], [0, 10, 10, 0], [0, 0, 10, 10]])
        #expect((0..<3).map { corners($0, 3) } == [[10, 0, 0, 10], [0, 0, 0, 0], [0, 10, 10, 0]])
        // A piece that goes on below reaches over the space that others in its line leave, and only then.
        func bridges(_ group: Range<Int>, _ columns: Int) -> [Bool] { group.map { GroupGround($0, in: group, columns).bridge != nil } }
        #expect(bridges(1..<5, 2) == [true, true, false, false] && bridges(0..<3, 2) == [true, false, false])
        #expect(bridges(0..<4, 2) == [false, false, false, false] && bridges(1..<5, 1) == [false, false, false, false])
        // Two groups in one line do not touch.
        #expect(GroupGround(2, in: 0..<3, 2).gaps == (0, 2) && GroupGround(3, in: 3..<6, 2).gaps == (2, 0))
        // Between two pieces it is as narrow as the narrower one, so that nothing sticks out.
        let first = GroupGround(0, in: 0..<3, 2), second = GroupGround(3, in: 3..<6, 2)
        #expect(first.gaps == (0, 0) && first.bridge?.leading == 0 && first.bridge?.trailing == 2)
        #expect(second.bridge?.leading == 2 && second.bridge?.trailing == 0)
    }

    @Test func demoPicturesLieAsTheCameraIsHeld() throws {
        // The orange disc moves left and right in the scene, so a camera held vertically sees it move up and down.
        for turn in [LiveTurn.right, .left] {
            let jpeg = DemoPicture.jpeg(width: 300, phase: 0, turn: turn)
            let picture = try #require(CGImageSourceCreateWithData(jpeg as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
            #expect(picture.width == 300 && picture.height == 200)
        }
    }
}
