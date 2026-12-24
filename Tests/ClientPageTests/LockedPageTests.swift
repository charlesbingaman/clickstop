#if canImport(CryptoKit)
import CryptoKit
#elseif canImport(Crypto)
import Crypto
#endif
#if canImport(JavaScriptCore)
import JavaScriptCore
#endif
import Foundation
import Testing
@testable import ClientPage

/// Who is let in, without any encryption yet.
struct PageListTests {
    private let phone = Data("phone".utf8), tablet = Data("tablet".utf8), stranger = Data("stranger".utf8)

    @Test func aCodeLetsInOneDevice() throws {
        var list = PageList(isOneTime: true)
        let ticket = try #require(list.guests.invitation?.ticket)
        #expect(ticket.count == 22)
        #expect(list.enter(stranger, name: "iPhone", code: "") == PageList.Reason.none)
        #expect(list.enter(phone, name: "iPhone", code: ticket) == nil)
        #expect(list.guests.invitation == nil && list.guests.isIn.map(\.name) == ["iPhone"])
        // The same code photographed from the screen.
        #expect(list.enter(stranger, name: "iPhone", code: ticket) == .used)
        #expect(list.enter(stranger, name: "iPhone", code: "123456") == .closed)
        // A reload, or another tab.
        #expect(list.enter(phone, name: "iPhone", code: "") == nil)
        list.invite()
        #expect(list.guests.invitation?.ticket != ticket)
        #expect(list.enter(stranger, name: "iPhone", code: ticket) == .used)
        #expect(list.enter(tablet, name: "iPhone", code: try #require(list.guests.invitation?.ticket)) == nil)
        #expect(list.guests.isIn.map(\.name) == ["iPhone", "iPhone 2"])
    }

    @Test func aNumberCanBeTyped() throws {
        var list = PageList(isOneTime: true)
        let digits = try #require(list.guests.invitation?.digits)
        #expect(digits.count == 6 && digits.allSatisfy(\.isNumber))
        #expect(list.enter(phone, name: "Android phone", code: " \(digits.prefix(3)) \(digits.suffix(3))") == nil)
        #expect(list.guests.invitation == nil)
    }

