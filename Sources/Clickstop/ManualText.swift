import AppKit
import Manual
import Shortcuts
import SwiftUI
import Words

/// A line of the manual, with the keys as they are now drawn as keys.
struct ManualLine: View {
    let line: Line
    let size: CGFloat
    @Environment(\.keys) private var keys
    @Environment(\.colorScheme) private var scheme

    init(_ line: Line, size: CGFloat = ManualPage.size) { (self.line, self.size) = (line, size) }

    var body: some View {
        line.parts.reduce(Text("")) { $0 + text($1) }
            .font(.system(size: size))
            .evenLines(size)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func text(_ part: Line.Part) -> Text {
        switch part {
        case .text(let words): return Text(verbatim: words)
        case .strong(let words): return Text(verbatim: words).fontWeight(.semibold)
        case .link(let words, let id):
            var link = AttributedString(words)
            link.link = ManualPage.link(to: id)
            return Text(link)
        case .key(let command, let place):
            guard let shortcut = keys.shortcut(for: command, in: place) else {
                // Without a key there is still its name, and Settings has a place for one.
                return Text(loc("\u{201C}\(command.title)\u{201D} (no key)")).fontWeight(.medium)
            }
            return caps(shortcut)
        case .run(let commands):
            guard let ends = Line.ends(of: commands, keys) else { return Text(loc("(no keys)")) }
            return caps(ends.first) + Text(loc(" to ")) + caps(ends.last)
        case .fixed(let shortcut): return caps(shortcut)
        }
    }

    private func caps(_ shortcut: Shortcut) -> Text {
        shortcut.strokes.enumerated().reduce(Text("")) { text, stroke in
            let cap = Text(Image(nsImage: KeyArt.cap(stroke.element, size, isDark: scheme == .dark))).baselineOffset(-size * 0.3)
            return text + (stroke.offset > 0 ? Text(loc(" then ")) : Text("")) + cap
        }
    }
}

private extension View {
    /// Lines with keys in them are as far apart as all others. Before macOS 26 they are a little farther.
    @ViewBuilder func evenLines(_ size: CGFloat) -> some View {
        if #available(macOS 26, *) { lineHeight(.exact(points: size * 1.5)) } else { lineSpacing(size * 0.28) }
    }
}

/// Keys as small pictures, because only a picture can stand inside a sentence.
@MainActor
enum KeyArt {
    private struct Kind: Hashable { let stroke: KeyStroke, size: CGFloat, isDark: Bool }
    private static var made: [Kind: NSImage] = [:]

    static func cap(_ stroke: KeyStroke, _ size: CGFloat, isDark: Bool) -> NSImage {
        let kind = Kind(stroke: stroke, size: size, isDark: isDark)
        if let image = made[kind] { return image }
        let ink = isDark ? NSColor(white: 1, alpha: 0.92) : NSColor(white: 0, alpha: 0.85)
        let words = NSAttributedString(string: stroke.title, attributes: [.font: NSFont.systemFont(ofSize: size - 1.5, weight: .medium), .foregroundColor: ink])
        let room = words.size(), height = (size * 1.42).rounded()
        let image = NSImage(size: CGSize(width: max((room.width + size * 0.8).rounded(.up), height), height: height), flipped: false) { rect in
            let shape = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5)
            NSColor(white: isDark ? 1 : 0, alpha: isDark ? 0.13 : 0.06).setFill()
            shape.fill()
            NSColor(white: isDark ? 1 : 0, alpha: isDark ? 0.24 : 0.18).setStroke()
            shape.stroke()
            words.draw(at: CGPoint(x: (rect.width - room.width) / 2, y: (rect.height - room.height) / 2))
            return true
        }
        image.accessibilityDescription = stroke.words
        made[kind] = image
        return image
    }
}

/// One page of the manual: a symbol, a title and a sentence, and below it everything else.
struct ManualPage: View {
    static let size: CGFloat = 14, width: CGFloat = 560
    private static let scheme = "clickstop-help"
    static func link(to id: String) -> URL? { URL(string: "\(scheme)://\(id)") }
    /// The page that a link leads to.
    static func article(of link: URL) -> String? { link.scheme == scheme ? link.host(percentEncoded: false) : nil }

    let article: Article
    @ObservedObject var help: HelpDesk
    let changeKeys: () -> Void

