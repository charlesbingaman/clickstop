import Foundation
import Testing
@testable import ClientPage

private actor Studio: ClientPageSource {
    var photos = [ClientPhoto(id: "a1", name: "Pears_0001", isLoved: false, notes: [])]
    func state() -> ClientState { ClientState(title: "Pears", photos: photos, hasLiveView: true, shown: nil) }
    func picture(of id: String, size: Int) -> Data? { id == "a1" ? Data("\(size)".utf8) : nil }
    func liveView() -> Data? { Data([1]) }
    func love(_ id: String, _ isLoved: Bool) -> Bool {
        guard id == "a1" else { return false }
        photos[0].isLoved = isLoved
        return true
    }
    func note(_ note: ClientNote, on id: String) -> Bool {
        guard id == "a1" else { return false }
        photos[0].notes.append(note)
        return true
    }
}

struct ClientPageTests {
    private func request(_ method: String, _ path: String, _ body: String = "") -> PageRequest? {
        PageRequest(method: method, address: path, body: Data(body.utf8))
    }

    @Test func readsRequestsInParts() {
        let whole = Data("POST /x/note/a%201?size=4 HTTP/1.1\r\nContent-Length: 2\r\n\r\nhi".utf8)
        for count in 0..<whole.count { #expect(PageRequest.read(whole.prefix(count)) == .incomplete) }
        guard case .whole(let read) = PageRequest.read(whole) else { Issue.record("not read"); return }
        #expect(read.path == ["x", "note", "a 1"] && read.query == ["size": "4"] && read.body == Data("hi".utf8))
        for bad in ["nonsense\r\n\r\n", "GET /x HTTP/1.1\r\nContent-Length: 99999\r\n\r\n", "GET /x HTTP/1.1\r\nContent-Length: -1\r\n\r\n",
                    "GET x HTTP/1.1\r\n\r\n", "POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n", String(repeating: "a", count: 20_000)] {
            #expect(PageRequest.read(Data(bad.utf8)) == .bad)
        }
    }

    @Test func answersWhatThePageAsks() async throws {
        let studio = Studio(), page = ClientPageServer(source: studio)
        for path in ["/", "/secret/state", "/other", "/photo/zz"] {
            #expect(await page.answer(try #require(request("GET", path))).status == 404)
        }
        let state = await page.answer(try #require(request("GET", "/state")))
        #expect(try JSONDecoder().decode(ClientState.self, from: state.body) == (await studio.state()))
        #expect(await page.answer(try #require(request("GET", "/photo/a1?size=99999"))).body == Data("2400".utf8))
        #expect(page.html(key: "abc=").contains(#"<meta name="key" content="abc=">"#))
    }

    @Test func takesHeartsAndNotes() async throws {
        let studio = Studio(), page = ClientPageServer(source: studio)
        #expect(await page.answer(try #require(request("POST", "/love/a1", #"{"isLoved":true}"#))).status == 204)
        #expect(await page.answer(try #require(request("POST", "/note/a1", #"{"x":0.5,"y":0.25,"text":" Softer light "}"#))).status == 204)
        #expect(await studio.photos == [ClientPhoto(id: "a1", name: "Pears_0001", isLoved: true, notes: [.init(x: 0.5, y: 0.25, text: "Softer light")])])
        for (path, body) in [("/love/a1", "no"), ("/note/a1", #"{"x":2,"y":0,"text":"a"}"#), ("/note/a1", #"{"x":0,"y":0,"text":"  "}"#)] {
            #expect(await page.answer(try #require(request("POST", path, body))).status == 400)
        }
        #expect(await page.answer(try #require(request("GET", "/love/a1"))).status == 404)
    }
}
