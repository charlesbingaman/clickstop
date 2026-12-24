import AppKit
import SwiftUI

/// In the macOS 27 SDK `@State` is a macro whose plugin ships only with Xcode. Naming
/// the type picks the property wrapper, so Apple's Command Line Tools are enough.
typealias ViewState<Value> = SwiftUI.State<Value>

/// The Detent look in one place: black first, one blue, and open source type.
/// https://claude.ai/artifact/1X5Rg2gJdkb56zvCfsqhEw
enum Theme {
    static let ground = color(0x101215)
    static let panel = color(0x1A1D22)
    static let raised = color(0x262A31)
    static let key = color(0x30343B)
    static let line = color(0x7A828D)
    static let faint = color(0x8A929D)
    static let soft = color(0xA9B0B9)
    static let ink = color(0xF4F5F6)
    static let glass = color(0x101215).opacity(0.86)
    /// Marks where to read and what to press next, and nothing else.
    static let accent = color(0x1A50FF)
    static let onAccent = Color.white
    static let alert = color(0xFF9A6B)
    static let satin = color(0xD9DCDF)
    /// Neutral, because a tinted surround changes how a photo's color is judged.
    static let photoGround = color(0x777777)

    static let gap: CGFloat = 12
    static let notch: CGFloat = 3
    static let control: CGFloat = 6
    static let panelCorner: CGFloat = 10

    enum Weight: String { case regular = "Regular", medium = "Medium", semibold = "SemiBold" }

    static func text(_ size: CGFloat, _ weight: Weight = .regular) -> Font {
        .custom("Barlow-" + weight.rawValue, fixedSize: size)
    }

    /// For headings and the values on the dials.
    static func display(_ size: CGFloat) -> Font { .custom("BarlowSemiCondensed-SemiBold", fixedSize: size) }

    private static func color(_ hex: Int) -> Color {
        Color(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

/// A picture from the app's Brand folder.
struct BrandPicture: View {
    let name: String

    var body: some View {
        if let file = Bundle.main.url(forResource: name, withExtension: "svg", subdirectory: "Brand"),
           let image = NSImage(contentsOf: file) {
            Image(nsImage: image).resizable().scaledToFit().accessibilityLabel("Detent")
        }
    }
}

/// The small label that shows which key does the same thing.
struct KeyCap: View {
    let key: String

    var body: some View {
        Text(key)
            .font(Theme.text(12))
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 18)
            .background(Theme.raised, in: RoundedRectangle(cornerRadius: Theme.notch))
            .overlay(RoundedRectangle(cornerRadius: Theme.notch).strokeBorder(Theme.line, lineWidth: 1))
            .foregroundStyle(Theme.ink)
    }
}
