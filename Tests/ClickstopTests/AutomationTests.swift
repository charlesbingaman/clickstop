import AppKit
import Cameras
import CameraSimulator
import Shoots
import Shortcuts
import Testing
@testable import Automation
@testable import Clickstop

/// What Apple's Shortcuts and AppleScript can do with the app, on the simulated camera. No shortcut of whoever runs the tests is started.
@MainActor
@Suite(.serialized) struct AutomationTests {
    private func until(_ isDone: () -> Bool, place: SourceLocation = #_sourceLocation) async throws {
        for _ in 0..<500 where !isDone() { try await Task.sleep(for: .milliseconds(20)) }
        try #require(isDone(), sourceLocation: place)
    }

    private func desk() async throws -> (AutomationDesk, ShootingModel, ScreenSettings) {
        let model = ShootingModel(), settings = ScreenSettings()
        model.startDemo(with: SimulatedCamera(photo: DemoPicture.jpeg(width: 480, phase: 0), frame: DemoPicture.jpeg(width: 480, phase: 0)))
        let desk = AutomationDesk(model, settings, InputMonitor())
        try await until { model.hasFrame && !model.camera.choices.isEmpty }
        return (desk, model, settings)
    }

    // MARK: Names

    @Test func theSettingsHaveTheNamesOfTheCamera() {
        for name in SettingName.allCases { #expect(CameraSetting(rawValue: name.rawValue) != nil, "\(name) is not a setting of the camera") }
    }

    @Test func theCommandsCanBeToldApart() {
        let commands = KeyCommand.allCases.filter(\.isForScripts)
        #expect(commands.count > 40)
        #expect(Set(commands.map(\.title)).count == commands.count, "\(Dictionary(grouping: commands, by: \.title).filter { $0.value.count > 1 }.keys)")
    }

    /// A key in the dictionary without its property in the code would stop a script with an error that nobody understands.
    @Test func theDictionaryMatchesTheCode() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Resources/Clickstop.sdef").standardizedFileURL
        let dictionary = try XMLDocument(contentsOf: file, options: .nodeLoadExternalEntitiesNever)
        func all(_ path: String) throws -> [XMLElement] { try dictionary.nodes(forXPath: path).compactMap { $0 as? XMLElement } }
        func text(_ element: XMLElement, _ name: String) -> String { element.attribute(forName: name)?.stringValue ?? "" }

        for cocoa in try all("//cocoa[@class]") { #expect(NSClassFromString(text(cocoa, "class")) != nil, "There is no class \(text(cocoa, "class"))") }
        let classes: [(String, AnyClass)] = [("//class-extension[@extends='application']", NSApplication.self), ("//class[@name='photo']", ScriptPhoto.self)]
        for (path, kind) in classes {
            for item in try all("\(path)/property | \(path)/element") {
                let key = item.elements(forName: "cocoa").first.map { text($0, "key") } ?? text(item, "name")
                #expect(kind.instancesRespond(to: Selector(key)), "\(kind) has no \(key)")
                if text(item, "access") != "r" { #expect(kind.instancesRespond(to: Selector("set\(key.prefix(1).uppercased())\(key.dropFirst()):")), "\(key) cannot be set") }
            }
        }
        #expect(try Set(all("//enumeration[@name='camera setting']//cocoa").map { text($0, "string-value") }) == Set(SettingName.allCases.map(\.rawValue)))
        #expect(try Set(all("//enumeration[@name='photo flag']//cocoa").map { text($0, "string-value") }) == Set(FlagName.allCases.map(\.rawValue)))
        #expect(try Set(all("//enumeration[@name='photo label']//cocoa").map { text($0, "string-value") }) == Set(LabelName.allCases.map(\.rawValue)))

        // One code for one word, and the other way around.
        var words: [String: String] = [:]
        for item in try all("//*[@code][@name]") {
            let code = text(item, "code"), name = text(item, "name")
            #expect(code.count == (item.name == "command" ? 8 : 4), "The code of \(name) has a wrong length")
            #expect(words[code, default: name] == name, "\(code) stands for \(name) and \(words[code] ?? "")")
            words[code] = name
        }
    }

    // MARK: The camera

    @Test func takesPhotosAndWaitsForThem() async throws {
        let (desk, model, _) = try await desk()
        #expect(desk.camera.name != nil)
        let first = try await desk.takePhoto(focusing: false, waits: true)
        #expect(first.count == 1)
        let photo = try #require(first.first), file = try #require(photo.file)
        #expect(FileManager.default.fileExists(atPath: file.path))
        #expect(desk.photos.first == photo)
        let second = try await desk.takePhoto(focusing: nil, waits: true)
        #expect(second.first != nil && second.first?.id != photo.id)
        #expect(try await desk.takePhoto(focusing: false, waits: false).isEmpty)
        try await until { desk.photos.count == 3 }
        await model.shutDown()
    }

    @Test func changesSettings() async throws {
        let (desk, model, _) = try await desk()
        let offered = desk.values(of: .aperture)
        let other = try #require(offered.last { $0 != desk.value(of: .aperture) && $0 != "Auto" })
        #expect(try await desk.change(.aperture, to: other) == other)
        #expect(desk.value(of: .aperture) == other)
        // Not the nearest one, as when someone types into a dial and sees what comes out.
        await #expect(throws: ScriptProblem.self) { try await desk.change(.aperture, to: "f/3000") }
        await #expect(throws: ScriptProblem.self) { try await desk.change(.kelvin, to: "560") }
        await #expect(throws: ScriptProblem.self) { try await desk.change(.iso, to: "loud") }
        #expect(desk.value(of: .aperture) == other)

        #expect(try await desk.change(.kelvin, to: "4000") == "4000 K")
        #expect(desk.value(of: .whiteBalance) == "Kelvin")
        await model.shutDown()
    }

    @Test func theUsualValuesAreSpelledAsTheCameraDoes() async throws {
        let (desk, model, _) = try await desk()
        // Auto is offered only on Fv.
        for setting in SettingName.allCases where !desk.values(of: setting).isEmpty {
            for value in setting.usual where value != "Auto" {
                #expect(model.camera.choices[CameraSetting(setting)]?.typed(value, in: CameraSetting(setting)) != nil, "The camera has no \(setting) \(value)")
            }
        }
        await model.shutDown()
    }

    @Test func takesASeriesAndLeavesTheOneOfTheApp() async throws {
        let (desk, model, _) = try await desk()
        let own = model.series.plan
        try await desk.startSeries(photos: 2, every: 0.5)
        #expect(model.series.plan == own)
        await #expect(throws: ScriptProblem.self) { try await desk.startSeries(photos: 2, every: 1) }
        try await until { !model.series.isRunning && desk.photos.count == 2 }
        await model.shutDown()
    }

    // MARK: Shoots and photos

    @Test func startsShootsAndSets() async throws {
        let (desk, model, _) = try await desk()
        let shoot = try desk.startShoot("Automation \(UUID().uuidString.prefix(4))", set: "Bottles")
        #expect(shoot.set == "Bottles" && model.shoots.current?.setFolder == shoot.folder)
        #expect(!model.shoots.isChoosing)
        #expect(try desk.startSet("Glasses").set == "Glasses")
        let photo = try #require(try await desk.takePhoto(focusing: false, waits: true).first)
        #expect(photo.shoot == shoot.name && photo.set == "Glasses")
        #expect(photo.file?.path.hasPrefix(try #require(desk.shoot?.folder.path)) == true)
        // The same name again goes on with the same shoot.
        #expect(try desk.startShoot(shoot.name, set: "").folder.deletingLastPathComponent() == shoot.folder.deletingLastPathComponent())
        #expect(throws: ScriptProblem.self) { try desk.startShoot("  ", set: "") }
        await model.shutDown()
    }

    @Test func marksPhotos() async throws {
        let (desk, model, _) = try await desk()
        let photo = try #require(try await desk.takePhoto(focusing: false, waits: true).first)
        let marked = try desk.mark([photo.id], MarkChange(flag: .pick, stars: 4, label: .green))
        #expect(marked.first?.stars == 4 && marked.first?.flag == .pick && marked.first?.label == .green)
        #expect(PhotoWish(kind: .picked, stars: 4).find(in: desk.photos).map(\.id) == [photo.id])
        #expect(try desk.mark([photo.id], MarkChange(flag: FlagName.none)).first?.stars == 4)
        #expect(throws: ScriptProblem.self) { try desk.mark([photo.id], MarkChange(stars: 6)) }
        #expect(throws: ScriptProblem.self) { try desk.mark(["/not/here"], MarkChange(stars: 1)) }
        await model.shutDown()
    }

    // MARK: Shortcuts that run by themselves

    @Test func readsTheListOfShortcuts() {
        let list = AutomationEvents.read("Send (Client) (0C0D1F6B-8F5E-4B0C-9A51-0B8E6F1D2A3C)\nBackup (11111111-2222-3333-4444-555555555555)\nOld one\n")
        #expect(list.map(\.name) == ["Backup", "Old one", "Send (Client)"])
        #expect(list.map(\.id) == ["11111111-2222-3333-4444-555555555555", "Old one", "0C0D1F6B-8F5E-4B0C-9A51-0B8E6F1D2A3C"])
    }

    /// In place of Apple's tool, so that nobody's shortcuts run. It writes down how it was called.
    private func tool(_ script: String) throws -> (tool: URL, calls: () -> [String]) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Clickstop events \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let tool = folder.appendingPathComponent("shortcuts"), log = folder.appendingPathComponent("calls")
        try "#!/bin/sh\necho \"$@\" >> '\(log.path)'\n\(script)\n".write(to: tool, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        return (tool, { ((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init) })
    }

    private func desk(running script: String) async throws -> (AutomationDesk, ShootingModel, () -> [String]) {
        Storage.defaults.removeObject(forKey: "eventShortcuts")
        let model = ShootingModel(), (tool, calls) = try tool(script)
        model.startDemo(with: SimulatedCamera(photo: DemoPicture.jpeg(width: 480, phase: 0), frame: DemoPicture.jpeg(width: 480, phase: 0)))
        let desk = AutomationDesk(model, ScreenSettings(), InputMonitor(), tool: tool)
        try await until { model.hasFrame && !model.camera.choices.isEmpty }
        return (desk, model, calls)
    }

    @Test func runsAShortcutWhenSomethingHappens() async throws {
        let (desk, model, calls) = try await desk(running: "exit 0")
        for event in AutomationEvents.Event.allCases where event != .camera { desk.events.choose(.init(id: event.rawValue, name: event.title), for: event) }
        _ = try desk.startShoot("Events \(UUID().uuidString.prefix(4))", set: "One")
        func ran(_ count: Int, place: SourceLocation = #_sourceLocation) async throws { try await until({ calls().count >= count && !desk.events.isRunning }, place: place) }
        try await ran(1)
        #expect(calls().first?.hasPrefix("run shoot --input-path /") == true)
        _ = try desk.startSet("Two")
        try await ran(2)
        #expect(calls().last?.hasPrefix("run set ") == true && calls().last?.hasSuffix("/Two") == true)
        let photo = try #require(try await desk.takePhoto(focusing: false, waits: true).first)
        try await ran(3)
        #expect(calls().last == "run photo --input-path \(photo.file?.path ?? "")")
        _ = try desk.mark([photo.id], MarkChange(flag: .pick))
        try await ran(4)
        #expect(calls().last?.hasPrefix("run pick ") == true)
        // A pick again changes nothing.
        _ = try desk.mark([photo.id], MarkChange(flag: .pick, stars: 1))
        try await desk.startSeries(photos: 2, every: 0.5)
        try await ran(7)
        #expect(calls().suffix(3).map { $0.split(separator: " ")[1] }.sorted() == ["photo", "photo", "series"])
        #expect(calls().last { $0.hasPrefix("run series") }?.components(separatedBy: "--input-path").count == 3)
        try await until { !desk.events.isRunning }
        #expect(desk.events.fault == nil)
        // The choices are there at the next start.
        #expect(AutomationEvents(model).chosen == desk.events.chosen)
        await model.shutDown()
    }

    @Test func doesNotStartItselfAgain() async throws {
        // The shortcut runs until it may end, however slow the Mac is.
        let end = FileManager.default.temporaryDirectory.appendingPathComponent("Clickstop end \(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: end) }
        let (desk, model, calls) = try await desk(running: "until [ -e '\(end.path)' ]; do sleep 0.1; done")
        for event in [AutomationEvents.Event.photo, .pick, .set] { desk.events.choose(.init(id: event.rawValue, name: event.title), for: event) }
        _ = try await desk.takePhoto(focusing: false, waits: true)
        try await until { desk.events.isRunning }
        // What the shortcut does while it runs.
        let own = try #require(try await desk.takePhoto(focusing: false, waits: false).first)
        _ = try desk.mark([own.id], MarkChange(flag: .pick))
        _ = try desk.startShoot("Own \(UUID().uuidString.prefix(4))", set: "One")
        _ = try desk.startSet("Two")
        #expect(desk.events.isRunning && desk.events.waiting == 0)
        try Data().write(to: end)
        try await until { !desk.events.isRunning && desk.events.waiting == 0 }
        try await Task.sleep(for: .milliseconds(300))
        #expect(calls().count == 1, "\(calls())")
        // Afterward the photographer's own photos start it again, also those of a script while a shortcut runs.
        try FileManager.default.removeItem(at: end)
        _ = try await desk.takePhoto(focusing: false, waits: true)
        try await until { calls().count == 2 }
        _ = try await ScriptCaller.mayBeShortcut.withValue(false) { try await desk.takePhoto(focusing: false, waits: true) }
        #expect(desk.events.isRunning && desk.events.waiting == 1)
        desk.events.stop()
        await model.shutDown()
    }

    @Test func saysWhatWentWrongAndCanBeStopped() async throws {
        let (desk, model, calls) = try await desk(running: "case $2 in bad) echo 'It has no camera.' >&2; exit 1;; *) exec sleep 60;; esac")
        desk.events.choose(.init(id: "bad", name: "Bad One"), for: .set)
        _ = try desk.startShoot("Faults \(UUID().uuidString.prefix(4))", set: "One")
        _ = try desk.startSet("Two")
        try await until { desk.events.fault != nil }
        #expect(desk.events.fault?.contains("Bad One") == true && desk.events.fault?.contains("It has no camera.") == true)
        #expect(model.problem == desk.events.fault)

        desk.events.choose(.init(id: "long", name: "Long One"), for: .set)
        #expect(desk.events.fault == nil)
        for name in ["Three", "Four", "Five"] { model.shoots.start(set: name) }
        try await until { desk.events.isRunning && desk.events.waiting == 2 && calls().count == 2 }
        desk.events.stop()
        try await until { !desk.events.isRunning }
        #expect(desk.events.waiting == 0 && calls().count == 2)
        await model.shutDown()
    }
}
