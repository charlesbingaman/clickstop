import AppKit
// sheet.swift <out.png>: candidates for the focus point, between their neighbours, at the size of the bar and of a tile.
let glyphs = "/System/Library/CoreServices/CoreGlyphs.bundle/Contents/Resources/"
if let all = NSDictionary(contentsOfFile: glyphs + "name_availability.plist"), let symbols = all["symbols"] as? [String: String], let years = all["year_to_release"] as? [String: [String: String]] {
    for (name, year) in symbols.sorted(by: { $0.key < $1.key }) where ["viewfinder", "scope", "target", "focus", "crosshair", "reticle", "dot.square", "metering", "inset.filled.center", "center.inset", "square.dashed", "bracket"].contains(where: name.contains) {
        print(name, "macOS", years[year]?["macOS"] ?? year)
    }
}
func symbol(_ name: String, _ size: CGFloat, _ weight: NSFont.Weight, _ color: NSColor) -> NSImage? {
    NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: size, weight: weight).applying(.init(paletteColors: [color])))
}
func put(_ image: NSImage?, _ x: CGFloat, _ y: CGFloat) {
    guard let image else { return }
    image.draw(in: NSRect(x: x - image.size.width / 2, y: y - image.size.height / 2, width: image.size.width, height: image.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
}
let names = ["viewfinder.rectangular", "dot.square", "viewfinder", "dot.viewfinder", "dot.circle.viewfinder", "circle.viewfinder", "plus.viewfinder", "viewfinder.circle", "target", "scope", "dot.scope", "smallcircle.filled.circle",
             "camera.metering.spot", "camera.metering.center.weighted", "rectangle.center.inset.filled", "square.dashed", "square.dashed.inset.filled", "dot.squareshape.split.2x2", "custom.square", "custom.dot", "custom.wide", "custom.points"]
let row: CGFloat = 56, width: CGFloat = 900, height = CGFloat(names.count) * row + 20
func custom(_ kind: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ color: NSColor, _ line: CGFloat) {
    color.set()
    let w = kind == "wide" || kind == "points" ? size * 1.16 : size, h = kind == "wide" || kind == "points" ? size * 0.86 : size, arm = size * 0.27, r = size * 0.17
    let left = x - w / 2, right = x + w / 2, top = y - h / 2, bottom = y + h / 2
    let path = NSBezierPath(); path.lineWidth = line; path.lineCapStyle = .round
    for (cx, cy, dx, dy) in [(left, top, 1.0, 1.0), (right, top, -1.0, 1.0), (right, bottom, -1.0, -1.0), (left, bottom, 1.0, -1.0)] {
        path.move(to: NSPoint(x: cx, y: cy + dy * arm))
        path.line(to: NSPoint(x: cx, y: cy + dy * r))
        path.curve(to: NSPoint(x: cx + dx * r, y: cy), controlPoint1: NSPoint(x: cx, y: cy + dy * r * 0.45), controlPoint2: NSPoint(x: cx + dx * r * 0.45, y: cy))
        path.line(to: NSPoint(x: cx + dx * arm, y: cy))
    }
    path.stroke()
    let s = size * 0.3
    switch kind {
    case "dot": NSBezierPath(ovalIn: NSRect(x: x - s / 2, y: y - s / 2, width: s, height: s)).fill()
    case "points":
        let p = size * 0.17
        for dx in [-1.0, 0, 1] { NSBezierPath(roundedRect: NSRect(x: x + dx * size * 0.29 - p / 2, y: y - p / 2, width: p, height: p), xRadius: 1, yRadius: 1).fill() }
    default: NSBezierPath(roundedRect: NSRect(x: x - s / 2, y: y - s / 2, width: s, height: s), xRadius: s * 0.22, yRadius: s * 0.22).fill()
    }
}
func draw(_ name: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ weight: NSFont.Weight, _ color: NSColor) {
    if name.hasPrefix("custom.") { custom(String(name.dropFirst(7)), x, y, size * 1.06, color, size * (weight == .regular ? 0.085 : 0.105)) } else { put(symbol(name, size, weight, color), x, y) }
}
let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width * 2), pixelsHigh: Int(height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
bitmap.size = NSSize(width: width, height: height)
let base = NSGraphicsContext(bitmapImageRep: bitmap)!
base.cgContext.translateBy(x: 0, y: height); base.cgContext.scaleBy(x: 1, y: -1)
NSGraphicsContext.current = NSGraphicsContext(cgContext: base.cgContext, flipped: true)
NSColor(red: 0.05, green: 0.06, blue: 0.1, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: width, height: height).fill()
for (index, name) in names.enumerated() {
    let y = CGFloat(index) * row + row / 2 + 10
    (name as NSString).draw(at: NSPoint(x: 16, y: y - 9), withAttributes: [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.white])
    for (place, other) in ["plus.magnifyingglass", "chart.bar.fill", "grid", "", "info.circle", "camera.metering.matrix"].enumerated() {
        let x = 330 + CGFloat(place) * 46
        if other.isEmpty { draw(name, x, y, 17, .medium, .white) } else { put(symbol(other, 17, .medium, .white), x, y) }
    }
    NSColor.white.withAlphaComponent(0.9).setFill(); NSBezierPath(ovalIn: NSRect(x: 632, y: y - 19, width: 38, height: 38)).fill()
    draw(name, 651, y, 17, .medium, .black)
    draw(name, 712, y, 15, .regular, .lightGray)
    draw(name, 760, y, 12, .regular, .white)
    draw(name, 840, y, 38, .medium, .white)
}
try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