    @Test func numbersCannotBeGuessed() throws {
        var list = PageList(isOneTime: true)
        let digits = try #require(list.guests.invitation?.digits), ticket = try #require(list.guests.invitation?.ticket)
        let wrong = digits == "000000" ? "111111" : "000000"
        for _ in 0..<PageList.tries { #expect(list.enter(stranger, name: "", code: wrong) == .wrong) }
        #expect(list.guests.invitation?.digits == nil)
        #expect(list.enter(stranger, name: "", code: digits) == .closed)
        // Whoever can see the Mac still gets in.
        #expect(list.enter(phone, name: "", code: ticket) == nil)
        #expect(list.guests.isIn.map(\.name) == ["Browser"])
    }

    @Test func whoeverIsRemovedStaysOut() throws {
        var list = PageList(isOneTime: false)
        let ticket = try #require(list.guests.invitation?.ticket)
        for one in [phone, tablet] { #expect(list.enter(one, name: "iPad", code: ticket) == nil) }
        #expect(list.guests.invitation?.ticket == ticket)
        list.remove(phone)
        #expect(!list.isIn(phone) && list.isIn(tablet))
        #expect(list.enter(phone, name: "iPad", code: ticket) == .used)
    }

    @Test func aNameIsOnlyAName() {
        var list = PageList(isOneTime: false)
        _ = list.enter(phone, name: "<b>\n\u{202E}" + String(repeating: "x", count: 90), code: list.guests.invitation?.ticket ?? "")
        #expect(list.guests.isIn.first?.name == "b" + String(repeating: "x", count: 23))
    }

    @Test func aRecordedQuestionIsRefused() {
        var numbers = PageNumbers()
        func areNew(_ list: [UInt64]) -> [Bool] { list.map { numbers.isNew($0) } }
        #expect(areNew([0, 2, 1, 5, 4000]).allSatisfy { $0 })
        #expect(!areNew([0, 1, 2, 5, 4000, 2976, 3]).contains(true))
        #expect(areNew([2977, 3999, 4001]).allSatisfy { $0 })
        #expect(areNew(Array(5000..<20_000)).allSatisfy { $0 })
        #expect(!areNew([19_500, 18_000]).contains(true))
    }
}

#if canImport(CryptoKit) || canImport(Crypto)
private actor Page: PageServer {
    var questions: [PageRequest] = []
    /// Holds the answer back until it is given.
    var isSlow = false
    func slow(_ isSlow: Bool) { self.isSlow = isSlow }
    nonisolated func html(key: String) -> String { "<html>\(key)" }
    func answer(_ request: PageRequest) async -> PageReply {
        questions.append(request)
        while isSlow { try? await Task.sleep(for: .milliseconds(5)) }
        var reply = PageReply(status: 200, body: Data("secret picture".utf8))
        reply.number = 7
        return reply
    }
}

private func bytes(_ hex: String) -> Data {
    Data(stride(from: 0, to: hex.count, by: 2).compactMap { UInt8(hex.dropFirst($0).prefix(2), radix: 16) })
}

/// A browser, written a second time in Swift, so that the Mac's side is tried against something of its own.
private struct Phone {
    typealias Key = Curve25519.KeyAgreement.PrivateKey
    let own = Key()

    static func hash(_ parts: Data...) -> Data { Data(SHA512.hash(data: parts.reduce(Data(), +))) }
    static func derive(_ chain: Data, _ input: Data) -> (Data, Data) {
        func code(_ key: Data, _ data: Data) -> Data { Data(HMAC<SHA512>.authenticationCode(for: data, using: SymmetricKey(data: key))) }
        let root = code(chain, input), first = code(root, Data([1]))
        return (first, code(root, first + Data([2])))
    }

    struct Session { let id: Data, send: SymmetricKey, receive: SymmetricKey, said: String }

    /// Greets the Mac and reads its answer. Nil if it had none.
    func greet(_ page: LockedPage, code: String, change: (inout Data) -> Void = { _ in }) async throws -> (session: Session?, message: Data, status: Int) {
        let html = String(decoding: await page.answer(PageRequest(method: "GET", address: "/")!).body, as: UTF8.self)
        let mac = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: try #require(Data(base64Encoded: String(html.dropFirst(6))))), fresh = Key()
        var hash = Data("Noise_IK_25519_ChaChaPoly_SHA512".utf8) + Data(count: 32), chain = hash, key = SymmetricKey(size: .bits256)
        func mix(_ data: Data) { hash = Self.hash(hash, data) }
        func mixKey(_ own: Key, _ other: Curve25519.KeyAgreement.PublicKey) throws {
            let (a, b) = Self.derive(chain, try own.sharedSecretFromKeyAgreement(with: other).withUnsafeBytes { Data($0) })
            (chain, key) = (a, SymmetricKey(data: b.prefix(32)))
        }
        func seal(_ text: Data, _ number: UInt64) throws -> Data {
            let sealed = try #require(NoiseReply.seal(text, key, number, hash))
            mix(sealed)
            return sealed
        }
        mix(LockedPage.prologue); mix(mac.rawRepresentation); mix(fresh.publicKey.rawRepresentation)
        try mixKey(fresh, mac)
        var message = fresh.publicKey.rawRepresentation + (try seal(own.publicKey.rawRepresentation, 0))
        try mixKey(own, mac)
        message += try seal(try JSONEncoder().encode(["code": code, "name": "iPhone"]), 0)
        change(&message)
        let reply = await page.answer(PageRequest(method: "POST", address: "/hello", body: message)!)
        guard reply.status == 200 else { return (nil, message, reply.status) }
        let theirs = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: reply.body[16..<48])
        mix(reply.body[16..<48])
        try mixKey(fresh, theirs); try mixKey(own, theirs)
        let text = try #require(NoiseReply.open(Data(reply.body[48...]), key, 0, hash))
        let (a, b) = Self.derive(chain, Data())
        return (Session(id: reply.body.prefix(16), send: SymmetricKey(data: a.prefix(32)), receive: SymmetricKey(data: b.prefix(32)), said: String(decoding: text, as: UTF8.self)), message, 200)
    }

    static func question(_ session: Session, _ number: UInt64, _ text: String = #"{"method":"GET","path":"/live?after=3"}"#) -> PageRequest {
        PageRequest(method: "POST", address: "/ask", body: session.id + withUnsafeBytes(of: number.littleEndian) { Data($0) } + NoiseReply.seal(Data(text.utf8), session.send, number)!)!
    }
}

struct LockedPageTests {
    /// Published by the cacophony project for everyone who writes this handshake.
    @Test func answersAsTheStandardSays() throws {
        let hello = try #require(NoiseReply(to: bytes("ca35def5ae56cec33dc2036731ab14896bc4c75dbb07a61f879f8e3afa4c79447a2281c0f1aee0c48c41333a1abbb349ee4bf12e09f8c4fd66635aabbb7dad346081a79f59e2cef812260cfe8c9e6a99d12f7c7ffc9fe5513818d9cf9b8778d1ebd1ce70c8f726d7869830258a788910"),
                                            key: .init(rawRepresentation: bytes("4a3acbfdb163dec651dfa3194dece676d437029c62a408b4c5ea9114246e4893")), prologue: bytes("4a6f686e2047616c74")))
        #expect(hello.text == bytes("4c756477696720766f6e204d69736573"))
        let answer = try #require(hello.answer(bytes("4d757272617920526f746862617264"), with: .init(rawRepresentation: bytes("bbdb4cdbd309f1a1f2e1456967fe288cadd6f712d65dc7b7793d5e63da6b375b"))))
        #expect(answer.message == bytes("95ebc60d2b1fa672c1f46a8aa265ef51bfe38e7ccb39ec5be34069f144808843f58050451a0edd2a40bb8b0f6b51ea8094a07e3ed31ebc516b584fef6eaaaf"))
        #expect(NoiseReply.open(bytes("cae0b6af5460d026e80e22c27572a92048176872538f91a056a8df"), answer.receive, 0) == bytes("462e20412e20486179656b"))
        #expect(NoiseReply.seal(bytes("4361726c204d656e676572"), answer.send, 0) == bytes("ab1440d2b5892c638a11a7fa6412beaea5cee62342147f02d75a68"))
        #expect(NoiseReply.open(bytes("0263ed778a193155c9947202e0b9d35eb46581a902449d091e1b6575a9a59fbeff"), answer.receive, 1) == bytes("4a65616e2d426170746973746520536179"))
        #expect(NoiseReply.seal(bytes("457567656e2042f6686d20766f6e2042617765726b"), answer.send, 1) == bytes("95aedd9192351379cb063c8d5827d5529c7f2c8929552dd64c57029734737ea2a405255dcf"))
    }

    @Test func nothingButTheEmptyPageWithoutACode() async throws {
        let inside = Page(), page = LockedPage(inside, isOneTime: true)
        for (method, path) in [("GET", "/state"), ("GET", "/live"), ("POST", "/do"), ("GET", "/hello"), ("GET", "/ask"), ("GET", "/abc/")] {
            #expect(await page.answer(PageRequest(method: method, address: path)!).status == 404)
        }
        for size in [0, 5, 41, 96, 500] {
            #expect(await page.answer(PageRequest(method: "POST", address: "/hello", body: Data(repeating: 7, count: size))!).status == 410)
            #expect(await page.answer(PageRequest(method: "POST", address: "/ask", body: Data(repeating: 7, count: size))!).status == (size <= 40 ? 400 : 403))
        }
        let refused = try #require(try await Phone().greet(page, code: "").session)
        #expect(refused.said.contains("false"))
        #expect(await page.answer(Phone.question(refused, 0)).status == 403)
        #expect(await inside.questions.isEmpty)
    }

    @Test func letsInWithTheCodeAndKeepsQuiet() async throws {
        let inside = Page(), page = LockedPage(inside, isOneTime: true), phone = Phone()
        let ticket = try #require(await page.guests.invitation?.ticket)
        let session = try #require(try await phone.greet(page, code: ticket).session)
        #expect(session.said.contains("true"))
        #expect(await page.guests.isIn.map(\.id) == [phone.own.publicKey.rawRepresentation])
        let question = Phone.question(session, 0), reply = await page.answer(question)
        #expect(reply.status == 200 && reply.body.range(of: Data("secret".utf8)) == nil)
        let text = try #require(NoiseReply.open(reply.body, session.receive, 0))
        #expect(text == Data([200, 0, 7, 0, 0, 0]) + Data("secret picture".utf8))
        #expect(await inside.questions.map(\.query) == [["after": "3"]])
        // Recorded and sent once more, changed on the way, or said to be another one.
        #expect(await page.answer(question).status == 409)
        for place in [16, 24, question.body.count - 1] {
            var body = Phone.question(session, 1).body
            body[place] ^= 1
            #expect(await page.answer(PageRequest(method: "POST", address: "/ask", body: body)!).status == 400)
        }
        #expect(await page.answer(Phone.question(session, 1)).status == 200)
        #expect(await inside.questions.count == 2)
    }

    @Test func aRecordedGreetingOpensNothing() async throws {
        let inside = Page(), page = LockedPage(inside, isOneTime: true), phone = Phone()
        let ticket = try #require(await page.guests.invitation?.ticket)
        let first = try await phone.greet(page, code: ticket), session = try #require(first.session)
        #expect(await page.answer(Phone.question(session, 0)).status == 200)
        // Again and again, to push the phone out.
        for _ in 0..<40 { _ = await page.answer(PageRequest(method: "POST", address: "/hello", body: first.message)!) }
        #expect(await page.answer(Phone.question(session, 1)).status == 200)
        let guests = await page.guests
        #expect(guests.isIn.count == 1 && guests.invitation == nil)
        #expect(try await Phone().greet(page, code: ticket).session?.said.contains("used") == true)
        #expect(try await phone.greet(page, code: "") { $0[90] ^= 1 }.status == 410)
        // From before the page was last turned on.
        #expect(await LockedPage(inside, isOneTime: true).answer(PageRequest(method: "POST", address: "/hello", body: first.message)!).status == 410)
    }

    @Test func removingWorksAtOnce() async throws {
        let inside = Page(), page = LockedPage(inside, isOneTime: true), phone = Phone()
        let ticket = try #require(await page.guests.invitation?.ticket)
        let session = try #require(try await phone.greet(page, code: ticket).session)
        await inside.slow(true)
        let question = Phone.question(session, 0)
        async let waiting = page.answer(question)
        while await inside.questions.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        await page.remove(phone.own.publicKey.rawRepresentation)
        await inside.slow(false)
        #expect(await waiting.status == 403)
        #expect(await page.answer(Phone.question(session, 1)).status == 403)
        #expect(try await phone.greet(page, code: "").session?.said.contains("false") == true)
        #expect(await inside.questions.count == 1)
    }

    @Test func tellsTheMacWhoIsIn() async throws {
        actor Heard { var all: [PageGuests] = []; func add(_ one: PageGuests) { all.append(one) } }
        let page = LockedPage(Page(), isOneTime: true), heard = Heard()
        await page.watch { guests in Task { await heard.add(guests) } }
        let digits = try #require(await page.guests.invitation?.digits)
        _ = try await Phone().greet(page, code: digits)
        for _ in 0..<200 where await heard.all.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(await heard.all.contains { $0.invitation == nil && $0.isIn.map(\.name) == ["iPhone"] })
    }
}

