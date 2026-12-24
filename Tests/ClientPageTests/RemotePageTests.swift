import Foundation
import Testing
@testable import ClientPage

private actor Camera: RemotePageSource {
    var actions: [RemoteAction] = []
    func state() -> RemoteState {
        var state = RemoteState()
        state.camera = "Canon EOS R5"
        state.dials = [RemoteSetting(id: "iso", title: "ISO", value: "400", choices: ["100", "200", "400"], place: 2, stops: [0, 1, 2], canBeAuto: true)]
        return state
    }
    func frame() -> RemoteFrame? { RemoteFrame(jpeg: Data([1, 2]), number: 7) }
    func picture(of id: String, size: Int) -> Data? { id == "a1" ? Data("\(size)".utf8) : nil }
    func perform(_ action: RemoteAction) -> Bool {
        actions.append(action)
        return action != .movie
    }
}

struct RemotePageTests {
    private func request(_ method: String, _ path: String, _ body: String = "", type: String = "application/json") -> PageRequest? {
        let text = "\(method) \(path) HTTP/1.1\r\nHost: mac\r\nContent-Type: \(type)\r\nContent-Length: \(body.utf8.count)\r\n\r\n\(body)"
        if case .whole(let request) = PageRequest.read(Data(text.utf8)) { return request }
        return nil
    }

    @Test func answersOnlyWithTheCode() async throws {
        let camera = Camera(), page = RemotePageServer(code: "secret", source: camera)
        let press = #"{"id":"12345678","kind":"shutter"}"#
        for (method, path) in [("GET", "/"), ("GET", "/wrong/state"), ("POST", "/wrong/do"), ("POST", "/do"), ("GET", "/secret/do"), ("GET", "/secret/photo/zz")] {
            #expect(await page.answer(try #require(request(method, path, method == "POST" ? press : ""))).status == 404)
        }
        #expect(await page.answer(try #require(request("POST", "/secret/do", press, type: "text/plain"))).status == 400)
        #expect(await camera.actions.isEmpty)
        let state = await page.answer(try #require(request("GET", "/secret/state")))
        #expect(try JSONDecoder().decode(RemoteState.self, from: state.body) == (await camera.state()))
        #expect(await page.answer(try #require(request("GET", "/secret/"))).type.hasPrefix("text/html"))
    }

    @Test func sendsEachPictureOnce() async throws {
        let page = RemotePageServer(code: "s", source: Camera())
        let first = await page.answer(try #require(request("GET", "/s/live")))
        #expect(first.status == 200 && String(decoding: first.data, as: UTF8.self).contains("X-Picture: 7\r\n"))
        #expect(await page.answer(try #require(request("GET", "/s/live?after=6"))).body == Data([1, 2]))
        #expect(await page.answer(try #require(request("GET", "/s/live?after=7"))).status == 204)
    }

    /// A browser sends a request again if the connection broke before the answer. That must not take a second photo.
    @Test func pressesTheShutterOnce() async throws {
        let camera = Camera(), page = RemotePageServer(code: "s", source: camera)
        for id in ["aaaaaaaa", "aaaaaaaa", "bbbbbbbb"] {
            #expect(await page.answer(try #require(request("POST", "/s/do", #"{"id":"\#(id)","kind":"shutter","autofocus":false}"#))).status == 204)
        }
        #expect(await camera.actions == [.shutter(autofocus: false), .shutter(autofocus: false)])
    }

    @Test func takesOnlyWhatThePageSends() async throws {
        let camera = Camera(), page = RemotePageServer(code: "s", source: camera)
        let good: [(String, RemoteAction)] = [
            (#""kind":"set","setting":"iso","value":"200""#, .set(setting: "iso", value: "200")), (#""kind":"reset","setting":"iso""#, .reset(setting: "iso")),
            (#""kind":"focus","x":0.25,"y":1"#, .focus(x: 0.25, y: 1)), (#""kind":"stars","photo":"a1","stars":5"#, .stars(photo: "a1", 5)),
            (#""kind":"flag","photo":"a1","flag":"reject""#, .flag(photo: "a1", "reject")), (#""kind":"flag","photo":"a1","flag":null"#, .flag(photo: "a1", nil)),
        ]
        for (index, (text, _)) in good.enumerated() {
            #expect(await page.answer(try #require(request("POST", "/s/do", #"{"id":"ticket-\#(index)",\#(text)}"#))).status == 204)
        }
        #expect(await camera.actions == good.map(\.1))
        #expect(await page.answer(try #require(request("POST", "/s/do", #"{"id":"ticket-m","kind":"movie"}"#))).status == 409)
        for bad in [#""kind":"delete","photo":"a1""#, #""kind":"set","setting":"iso""#, #""kind":"focus","x":2,"y":0"#, #""kind":"focus","x":0"#,
                    #""kind":"stars","photo":"a1","stars":9"#, #""kind":"flag","photo":"a1","flag":"gone""#] {
            #expect(await page.answer(try #require(request("POST", "/s/do", #"{"id":"ticket-x",\#(bad)}"#))).status == 400)
        }
        #expect(await page.answer(try #require(request("POST", "/s/do", #"{"id":"x","kind":"shutter"}"#))).status == 400)
        #expect(await camera.actions.count == good.count + 1)
    }
}
