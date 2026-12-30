// hands <x> <y>: does what stdin says, places counted from the window at x, y. move x y ms | scroll n gap | click | down | up | key code [cmd shift alt] | type gap text | wait ms | mark name
import AppKit
let ox = Double(CommandLine.arguments[1])!, oy = Double(CommandLine.arguments[2])!
let src = CGEventSource(stateID: .hidSystemState)
var at = CGEvent(source: nil)!.location, held = false
func nap(_ ms: Double) { usleep(UInt32(max(0, ms) * 1000)) }
func mouse(_ t: CGEventType) { let e = CGEvent(mouseEventSource: src, mouseType: t, mouseCursorPosition: at, mouseButton: .left)!; e.setIntegerValueField(.mouseEventClickState, value: 1); e.post(tap: .cghidEventTap) }
func now(_ s: String) { print("\(Int(Date().timeIntervalSince1970 * 1000)) \(s)"); fflush(stdout) }
while let line = readLine() {
    let w = line.split(separator: " ").map(String.init); guard let c = w.first else { continue }
    switch c {
    case "move":
        let to = CGPoint(x: ox + Double(w[1])!, y: oy + Double(w[2])!), from = at, steps = max(1, Int(Double(w[3])! / 8))
        for i in 1...steps { let t = Double(i) / Double(steps), k = t * t * (3 - 2 * t); at = CGPoint(x: from.x + (to.x - from.x) * k, y: from.y + (to.y - from.y) * k); mouse(held ? .leftMouseDragged : .mouseMoved); nap(8) }
    case "scroll": let n = Int(w[1])!; for _ in 0..<abs(n) { now("scroll"); CGEvent(scrollWheelEvent2Source: src, units: .line, wheelCount: 1, wheel1: n > 0 ? 1 : -1, wheel2: 0, wheel3: 0)!.post(tap: .cghidEventTap); nap(Double(w[2])!) }
    case "click": now("click"); mouse(.leftMouseDown); nap(60); mouse(.leftMouseUp)
    case "down": held = true; mouse(.leftMouseDown)
    case "up": held = false; mouse(.leftMouseUp)
    case "key":
        var f: CGEventFlags = []; if w.contains("cmd") { f.insert(.maskCommand) }; if w.contains("shift") { f.insert(.maskShift) }; if w.contains("alt") { f.insert(.maskAlternate) }
        now("key \(w[1])"); for d in [true, false] { let e = CGEvent(keyboardEventSource: src, virtualKey: UInt16(w[1])!, keyDown: d)!; e.flags = f; e.post(tap: .cghidEventTap); nap(50) }
    case "type":
        for ch in w.dropFirst(2).joined(separator: " ") { now("type \(ch)"); for d in [true, false] { let e = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: d)!; let u = Array(String(ch).utf16); e.flags = []; e.keyboardSetUnicodeString(stringLength: u.count, unicodeString: u); e.post(tap: .cghidEventTap); nap(12) }; nap(Double(w[1])!) }
    case "wait": nap(Double(w[1])!)
    case "mark": now("mark " + w.dropFirst().joined(separator: " "))
    default: now("? " + line)
    }
}
