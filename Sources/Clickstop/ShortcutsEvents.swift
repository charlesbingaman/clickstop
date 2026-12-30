import AppKit
import Words

/// Runs shortcuts through macOS's own helper "Shortcuts Events". The sandbox allows this way, and not the command line tool.
enum ShortcutsEvents {
    private static let id = "com.apple.shortcuts.events"

    struct Failure: LocalizedError {
        let errorDescription: String?
    }

    static func list() async throws -> [AutomationEvents.AppleShortcut] {
        func all(_ property: String) -> NSAppleEventDescriptor {
            let shortcuts = object("srct", "indx", NSAppleEventDescriptor(descriptorType: code("abso"), data: bytes("all "))!, in: .null())
            return object("prop", "prop", NSAppleEventDescriptor(typeCode: code(property)), in: shortcuts)
        }
        let names = texts(try await send("core", "getd", [("----", all("pnam"))], limit: 30))
        let ids = texts(try await send("core", "getd", [("----", all(loc("ID  ")))], limit: 30))
        guard names.count == ids.count else { throw Failure(errorDescription: loc("The shortcuts could not be read.")) }
        return zip(ids, names).map { AutomationEvents.AppleShortcut(id: $0, name: $1) }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func run(_ shortcut: String, with files: [URL], limit: TimeInterval) async throws {
        let which = object("srct", loc("ID  "), NSAppleEventDescriptor(string: shortcut), in: .null())
        var input = files.map { NSAppleEventDescriptor(fileURL: $0) }
        if input.count > 1 {
            let list = NSAppleEventDescriptor.list()
            for file in input { list.insert(file, at: 0) }
            input = [list]
        }
        _ = try await send("srct", "run ", [("----", which)] + input.map { ("inpt", $0) }, limit: limit)
    }

    private static func send(_ suite: String, _ event: String, _ values: [(String, NSAppleEventDescriptor)], limit: TimeInterval) async throws -> NSAppleEventDescriptor? {
        // Unlike a script, an event does not start the helper by itself.
        if NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty {
            guard let place = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { throw Failure(errorDescription: loc("This Mac has no Shortcuts.")) }
            let choices = NSWorkspace.OpenConfiguration()
            choices.activates = false
            choices.addsToRecentItems = false
            _ = try await NSWorkspace.shared.openApplication(at: place, configuration: choices)
        }
        nonisolated(unsafe) let message = NSAppleEventDescriptor(eventClass: code(suite), eventID: code(event), targetDescriptor: NSAppleEventDescriptor(bundleIdentifier: id),
                                                                returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        for (name, value) in values { message.setParam(value, forKeyword: code(name)) }
        // It waits until the shortcut has ended, so it needs a thread of its own.
        return try await withCheckedThrowingContinuation { done in
            Thread.detachNewThread {
                done.resume(with: Result<NSAppleEventDescriptor?, any Error> {
                    let reply = try message.sendEvent(options: .waitForReply, timeout: limit)
                    if let fault = reply.paramDescriptor(forKeyword: code("errn"))?.int32Value, fault != 0 {
                        throw Failure(errorDescription: reply.paramDescriptor(forKeyword: code("errs"))?.stringValue ?? loc("Error \(fault)"))
                    }
                    return reply.paramDescriptor(forKeyword: code("----"))
                })
            }
        }
    }

    private static func object(_ kind: String, _ form: String, _ which: NSAppleEventDescriptor, in container: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        let record = NSAppleEventDescriptor.record()
        record.setDescriptor(NSAppleEventDescriptor(typeCode: code(kind)), forKeyword: code("want"))
        record.setDescriptor(NSAppleEventDescriptor(enumCode: code(form)), forKeyword: code("form"))
        record.setDescriptor(which, forKeyword: code("seld"))
        record.setDescriptor(container, forKeyword: code("from"))
        return record.coerce(toDescriptorType: code("obj ")) ?? record
    }

    private static func texts(_ list: NSAppleEventDescriptor?) -> [String] {
        guard let list, list.numberOfItems > 0 else { return [] }
        return (1...list.numberOfItems).compactMap { list.atIndex($0)?.stringValue }
    }

    private static func code(_ text: String) -> FourCharCode { text.utf8.reduce(0) { $0 << 8 | FourCharCode($1) } }
    /// In the order of this Mac's processor, as macOS keeps such values.
    private static func bytes(_ text: String) -> Data { withUnsafeBytes(of: code(text)) { Data($0) } }
}
