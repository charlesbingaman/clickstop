import SwiftUI

/// In the macOS 27 SDK `@State` is a macro whose plugin ships only with Xcode. Naming
/// the type picks the property wrapper, so Apple's Command Line Tools are enough.
typealias ViewState<Value> = SwiftUI.State<Value>

/// Every color in one place, so a new look is a change to this file only.
/// The grays are neutral on purpose: a tinted surround changes how a photo's color is judged.
enum Theme {
    static let ground = gray(0x16)
    static let panel = gray(0x24)
    static let raised = gray(0x34)
    static let key = gray(0x3F)
    static let line = gray(0x6D)
    static let faint = gray(0x9B)
    static let soft = gray(0xC4)
    static let ink = gray(0xF2)
    static let glass = gray(0x16).opacity(0.8)
    static let accent = Color(red: 0.898, green: 0.282, blue: 0.302)

    static let gap: CGFloat = 12

    private static func gray(_ level: Int) -> Color { Color(white: Double(level) / 255) }
}

/// The small label that shows which key does the same thing.
struct KeyCap: View {
    let key: String

    var body: some View {
        Text(key)
            .font(.system(size: 12))
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 18)
            .background(Theme.key, in: RoundedRectangle(cornerRadius: 5))
            .foregroundStyle(Theme.soft)
    }
}
