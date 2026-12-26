/// Whether what is asked for now can come from a shortcut. Clickstop runs shortcuts by itself, and what these do must not start them
/// again. A script of the photographer's own may go on at the same time, and its photos count.
public enum ScriptCaller {
    public static let mayBeShortcut = TaskLocal(wrappedValue: true)
}

#if canImport(AppKit)
import AppKit

extension ScriptCaller {
    /// Shortcuts have an action that runs AppleScript, in a process of their own.
    static func isShortcut(_ event: NSAppleEventDescriptor?) -> Bool {
        // keySenderPIDAttr
        guard var process = event?.attributeDescriptor(forKeyword: 0x7370_6964)?.int32Value else { return false }
        // A shell script in a shortcut can start the one that runs the AppleScript.
        for _ in 0..<12 where process > 1 {
            var path = [CChar](repeating: 0, count: 4096)
            // The sandbox does not tell. A script of the photographer's own then counts as the shortcut that runs at the time, if one does.
            guard proc_pidpath(process, &path, UInt32(path.count)) > 0 else { return ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil }
            let name = String(cString: path)
            if ["WorkflowKit", "Shortcuts", "/usr/bin/shortcuts"].contains(where: name.contains) { return true }
            var facts = proc_bsdinfo()
            guard proc_pidinfo(process, PROC_PIDTBSDINFO, 0, &facts, Int32(MemoryLayout<proc_bsdinfo>.size)) > 0 else { return false }
            process = Int32(facts.pbi_ppid)
        }
        return false
    }
}
#endif