    var body: some View {
        VStack(spacing: 28) {
            PageHead(symbol: article.symbol, title: article.title, text: article.summary) {
                if let step = article.step {
                    Button("Show Me", systemImage: "signpost.right") { help.showMe(step) }
                        .controlSize(.large)
                        .help(help.hasCamera ? loc("Starts the guided tour at this place") : loc("Starts the guided tour at this place, with a pretend camera"))
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(article.blocks.enumerated()), id: \.offset) { index, block in
                    BlockView(block: block, changeKeys: changeKeys)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background { if help.found?.contains(index) == true {
                                // The rows of a list are marked as one.
                                let goesOn = help.found?.contains(index - 1) == true, isLast = help.found?.upperBound == index
                                UnevenRoundedRectangle(topLeadingRadius: goesOn ? 0 : 8, bottomLeadingRadius: isLast ? 8 : 0, bottomTrailingRadius: isLast ? 8 : 0, topTrailingRadius: goesOn ? 0 : 8)
                                    .fill(.tint.opacity(0.14)).padding(.horizontal, -10).padding(.top, goesOn ? -room(above: index) : -7).padding(.bottom, isLast ? -7 : 0)
                            } }
                        .padding(.top, index == 0 ? 0 : room(above: index))
                }
            }
            .frame(maxWidth: Self.width, alignment: .leading)
            if let next {
                Divider().frame(maxWidth: Self.width)
                Button { help.go(to: .article(next.id)) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Next").font(.callout).foregroundStyle(.secondary)
                            Text(next.title).fontWeight(.medium)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.keyed(.plain))
                .frame(maxWidth: Self.width)
            }
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 40)
        .frame(maxWidth: .infinity)
        .textSelection(.enabled)
    }

    private func room(above index: Int) -> CGFloat {
        let block = article.blocks[index], before = article.blocks[index - 1]
        if case .heading = block { return 28 }
        if case .heading = before { return 12 }
        if block.follows(before) { if case .row = block { return 14 } else { return 8 } }
        return 16
    }

    private var next: Article? {
        let all = Handbook.articles
        return all.firstIndex { $0.id == article.id }.flatMap { all.indices.contains($0 + 1) ? all[$0 + 1] : nil }
    }
}

/// How every page of the help begins, as the one that helps to connect a camera.
struct PageHead<Extra: View>: View {
    let symbol: String
    let title: String
    let text: String
    @ViewBuilder let extra: Extra

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 40)).foregroundStyle(.secondary).frame(height: 46).accessibilityHidden(true)
            Text(title).font(.title2.bold()).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
            Text(text).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 420).fixedSize(horizontal: false, vertical: true)
            extra.padding(.top, 4)
        }
    }
}

private struct BlockView: View {
    let block: Block
    let changeKeys: () -> Void
    @Environment(\.keys) private var keys

    var body: some View {
        switch block {
        case .heading(let title): Text(title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
        case .text(let line): ManualLine(line)
        case .bullet(let line): item(Text("\u{2022}").foregroundStyle(.secondary), line)
        case .step(let number, let line): item(Text("\(number)").fontWeight(.semibold).monospacedDigit().foregroundStyle(.tint), line)
        case .row(let symbol, let title, let line):
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: symbol).font(.system(size: 15)).foregroundStyle(.tint).frame(width: 24).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    ManualLine(title).fontWeight(.medium)
                    ManualLine(line, size: 13).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
        case .tip(let line):
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: "lightbulb").font(.system(size: 14)).foregroundStyle(.secondary).frame(width: 20).accessibilityLabel("Tip")
                ManualLine(line, size: 13)
            }
            .padding(.horizontal, 12).padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
        case .keys(let commands):
            VStack(alignment: .trailing, spacing: 8) {
                KeyTable(commands: commands)
                Button("Change Shortcuts\u{2026}", action: changeKeys).buttonStyle(.keyed(.link)).font(.callout)
            }
        case .script(let script):
            VStack(alignment: .trailing, spacing: 8) {
                Text(script).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                    .padding(.horizontal, 12).padding(.vertical, 11)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(script, forType: .string)
                }
                .buttonStyle(.keyed(.link)).font(.callout).accessibilityLabel("Copy the script")
            }
        }
    }

    private func item(_ sign: Text, _ line: Line) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            sign.font(.system(size: ManualPage.size)).frame(width: 24)
            ManualLine(line)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Commands and the keys that they have now.
struct KeyTable: View {
    let commands: [KeyCommand]
    @Environment(\.keys) private var keys

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(commands.enumerated()), id: \.element) { index, command in
                if index > 0 { Divider().padding(.leading, 12) }
                HStack(spacing: 10) {
                    Text(command.title)
                    Spacer(minLength: 16)
                    let all = keys.shortcuts(for: command)
                    if all.isEmpty { Text("No key").foregroundStyle(.tertiary) }
                    ForEach(Array(all.enumerated()), id: \.offset) { offset, shortcut in
                        if offset > 0 { Text("or").font(.callout).foregroundStyle(.secondary) }
                        KeyCaps(shortcut: shortcut)
                    }
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 34)
                .accessibilityElement(children: .combine)
            }
        }
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary) }
    }
}
