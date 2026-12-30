import AppKit
import Looks
import SwiftUI
import Words

/// Settings > Appearance. Every change shows at once, in the pictures at the top and in the window behind.
struct AppearancePane: View {
    @ObservedObject var looks: LookBook

    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var isOpaque
    /// The view whose colors are being chosen, if each has its own.
    @ViewState private var place = Look.Place.shooting

    private var look: Look { looks.look }

    private func looked(_ place: Look.Place) -> Looked {
        Looked(look, in: place, isDark: scheme == .dark, isStrong: contrast == .increased, isBesidePhoto: place == .photo, glass: isOpaque ? .solid : nil)
    }

    var body: some View {
        Form {
            Section {
                previews
                Toggle(isOn: Binding(get: { look.isPerPlace }, set: { looks.look.choosePerPlace($0) })) {
                    Text("Choose colors for each view")
                    if look.isPerPlace { Text("Click a view above, and the colors below are for that one.") }
                }
            }
            Section {
                appearances
                if look.appearance == .auto {
                    Picker("When the Mac is dark", selection: $looks.look.darkIsBlack) {
                        Text("Dark").tag(false)
                        Text("Black").tag(true)
                    }
                    .pickerStyle(.segmented)
                }
            } footer: {
                Text("Black turns the pixels of an OLED display off, and gives any other display its deepest black.").formFooter()
            }
            Section(look.isPerPlace ? loc("Colors of \(place.rawValue)") : loc("Colors")) {
                // A large photo has the background of the view that it was opened in.
                if !look.isPerPlace || place != .photo { TintRow(tint: tint) }
                if !look.isPerPlace || place != .library { SurroundRow(surround: surround, tones: looked(place).tones, place: place) }
            }
            Section("Strength") {
                contrastRow
                strengthRow
                glassRow
            }
            Section {
                LabeledContent {
                    Button("Reset", action: looks.reset).disabled(looks.isStandard)
                } label: {
                    Text("Standard colors")
                    Text("Light or dark stays as you chose it.")
                }
            }
        }
        .formStyle(.grouped)
        .modifier(HardTopEdge())
        .atMost(height: 700)
    }

    private var tint: Binding<Look.Tint> { Binding(get: { look[tintOf: place] }, set: { looks.look[tintOf: place] = $0 }) }
    private var surround: Binding<Look.Surround> { Binding(get: { look[surroundOf: place] }, set: { looks.look[surroundOf: place] = $0 }) }

    // MARK: Pictures

