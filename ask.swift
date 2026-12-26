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
for (n, row) in (out["sentence"] as! [[Double]]).enumerated() { print("TOP \(n) " + row.enumerated().sorted { $0.element > $1.element }.prefix(40).map { "\($0.offset):\($0.element)" }.joined(separator: ",")) }
