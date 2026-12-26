import Foundation
import NaturalLanguage
let passages = try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "passages.json"))) as! [[String: String]]
let questions = try! String(contentsOfFile: "questions.txt", encoding: .utf8).split(separator: "\n").map(String.init)
var out: [String: Any] = [:]
func dot(_ a: [Double], _ b: [Double]) -> Double { let n = sqrt(a.reduce(0) { $0 + $1 * $1 } * b.reduce(0) { $0 + $1 * $1 }); return n == 0 ? 0 : (zip(a, b).reduce(0) { $0 + $1.0 * $1.1 } / n * 1000).rounded() / 1000 }
func pieces(_ p: [String: String]) -> [String] {
    var all = ["\(p["page"]!): \(p["title"]!)"]
    let t = p["text"]!; let k = NLTokenizer(unit: .sentence); k.string = t
    k.enumerateTokens(in: t.startIndex..<t.endIndex) { r, _ in all.append(String(t[r])); return true }
    return all
}
if let s = NLEmbedding.sentenceEmbedding(for: .english) {
    let t = Date()
    let v = passages.map { pieces($0).compactMap { s.vector(for: $0) } }
    print("sentence vectors", v.joined().count, Date().timeIntervalSince(t))
    let t2 = Date()
    out["sentence"] = questions.map { q -> [Double] in guard let x = s.vector(for: q) else { return [] }; return v.map { $0.map { dot(x, $0) }.max() ?? 0 } }
    print("ask", Date().timeIntervalSince(t2))
} else { print("no sentence embedding") }
if let c = NLContextualEmbedding(language: .english) {
    print("assets", c.hasAvailableAssets)
    if !c.hasAvailableAssets { let g = DispatchSemaphore(value: 0); c.requestAssets { r, e in print("request", r.rawValue, e as Any); g.signal() }; _ = g.wait(timeout: .now() + 120) }
    do {
        try c.load()
        func vec(_ s: String) -> [Double] {
            guard let r = try? c.embeddingResult(for: s, language: .english) else { return [] }
            var sum = [Double](repeating: 0, count: c.dimension)
            r.enumerateTokenVectors(in: s.startIndex..<s.endIndex) { v, _ in for i in v.indices { sum[i] += v[i] }; return true }
            return sum
        }
        let t = Date(); let v = passages.map { pieces($0).map(vec) }
        print("contextual", Date().timeIntervalSince(t))
        out["contextual"] = questions.map { q -> [Double] in let x = vec(q); return v.map { $0.map { $0.isEmpty ? 0 : dot(x, $0) }.max() ?? 0 } }
    } catch { print("contextual failed", error) }
}
try! JSONSerialization.data(withJSONObject: out).write(to: URL(fileURLWithPath: "out.json"))