    private var previews: some View {
        HStack(spacing: 14) {
            ForEach(Look.Place.allCases, id: \.self) { each in
                let isChosen = look.isPerPlace && place == each
                Button { place = each } label: {
                    VStack(spacing: 7) {
                        PlacePicture(place: each)
                            .environment(\.looked, looked(each))
                            .frame(maxWidth: .infinity)
                            .frame(height: 122)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
                            .padding(4)
                            .overlay { if isChosen { RoundedRectangle(cornerRadius: 12).strokeBorder(.tint, lineWidth: 3) } }
                        Text(loc(key: each.rawValue)).font(.callout).fontWeight(isChosen ? .semibold : .regular)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.keyed(.plain, corner: 12))
                .keyChoice("place", isChosen: isChosen)
                .environment(\.walksByKeys, look.isPerPlace)
                .allowsHitTesting(look.isPerPlace)
                .accessibilityHidden(!look.isPerPlace)
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }

    private var appearances: some View {
        HStack(spacing: 14) {
            ForEach(Look.Appearance.allCases, id: \.self) { each in
                let isChosen = look.appearance == each
                Button { looks.look.appearance = each } label: {
                    VStack(spacing: 7) {
                        AppearancePicture(look: look, appearance: each)
                            .frame(width: 112, height: 70)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
                            .padding(4)
                            .overlay { if isChosen { RoundedRectangle(cornerRadius: 12).strokeBorder(.tint, lineWidth: 3) } }
                        Text(each == .light ? loc("Light", "appearance") : loc(key: each.rawValue)).font(.callout).fontWeight(isChosen ? .semibold : .regular)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.keyed(.plain, corner: 12))
                .keyChoice("appearance", isChosen: isChosen)
                .help(each == .auto ? loc("As the Mac") : each.rawValue)
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Appearance")
    }

    // MARK: Strength

    private var contrastRow: some View {
        Slider(value: contrast == .increased ? .constant(1) : $looks.look.contrast, in: 0...1, step: 0.25) {
            Text("Contrast")
            if contrast == .increased { Text("The Mac\u{2019}s Increase Contrast is on, so it is at its highest.") }
        } minimumValueLabel: {
            Text("Standard")
        } maximumValueLabel: {
            Text("High")
        }
        .disabled(contrast == .increased)
    }

    /// The standard is in the middle. To the right it goes three times as far, because more takes more to be seen.
    private var strengthRow: some View {
        let shown = Binding<Double> { look.strength <= 1 ? look.strength - 1 : (look.strength - 1) / (Look.strongest - 1) } set: {
            looks.look.strength = $0 <= 0 ? $0 + 1 : 1 + $0 * (Look.strongest - 1)
        }
        let isGray = look[tintOf: .shooting] == .neutral && look[tintOf: .library] == .neutral
        return Slider(value: shown, in: -1...1, step: 0.25) {
            Text("Color")
            if isGray { Text("Neutral has no color.") }
        } minimumValueLabel: {
            Text("Gray")
        } maximumValueLabel: {
            Text("Rich")
        }
        .disabled(isGray)
    }

    @ViewBuilder private var glassRow: some View {
        Picker(selection: isOpaque ? .constant(.solid) : $looks.look.glass) {
            ForEach(Look.Glass.allCases, id: \.self) { Text(loc(key: $0.rawValue)).tag($0) }
        } label: {
            Text("Liquid Glass")
            Text(isOpaque ? loc("The Mac\u{2019}s Reduce Transparency is on.") : loc("Of pop-ups, and of the controls that float over the picture"))
        }
        .pickerStyle(.segmented)
        .disabled(isOpaque)
        if #available(macOS 26, *) {
            LabeledContent {
                Button("Open System Settings\u{2026}") {
                    if let page = URL(string: "x-apple.systempreferences:com.apple.Appearance-Settings.extension") { NSWorkspace.shared.open(page) }
                }
            } label: {
                Text("Glass of toolbars and menus")
                Text("The Mac decides about these, for all apps.")
            }
        }
    }
}

/// Bright pictures would shine through the names of the tabs.
private struct HardTopEdge: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) { content.scrollEdgeEffectStyle(.hard, for: .top) } else { content }
    }
}

// MARK: Choosing colors

/// A swatch with its name, and a ring if it is the one.
private struct Swatch<Fill: View>: View {
    let name: String
    /// The swatches among which it is one.
    let group: String
    let isOn: Bool
    let action: () -> Void
    @ViewBuilder let fill: Fill

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                fill.frame(width: 30, height: 30)
                    .clipShape(Circle())
                    // On a form of the same color it would vanish.
                    .overlay(Circle().strokeBorder(.primary.opacity(0.25)))
                    .padding(4)
                    .overlay { if isOn { Circle().strokeBorder(.tint, lineWidth: 3) } }
                SwatchName(name: name, isOn: isOn)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.keyed(.plain, corner: 8))
        .keyChoice(group, isChosen: isOn)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct SwatchName: View {
    let name: String
    let isOn: Bool

    var body: some View {
        Text(name).font(.caption).fontWeight(isOn ? .semibold : .regular).multilineTextAlignment(.center)
            .lineLimit(2, reservesSpace: name.contains(" ")).frame(width: 70).frame(maxHeight: .infinity, alignment: .top)
    }
}

/// The Mac's own color picker, in line with the swatches.
private struct OwnColor: View {
    let shade: Shade?
    let start: Shade
    let choose: (Shade) -> Void

    var body: some View {
        VStack(spacing: 5) {
            ColorPicker("Custom", selection: Binding(get: { Color(shade ?? start) }, set: { if let new = Shade($0) { choose(new) } }), supportsOpacity: false)
                .labelsHidden()
                .frame(width: 44, height: 38)
                .colorByKeys()
            SwatchName(name: loc("Custom"), isOn: shade != nil)
        }
    }
}

private struct TintRow: View {
    @Binding var tint: Look.Tint

    private var own: Shade? { if case .own(let shade) = tint { shade } else { nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Background")
            HStack(alignment: .top, spacing: 0) {
                ForEach(Look.Tint.all, id: \.self) { each in
                    Swatch(name: each.name, group: "tint", isOn: tint == each) { tint = each } fill: { Color(each.swatch) }
                }
                OwnColor(shade: own, start: tint.swatch) { tint = .own($0) }
            }
            .fixedSize(horizontal: false, vertical: true)
            if own != nil {
                Text("Your color sets the hue. How light or dark each part is follows from the appearance, so that everything stays readable.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Background")
    }
}

private struct SurroundRow: View {
    @Binding var surround: Look.Surround
    let tones: Tones
    let place: Look.Place

    private var own: Shade? { if case .own(let shade) = surround { shade } else { nil } }

    var body: some View {
        let around = tones[place == .shooting ? .aroundLive : .aroundPhoto]
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Around the picture")
                Text("Beside the live view and photos, outside the crop").font(.callout).foregroundStyle(.secondary)
            }
            HStack(alignment: .top, spacing: 0) {
                ForEach(Look.Surround.all, id: \.self) { each in
                    Swatch(name: each.name, group: "surround", isOn: surround == each) { surround = each } fill: { Color(each.shade ?? tones[each == .toolbar ? .bar : .ground]) }
                }
                OwnColor(shade: own, start: around) { surround = .own($0) }
            }
            .fixedSize(horizontal: false, vertical: true)
            if let remark = Tones.remark(on: around) {
                HStack(alignment: .firstTextBaseline) {
                    Text(remark).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Use Middle Gray") { surround = .middleGray }.help("What color is judged against in print and film")
                }
                .font(.callout)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Around the picture")
    }
}

private extension Shade {
    init?(_ color: Color) {
        guard let plain = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        self.init(red: plain.redComponent, green: plain.greenComponent, blue: plain.blueComponent)
    }
}

// MARK: Drawings

/// A part of the app in small, with the real colors and the real glass.
private struct PlacePicture: View {
    let place: Look.Place

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { _ in Circle().fill(Theme.line).frame(width: 5, height: 5) }
                RoundedRectangle(cornerRadius: 2).fill(Theme.ink).frame(width: 34, height: 4).padding(.leading, 4)
                Spacer()
                Capsule().fill(Theme.soft).frame(width: 22, height: 6)
            }
            .padding(.horizontal, 7).frame(height: 15).background(Theme.bar)
            content.background(Theme.ground)
        }
    }

    @ViewBuilder private var content: some View {
        switch place {
        case .shooting:
            HStack(spacing: 5) {
                VStack(spacing: 5) {
                    picture(Theme.liveGround).overlay(alignment: .trailing) { rail(isVertical: true).padding(5) }
                    HStack(spacing: 3) { ForEach(0..<6, id: \.self) { SamplePhoto(kind: $0).frame(height: 14) } }
                }
                VStack(spacing: 4) { ForEach(0..<3, id: \.self) { dial(isActive: $0 == 0) } }.frame(width: 44)
            }
            .padding(5)
        case .photo:
            HStack(spacing: 5) {
                picture(Theme.photoGround).overlay(alignment: .bottom) { rail(isVertical: false).padding(5) }
                VStack(alignment: .leading, spacing: 5) {
                    ForEach([28, 20, 32, 16, 24], id: \.self) { width in
                        HStack(spacing: 3) {
                            Capsule().fill(Theme.soft).frame(width: 7, height: 3)
                            Capsule().fill(Theme.ink).frame(width: CGFloat(width) - 7, height: 3)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(6).frame(width: 46, alignment: .leading).background(Theme.panel, in: RoundedRectangle(cornerRadius: 4)).edged(4)
            }
            .padding(5)
        case .library:
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach([26, 32, 20, 28, 24], id: \.self) { Capsule().fill($0 == 32 ? Theme.ink : Theme.soft).frame(width: $0, height: 3) }
                    Spacer(minLength: 0)
                }
                .padding(7).frame(width: 46, alignment: .leading).background(Theme.bar)
                Grid(horizontalSpacing: 5, verticalSpacing: 5) {
                    ForEach(0..<3, id: \.self) { row in
                        GridRow { ForEach(0..<3, id: \.self) { SamplePhoto(kind: row * 3 + $0) } }
                    }
                }
                .padding(6)
            }
        }
    }

    private func picture(_ around: Tone) -> some View {
        ZStack {
            around
            SamplePhoto(kind: 0).aspectRatio(1.5, contentMode: .fit).padding(.horizontal, 10).padding(.vertical, 6)
        }
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    /// The buttons over the picture.
    private func rail(isVertical: Bool) -> some View {
        let line = isVertical ? AnyLayout(VStackLayout(spacing: 5)) : AnyLayout(HStackLayout(spacing: 5))
        return line { ForEach(0..<3, id: \.self) { _ in Circle().fill(Theme.ink).frame(width: 5, height: 5) } }
            .padding(isVertical ? .horizontal : .vertical, 5).padding(isVertical ? .vertical : .horizontal, 7)
            .floatingGlass(in: Capsule())
    }

    private func dial(isActive: Bool) -> some View {
        VStack(spacing: 4) {
            Circle().fill(isActive ? Theme.mark : Theme.line).frame(width: 5, height: 5)
            Capsule().fill(Theme.ink).frame(width: 22, height: 4)
            Capsule().fill(Theme.soft).frame(width: 14, height: 3)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(isActive ? Theme.raised : Theme.panel, in: RoundedRectangle(cornerRadius: 4))
        .edged(4)
    }
}

/// Fruit on a table, as in the demo. Its colors never change, so that one can see what changes around it.
private struct SamplePhoto: View {
    let kind: Int

    private static let walls = [0xC9BBA6, 0x8FA3AE, 0xD8D3CB, 0x6E6A66, 0xB9A7A0], fruits = [0xA9B24C, 0xC8573A, 0xE0A63B, 0x8A9A3E]

    var body: some View {
        GeometryReader { space in
            let size = space.size
            LinearGradient(colors: [Color(hex: Self.walls[kind % Self.walls.count]), Color(hex: Self.walls[kind % Self.walls.count]).opacity(0.75)], startPoint: .top, endPoint: .bottom)
                .background(.black)
            Rectangle().fill(.black.opacity(0.25)).frame(height: size.height * 0.3).frame(maxHeight: .infinity, alignment: .bottom)
            Ellipse().fill(Color(hex: Self.fruits[kind % Self.fruits.count])).frame(width: size.height * 0.46, height: size.height * 0.52)
                .position(x: size.width * 0.42, y: size.height * 0.56)
            Ellipse().fill(Color(hex: Self.fruits[(kind + 1) % Self.fruits.count])).frame(width: size.height * 0.36, height: size.height * 0.36)
                .position(x: size.width * 0.66, y: size.height * 0.64)
        }
        .clipped()
    }
}

/// A window in light, dark or black, or half and half.
private struct AppearancePicture: View {
    let look: Look
    let appearance: Look.Appearance

    private func looked(isDark: Bool) -> Looked {
        var look = look
        look.appearance = appearance
        return Looked(look, isDark: isDark)
    }

    var body: some View {
        switch appearance {
        case .auto:
            window.environment(\.looked, looked(isDark: false))
                .overlay { window.environment(\.looked, looked(isDark: true)).mask(alignment: .trailing) { GeometryReader { Rectangle().padding(.leading, $0.size.width / 2) } } }
        default:
            window.environment(\.looked, looked(isDark: appearance != .light))
        }
    }

    private var window: some View {
        VStack(spacing: 0) {
            Theme.bar.frame(height: 13)
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 4).fill(Theme.panel).edged(4)
                VStack(spacing: 6) {
                    ForEach(0..<2, id: \.self) { index in
                        VStack(spacing: 4) {
                            Circle().fill(index == 0 ? Theme.mark : Theme.line).frame(width: 5, height: 5)
                            Capsule().fill(Theme.ink).frame(width: 18, height: 4)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(index == 0 ? Theme.raised : Theme.panel, in: RoundedRectangle(cornerRadius: 4))
                        .edged(4)
                    }
                }
                .frame(width: 34)
            }
            .padding(6)
            .background(Theme.ground)
        }
    }
}

// MARK: Menus

/// View > Appearance.
struct LookItems: View {
    @ObservedObject var looks: LookBook
    @Environment(\.openSettings) private var openSettings
    @AppStorage("settingsPane", store: Storage.defaults) private var pane = "Appearance"

    var body: some View {
        Picker("Appearance", selection: $looks.look.appearance) { ForEach(Look.Appearance.allCases, id: \.self) { Text($0 == .light ? loc("Light", "appearance") : loc(key: $0.rawValue)).tag($0) } }
            .pickerStyle(.inline).labelsHidden()
        Divider()
        Button("Appearance Settings\u{2026}") { pane = "Appearance"; openSettings() }
    }
}

/// What is around the picture, also with a right click beside it.
struct SurroundItems: View {
    @ObservedObject var looks: LookBook
    let place: Look.Place
    /// Not in a menu that is called so already.
    var hasTitle = true
    @Environment(\.openSettings) private var openSettings
    @AppStorage("settingsPane", store: Storage.defaults) private var pane = "Appearance"

    private var surround: Binding<Look.Surround> { Binding(get: { looks.look[surroundOf: place] }, set: { looks.look[surroundOf: place] = $0 }) }

    var body: some View {
        // An empty title would still take up a line.
        if hasTitle { picker } else { picker.labelsHidden() }
        Divider()
        Button("Appearance Settings\u{2026}") { pane = "Appearance"; openSettings() }
    }

    private var picker: some View {
        Picker("Around the Picture", selection: surround) {
            ForEach(Look.Surround.all, id: \.self) { Text($0.name).tag($0) }
            // Chosen in Settings, and not to be lost sight of here.
            if case .own = surround.wrappedValue { Text(surround.wrappedValue.name).tag(surround.wrappedValue) }
        }
        .pickerStyle(.inline)
    }
}
