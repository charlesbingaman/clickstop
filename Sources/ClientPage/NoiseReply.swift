#if canImport(CryptoKit)
import CryptoKit
#elseif canImport(Crypto)
// The same as an open package, for trying this without a Mac.
import Crypto
#endif
#if canImport(CryptoKit) || canImport(Crypto)
import Foundation

/// The Mac's side of Noise_IK_25519_ChaChaPoly_SHA512 (noiseprotocol.org, revision 34): from one message of a browser and
/// one answer come two keys that nobody who listens can know, also not later, and the proof of who the browser is.
struct NoiseReply {
    typealias Key = Curve25519.KeyAgreement.PrivateKey

    /// The browser's own public key.
    let sender: Data
    let text: Data
    private var state: State
    private let ephemeral: Curve25519.KeyAgreement.PublicKey
    private let known: Curve25519.KeyAgreement.PublicKey

    /// Nil if it was not made for this key, or was changed on the way.
    init?(to message: Data, key: Key, prologue: Data) {
        let message = Data(message)
        var state = State(prologue: prologue, key: key.publicKey.rawRepresentation)
        guard message.count >= 96, let ephemeral = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: message[..<32]) else { return nil }
        state.mix(message[..<32])
        guard state.mixKey(key, ephemeral), let sender = state.open(message[32..<80]),
              let known = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: sender), state.mixKey(key, known),
              let text = state.open(message[80...]) else { return nil }
        (self.sender, self.text, self.state, self.ephemeral, self.known) = (sender, text, state, ephemeral, known)
    }

    /// - Parameter fresh: a new key for each answer. Only the tests with published values choose it.
    func answer(_ text: Data, with fresh: Key = Key()) -> (message: Data, receive: SymmetricKey, send: SymmetricKey)? {
        var state = state
        let own = fresh.publicKey.rawRepresentation
        state.mix(own)
        guard state.mixKey(fresh, ephemeral), state.mixKey(fresh, known), let sealed = state.seal(text) else { return nil }
        let (receive, send) = state.split()
        return (own + sealed, receive, send)
    }

    /// Text with 16 bytes that prove nothing was changed.
    static func seal(_ text: Data, _ key: SymmetricKey, _ number: UInt64, _ extra: Data = Data()) -> Data? {
        guard let nonce = nonce(number), let box = try? ChaChaPoly.seal(text, using: key, nonce: nonce, authenticating: extra) else { return nil }
        return box.ciphertext + box.tag
    }

    static func open(_ sealed: Data, _ key: SymmetricKey, _ number: UInt64, _ extra: Data = Data()) -> Data? {
        guard sealed.count >= 16, let nonce = nonce(number),
              let box = try? ChaChaPoly.SealedBox(nonce: nonce, ciphertext: sealed.dropLast(16), tag: sealed.suffix(16)) else { return nil }
        return try? ChaChaPoly.open(box, using: key, authenticating: extra)
    }

    private static func nonce(_ number: UInt64) -> ChaChaPoly.Nonce? {
        try? ChaChaPoly.Nonce(data: Data(count: 4) + withUnsafeBytes(of: number.littleEndian) { Data($0) })
    }

    /// What both sides mix every step into. One changed bit anywhere, and nothing after it opens.
    private struct State {
        private var hash: Data
        private var chain: Data
        private var key = SymmetricKey(size: .bits256)
        private var number: UInt64 = 0

        init(prologue: Data, key: Data) {
            let name = Data("Noise_IK_25519_ChaChaPoly_SHA512".utf8)
            hash = name + Data(count: 64 - name.count)
            chain = hash
            mix(prologue)
            mix(key)
        }

        mutating func mix(_ data: Data) { hash = Data(SHA512.hash(data: hash + data)) }

        /// False for a key that gives away the result.
        mutating func mixKey(_ own: Key, _ other: Curve25519.KeyAgreement.PublicKey) -> Bool {
            guard let secret = try? own.sharedSecretFromKeyAgreement(with: other) else { return false }
            let (first, second) = derive(secret.withUnsafeBytes { Data($0) })
            chain = first
            key = SymmetricKey(data: second.prefix(32))
            number = 0
            return true
        }

        mutating func seal(_ text: Data) -> Data? {
            guard let sealed = NoiseReply.seal(text, key, number, hash) else { return nil }
            number += 1
            mix(sealed)
            return sealed
        }

        mutating func open(_ sealed: Data) -> Data? {
            guard let text = NoiseReply.open(sealed, key, number, hash) else { return nil }
            number += 1
            mix(sealed)
            return text
        }

        func split() -> (SymmetricKey, SymmetricKey) {
            let (first, second) = derive(Data())
            return (SymmetricKey(data: first.prefix(32)), SymmetricKey(data: second.prefix(32)))
        }

        private func derive(_ input: Data) -> (Data, Data) {
            func code(_ key: Data, _ data: Data) -> Data { Data(HMAC<SHA512>.authenticationCode(for: data, using: SymmetricKey(data: key))) }
            let root = code(chain, input), first = code(root, Data([1]))
            return (first, code(root, first + Data([2])))
        }
    }
}
#endif
