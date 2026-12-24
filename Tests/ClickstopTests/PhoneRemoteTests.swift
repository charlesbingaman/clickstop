import AppKit
import Cameras
import CameraSimulator
import ClientPage
import Foundation
import Testing
@testable import Clickstop

private struct Nobody: RemotePageSource {
    func state() async -> RemoteState { RemoteState() }
    func frame() async -> RemoteFrame? { nil }
    func picture(of id: String, size: Int) async -> Data? { nil }
    func perform(_ action: RemoteAction) async -> Bool { false }
}

/// What a phone sees and does through the Mac.
@MainActor
@Suite(.serialized) struct PhoneRemoteTests {
    private func until(_ isDone: () async -> Bool) async throws {
        for _ in 0..<500 where !(await isDone()) { try await Task.sleep(for: .milliseconds(20)) }
        try #require(await isDone())
    }

    private func connected() async throws -> ShootingModel {
        let model = ShootingModel()
        // As start() does, which would look for real cameras too.
        (model.client.model, model.phone.model) = (model, model)
        model.startDemo(with: SimulatedCamera(photo: Data([1]), frame: DemoPicture.jpeg(width: 480, phase: 0)))
        try await until { model.isConnected && model.hasFrame }
        return model
    }

    @Test func isOffUntilTurnedOn() {
        let model = ShootingModel()
        #expect(!model.phone.page.isOn && model.phone.page.address == nil)
    }

    @Test func opensThePageWithANewCodeEachTime() async throws {
        let page = ShootingModel().phone.page
        page.isLocal = true
        var codes: [String] = []
        for _ in 0..<2 {
            page.start(RemotePageServer(source: Nobody()), isOneTime: true)
            try await until { page.link != nil }
            let address = try #require(page.address), link = try #require(page.link), code = try #require(page.guests.invitation?.ticket)
            #expect(link.fragment == code && !address.absoluteString.contains(code))
            #expect(page.shortAddress == "127.0.0.1:\(try #require(address.port))")
            let (html, answer) = try await URLSession(configuration: .ephemeral).data(from: address)
            #expect((answer as? HTTPURLResponse)?.statusCode == 200)
            #expect(html.count < 100_000 && !String(decoding: html, as: UTF8.self).contains(code))
            codes.append(code)
            page.stop()
            #expect(!page.isOn && page.link == nil && page.guests == PageGuests())
        }
        #expect(codes[0] != codes[1])
    }

    @Test func everyDeviceHasASymbol() {
        for name in ["iPhone", "iPhone 2", "iPad", "Android phone", "Android tablet", "Mac", "Windows PC", "Browser"] {
            #expect(NSImage(systemSymbolName: PageGuest.symbol(for: name), accessibilityDescription: nil) != nil, "\(name)")
        }
    }

    @Test func saysNothingWithoutACamera() async {
        let model = ShootingModel()
        model.phone.model = model
        #expect(model.phone.state().camera == nil)
        #expect(model.phone.state().dials.isEmpty)
        #expect(model.phone.frame() == nil)
        #expect(!model.phone.perform(.shutter(autofocus: nil)))
        #expect(!model.phone.perform(.set(setting: "iso", value: "400")))
    }

    @Test func turnsADialToWhatIsOnIt() async throws {
        let model = try await connected()
        let iso = try #require(model.phone.state().dials.first { $0.id == "iso" })
        #expect(iso.place.map { iso.choices.indices.contains($0) } == true)
        #expect(!iso.stops.isEmpty)
        let new = try #require(iso.choices.last)
        #expect(model.phone.perform(.set(setting: "iso", value: new)))
        try await until { model.camera.values[.iso]?.name == new }
        #expect(model.phone.state().dials.first { $0.id == "iso" }?.value == new)
        #expect(!model.phone.perform(.set(setting: "iso", value: "not on the dial")))
        #expect(!model.phone.perform(.set(setting: "nothing", value: new)))
        await model.shutDown()
    }

    @Test func takesAPhotoAndMarksIt() async throws {
        let model = try await connected()
        #expect(model.phone.frame()?.jpeg.isEmpty == false)
        let before = model.phone.state().photos.map(\.id)
        #expect(model.phone.perform(.shutter(autofocus: false)))
        try await until { model.phone.state().photos.contains { !before.contains($0.id) } }
        let photo = try #require(model.phone.state().photos.first { !before.contains($0.id) })
        #expect(model.phone.perform(.stars(photo: photo.id, 4)))
        #expect(model.phone.perform(.flag(photo: photo.id, "pick")))
        let marked = model.phone.state().photos.first { $0.id == photo.id }
        #expect(marked?.stars == 4 && marked?.flag == "pick")
        #expect(!model.phone.perform(.stars(photo: "another", 4)))
        await model.shutDown()
    }
}
