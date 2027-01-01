import Cameras
import Foundation
import Testing

@Suite struct CameraModelTests {
    /// Names as real cameras gave them, and what they are.
    @Test(arguments: [("Canon EOS R5", "EOS R5"), ("Canon EOS R5m2", "EOS R5 Mark II"), ("Canon EOS R6m2", "EOS R6 Mark II"), ("Canon EOS R6 Mark III", "EOS R6 Mark III"),
                      ("Canon EOS R50 V", "EOS R50 V"), ("Canon EOS R50", "EOS R50"), ("Canon EOS 5DS R", "EOS 5DS R"), ("Canon EOS-1D X", "EOS-1D X"),
                      ("Canon EOS REBEL T2i", "EOS 550D"), ("Canon EOS Rebel T7i", "EOS 800D"), ("Canon EOS Rebel SL2", "EOS 200D"), ("Canon EOS M50m2", "EOS M50 Mark II")])
    func knowsACameraByWhatItCallsItself(_ reported: String, _ name: String) { #expect(CameraModel.canon(reported)?.name == name) }

    @Test func guessesNothing() {
        #expect(CameraModel.canon("Canon EOS R99") == nil)
        #expect(CameraModel.canon("Canon PowerShot G9") == nil)
        #expect(CameraModel.isCompact("Canon EOS M99"))
        #expect(!CameraModel.isCompact("Canon EOS R5"))
    }

    /// Nothing may say that a model was tried when it was not. Change this only after a shoot with the real camera.
    @Test func onlyTheseWereTried() { #expect(CameraModel.canon.filter { $0.support == .tried }.map(\.name) == ["EOS R5", "EOS R5 C", "EOS 5DS R"]) }

    @Test func eachNameMeansOneCamera() {
        let names = CameraModel.canon.flatMap { [$0.name] + $0.otherNames }.map { $0.lowercased() }
        #expect(Set(names).count == names.count)
        #expect(CameraModel.canon.allSatisfy { abs(Double($0.width) / Double($0.height) - 1.5) < 0.01 })
    }

    /// The manual and the page about Canon cameras name each model, so that nobody has to guess whether theirs was tried.
    @Test func eachModelIsWrittenDown() throws {
        let docs = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../docs").standardized
        let manual = try String(contentsOf: docs.appending(path: "manual.md"), encoding: .utf8), page = try String(contentsOf: docs.appending(path: "cameras/canon.md"), encoding: .utf8)
        let listed = try #require(manual.range(of: "three real Canon cameras so far").flatMap { from in manual[from.upperBound...].range(of: "## ").map { String(manual[from.upperBound..<$0.lowerBound]) } })
        let words = Set(listed.split { ",\n".contains($0) }.flatMap { $0.components(separatedBy: " and ") }.map { part in
            var name = part.trimmingCharacters(in: .whitespaces)
            if let dot = name.firstIndex(of: ".") { name = String(name[..<dot]) }
            return String(name.split(separator: "EOS").last ?? "").trimmingCharacters(in: CharacterSet(charactersIn: " -"))
        })
        for model in CameraModel.canon where model.support != .notControllable {
            #expect(words.contains(String(model.name.dropFirst(4))), "\(model.name) is missing in the manual")
        }
        for model in CameraModel.canon {
            let row = page.split(separator: "\n").first { $0.hasPrefix("| \(model.name) |") }
            #expect(row != nil, "\(model.name) is missing in docs/cameras/canon.md")
            #expect(row?.contains("**Tried**") == (model.support == .tried))
        }
    }
}