#if canImport(JavaScriptCore)
/// The page's own script, run by the engine of Safari, against the Mac's side.
struct PageScriptTests {
    private func engine() throws -> JSContext {
        let engine = try #require(JSContext())
        engine.exceptionHandler = { _, error in Issue.record("\(error?.toString() ?? "")") }
        let random: @convention(block) (JSValue) -> JSValue = { list in
            for index in 0..<Int(list.objectForKeyedSubscript("length").toInt32()) { list.setObject(Int.random(in: 0...255), atIndexedSubscript: index) }
            return list
        }
        engine.setObject(random, forKeyedSubscript: "fill" as NSString)
        engine.evaluateScript("var self = this; self.crypto = { getRandomValues: fill };")
        engine.evaluateScript(NaCl.script)
        engine.evaluateScript(PageLockHTML.noise + "\nself.Noise = Noise; const list = text => Uint8Array.from(text.split(',').filter(Boolean), Number);")
        return engine
    }
    private func list(_ data: Data) -> String { data.map(String.init).joined(separator: ",") }
    private func data(_ value: JSValue?) -> Data { Data((value?.toString() ?? "").split(separator: ",").compactMap { UInt8($0) }) }

    @Test func theLibraryIsAsPublished() {
        #expect(SHA256.hash(data: Data(NaCl.script.utf8)).map { String(format: "%02x", $0) }.joined() == "3ec535c004aeeb225785d8e93fb33bf99f52e399bd7dfc01969b5629baea5131")
    }

