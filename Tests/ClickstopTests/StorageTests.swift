import Foundation
import Testing
@testable import Clickstop

struct StorageTests {
    @Test func settingsFromTheFirstNameComeAlongOnce() throws {
        let place = FileManager.default.temporaryDirectory.appendingPathComponent("app.clickstop.tests.\(UUID().uuidString)").path
        let older = place + ".older", newer = place + ".newer"
        let old = try #require(UserDefaults(suiteName: older)), new = try #require(UserDefaults(suiteName: newer))
        defer { [older, newer].forEach { new.removePersistentDomain(forName: $0) } }
        old.set("a", forKey: "both")
        old.set(["/Photos"], forKey: "folders")
        new.set("b", forKey: "both")
        Storage.bringSettings(from: older, to: new)
        #expect(new.string(forKey: "both") == "b")
        #expect(new.stringArray(forKey: "folders") == ["/Photos"])
        // What is taken out later stays out, and the old settings stay as they are.
        new.removeObject(forKey: "folders")
        Storage.bringSettings(from: older, to: new)
        #expect(new.object(forKey: "folders") == nil)
        #expect(old.string(forKey: "both") == "a")
    }
}