    @Test func thePageAndTheMacUnderstandEachOther() async throws {
        let engine = try engine(), page = LockedPage(Page(), isOneTime: true)
        let html = String(decoding: await page.answer(PageRequest(method: "GET", address: "/")!).body, as: UTF8.self)
        let mac = try #require(Data(base64Encoded: String(html.dropFirst(6)))), ticket = try #require(await page.guests.invitation?.ticket)
        let greeting = Data(#"{"code":"\#(ticket)","name":"iPad"}"#.utf8)
        engine.evaluateScript("var start = Noise.begin(list('\(list(mac))'), nacl.randomBytes(32), list('\(list(greeting))'), list('\(list(LockedPage.prologue))'));")
        let welcome = await page.answer(PageRequest(method: "POST", address: "/hello", body: data(engine.evaluateScript("start.message.join()")))!)
        #expect(welcome.status == 200)
        engine.evaluateScript("var end = start.finish(list('\(list(welcome.body.dropFirst(16)))'));")
        #expect(String(decoding: data(engine.evaluateScript("end.text.join()")), as: UTF8.self).contains(#""isIn":true"#))
        #expect(await page.guests.isIn.map(\.name) == ["iPad"])
        let question = data(engine.evaluateScript("Noise.seal(end.send, 0, list('\(list(Data(#"{"method":"GET","path":"/live"}"#.utf8)))')).join()"))
        let reply = await page.answer(PageRequest(method: "POST", address: "/ask", body: welcome.body.prefix(16) + Data(count: 8) + question)!)
        #expect(data(engine.evaluateScript("Noise.open(end.receive, 0, list('\(list(reply.body))')).slice(6).join()")) == Data("secret picture".utf8))
    }

    @Test func theScriptEncryptsAsAppleDoes() throws {
        let engine = try engine()
        for length in [0, 1, 15, 16, 17, 63, 64, 65, 127, 128, 1000, 4099] {
            let key = SymmetricKey(size: .bits256), text = Data((0..<length).map { _ in UInt8.random(in: 0...255) }), number = UInt64.random(in: 0..<1 << 53)
            let sealed = try #require(NoiseReply.seal(text, key, number, Data("extra".utf8))), secret = key.withUnsafeBytes { Data($0) }
            #expect(data(engine.evaluateScript("Noise.seal(list('\(list(secret))'), \(number), list('\(list(text))'), list('\(list(Data("extra".utf8)))')).join()")) == sealed)
            #expect(data(engine.evaluateScript("Noise.open(list('\(list(secret))'), \(number), list('\(list(sealed))'), list('\(list(Data("extra".utf8)))')).join()")) == text)
        }
    }

    /// Without this the live view would be slower than before.
    @Test func openingAPictureTakesAMoment() throws {
        let engine = try engine()
        let took = engine.evaluateScript("var key = nacl.randomBytes(32), big = Noise.seal(key, 1, new Uint8Array(300000)); for (let i = 0; i < 20; i++) Noise.open(key, 1, big); const from = Date.now(); for (let i = 0; i < 20; i++) Noise.open(key, 1, big); (Date.now() - from) / 20")?.toDouble() ?? .infinity
        print("Opening a live picture of 300 KB takes the page \(took) ms")
        #expect(took < 60)
    }
}
#endif
#endif
