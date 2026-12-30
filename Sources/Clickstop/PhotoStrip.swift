import AppKit
import Combine
import Library
import LiveTools
import Shoots
import Shortcuts
import SwiftUI
import Words

/// The small photos beside a large picture, in a row below it or in a column at its side, with the buttons for marking them.
struct PhotoStrip: View {
    let desk: PhotoDesk
    @ObservedObject var settings: ScreenSettings
    let place: MarkLook.Place
    let layout: PanelLayout
    /// With other photos this is another view. Without it the row would never hear of them.
    private let version: Int

    init(desk: PhotoDesk, settings: ScreenSettings, place: MarkLook.Place, layout: PanelLayout) {
        (self.desk, self.settings, self.place, self.layout) = (desk, settings, place, layout)
        version = desk.version
    }

    var body: some View {
        let isVertical = layout.photos != .bottom, size = settings.choices.sizes.size(.photos, in: layout)
        let arrangement = isVertical ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        arrangement {
            if !settings.choices.markSets(in: place).isEmpty {
                MarkSwitches(desk: desk, settings: settings, place: place, height: isVertical ? nil : size)
            }
            Group {
                if isVertical {
                    FilmColumn(desk: desk, settings: settings, place: place, width: size).equatable()
                } else {
                    Filmstrip(desk: desk, settings: settings, place: place, height: size).equatable()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Photos in a column, or in several if it is wide.
private struct FilmColumn: View, Equatable {
    /// Not watched as a whole, for the same reason as in the row.
    let desk: PhotoDesk
    let settings: ScreenSettings
    let place: MarkLook.Place
    let width: CGFloat
    private let version: Int

    init(desk: PhotoDesk, settings: ScreenSettings, place: MarkLook.Place, width: CGFloat) {
        (self.desk, self.settings, self.place, self.width) = (desk, settings, place, width)
        version = desk.version
    }

    nonisolated static func == (a: FilmColumn, b: FilmColumn) -> Bool { a.desk === b.desk && a.version == b.version && a.width == b.width }

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView(showsIndicators: false) {
                let columns = max(Int((width + 10) / (min(width, 140) + 10)), 1)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0, alignment: .top), count: columns), spacing: 0) {
                    ForEach(Array(desk.items.enumerated()), id: \.element.id) { index, item in
                        cell(index, item, columns)
                            .modifier(StripTouch(desk: desk, settings: settings, item: item, place: place))
                    }
                }
                .markingZones(desk, settings, above: nil)
            }
            .onReceive(desk.$current.map(\.?.id).removeDuplicates()) { id in if let id { scroller.scrollTo(id, anchor: .center) } }
            .onAppear { if let id = desk.current?.id { scroller.scrollTo(id, anchor: .center) } }
        }
    }

    /// Photos of one moment lie on a common ground, as they do in the row, also where it goes on in the next line.
    private func cell(_ index: Int, _ item: CullItem, _ columns: Int) -> some View {
        let group = desk.groups.group(of: index) ?? index..<index + 1
        let isGroup = group.count > 1, ground = GroupGround(index, in: group, columns)
        return VStack(alignment: .leading, spacing: 4) {
            StripThumb(desk: desk, item: item, isShaped: true)
            if index == group.lowerBound {
                StripCaption(desk: desk, settings: settings, item: item,
                             name: isGroup ? loc("Group \((desk.groups.number(of: index) ?? 0) + 1), \(group.count) photos") : item.name, isNewest: index == 0 && place == .shooting)
                    .font(Theme.text(12)).frame(height: 18)
            } else if columns > 1 {
                // Beside a photo with a caption, the ground is as high as there.
                Color.clear.frame(height: 18)
            }
        }
        .padding(4)
        .background {
            if isGroup {
                ground.shape.fill(Theme.raised)
                    .padding(.leading, ground.gaps.leading).padding(.trailing, ground.gaps.trailing)
            }
        }
        .background(alignment: .bottom) {
            if let bridge = ground.bridge {
                // A little under both pieces, so that no line shows between them.
                Rectangle().fill(Theme.raised).frame(height: GroupGround.space + 2)
                    .padding(.leading, bridge.leading).padding(.trailing, bridge.trailing)
                    .offset(y: GroupGround.space + 1)
            }
        }
        .padding(.bottom, ground.below ? 0 : GroupGround.space)
    }
}

/// The piece of a group's ground under one photo in the column. Together the pieces are one shape, whatever lines the group takes up.
struct GroupGround {
    /// Whether the group goes on there.
    let left: Bool, right: Bool, above: Bool, below: Bool
    /// To another group in the same line.
    let gaps: (leading: CGFloat, trailing: CGFloat)
    /// Over the space that others in its line leave below them, down to the next piece: the gaps beside it. Nil if there is none.
    let bridge: (leading: CGFloat, trailing: CGFloat)?

    /// Below a group.
    static let space: CGFloat = 6

    init(_ index: Int, in group: Range<Int>, _ columns: Int) {
        let column = index % columns, line = index - column
        left = column > 0 && group.contains(index - 1)
        right = column < columns - 1 && group.contains(index + 1)
        above = group.contains(index - columns)
        below = group.contains(index + columns)
        /// Beside this piece, or beside two that lie below each other.
        func gaps(_ goesLeft: Bool, _ goesRight: Bool) -> (leading: CGFloat, trailing: CGFloat) {
            (column > 0 && !goesLeft ? 2 : 0, column < columns - 1 && !goesRight ? 2 : 0)
        }
        self.gaps = gaps(left, right)
        let hasSpace = group.lowerBound > line || group.upperBound < line + 2 * columns
        bridge = below && hasSpace ? gaps(left && group.contains(index + columns - 1), right && group.contains(index + columns + 1)) : nil
    }

    /// Round only where the group ends on both sides of a corner.
    var shape: UnevenRoundedRectangle {
        func corner(_ goesOn: Bool) -> CGFloat { goesOn ? 0 : 10 }
        return UnevenRoundedRectangle(topLeadingRadius: corner(left || above), bottomLeadingRadius: corner(left || below),
                                      bottomTrailingRadius: corner(right || below), topTrailingRadius: corner(right || above))
    }
}

/// Photos in a row, with those of one moment on a common ground.
struct Filmstrip: View, Equatable {
    /// Not watched as a whole: going to the next photo must not lay out the row again. The photos in view watch it themselves.
    let desk: PhotoDesk
    let settings: ScreenSettings
    let place: MarkLook.Place
    let height: CGFloat
    private let version: Int

    init(desk: PhotoDesk, settings: ScreenSettings, place: MarkLook.Place, height: CGFloat) {
        (self.desk, self.settings, self.place, self.height) = (desk, settings, place, height)
        version = desk.version
    }

    nonisolated static func == (a: Filmstrip, b: Filmstrip) -> Bool { a.desk === b.desk && a.version == b.version && a.height == b.height }

    private static let label: CGFloat = 18

    var body: some View {
        let thumb = max(40, height - Self.label - 12)
        ScrollViewReader { scroller in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 0) {
                    ForEach(Array(desk.items.enumerated()), id: \.element.id) { index, item in
                        cell(index, item, thumb)
                            .modifier(StripTouch(desk: desk, settings: settings, item: item, place: place))
                    }
                }
                // With only one photo there is still room for its marking buttons.
                .frame(minWidth: 320, alignment: .leading)
                .markingZones(desk, settings, above: Self.label)
            }
            // Without an animation, which a key that is held down would have to wait for.
            .onReceive(desk.$current.map(\.?.id).removeDuplicates()) { id in if let id { scroller.scrollTo(id, anchor: .center) } }
            .onAppear { if let id = desk.current?.id { scroller.scrollTo(id, anchor: .center) } }
        }
    }

    private func cell(_ index: Int, _ item: CullItem, _ thumb: CGFloat) -> some View {
        let group = desk.groups.group(of: index) ?? index..<index + 1
        let (isFirst, isLast, isGroup) = (index == group.lowerBound, index == group.upperBound - 1, group.count > 1)
        return VStack(alignment: .leading, spacing: 0) {
            StripThumb(desk: desk, item: item)
                .frame(width: thumb * 1.5, height: thumb)
                .padding(.vertical, 6)
                .padding(.leading, isFirst ? 6 : 3)
                .padding(.trailing, isLast ? 6 : 3)
                .background {
                    if isGroup {
                        UnevenRoundedRectangle(topLeadingRadius: isFirst ? 10 : 0, bottomLeadingRadius: isFirst ? 10 : 0,
                                               bottomTrailingRadius: isLast ? 10 : 0, topTrailingRadius: isLast ? 10 : 0)
                            .fill(Theme.raised)
                    }
                }
            Color.clear.frame(height: Self.label).overlay(alignment: .leading) {
                if isFirst {
                    StripCaption(desk: desk, settings: settings, item: item,
                                 name: isGroup ? loc("Group \((desk.groups.number(of: index) ?? 0) + 1), \(group.count) photos") : item.name,
                                 isNewest: index == 0 && place == .shooting, room: isGroup ? CGFloat(group.count) * (thumb * 1.5 + 6) - 12 : nil)
                        .font(Theme.text(11)).padding(.leading, 6)
                }
            }
        }
        .padding(.trailing, isLast ? 4 : 0)
    }
}

/// Below a photo: its name, or in its place what to look at. Nothing moves when that comes or goes.
private struct StripCaption: View {
    let desk: PhotoDesk
    let settings: ScreenSettings
    let item: CullItem
    let name: String
    let isNewest: Bool
    /// The width of a group, which has one caption for all its photos.
    let room: CGFloat?

    @ViewState private var alert: String?

    init(desk: PhotoDesk, settings: ScreenSettings, item: CullItem, name: String, isNewest: Bool, room: CGFloat? = nil) {
        (self.desk, self.settings, self.item, self.name, self.isNewest, self.room) = (desk, settings, item, name, isNewest, room)
        _alert = ViewState(initialValue: desk.alerts[item.id])
    }

    var body: some View {
        HStack(spacing: 6) {
            if let alert {
                // The key first, as the words can fill all the room there is.
                if isNewest { NewestKey(desk: desk, settings: settings) }
                Text(alert).foregroundStyle(Theme.alert).truncationMode(.tail)
            } else {
                Text(name).foregroundStyle(Theme.soft).truncationMode(.head).fixedSize(horizontal: room != nil, vertical: true)
                if isNewest { NewestKey(desk: desk, settings: settings) }
            }
        }
        .lineLimit(1)
        .frame(width: alert == nil ? nil : room, alignment: .leading)
        .onReceive(desk.touched.filter { [id = item.id] in $0?.contains(id) ?? true }) { _ in
            if alert != desk.alerts[item.id] { alert = desk.alerts[item.id] }
        }
    }
}

/// Under the newest photo while the live view is on: the key that opens it. The button that leads back shows the same one.
private struct NewestKey: View {
    @ObservedObject var desk: PhotoDesk
    @ObservedObject var settings: ScreenSettings

    var body: some View {
        if desk.current == nil, let shortcut = settings.keys.switchKey(isBack: false) {
            KeyCaps(shortcut: shortcut).help(loc("Open the newest photo (\(shortcut.title))"))
        }
    }
}

/// One photo in a strip, with its marks. It draws anew only when something about this photo changes.
struct StripThumb: View {
    let desk: PhotoDesk
    let item: CullItem
    /// Whether it is as high as the photo needs, and not as high as it is told.
    let isShaped: Bool

    @ViewState private var look: PhotoDesk.Look

    init(desk: PhotoDesk, item: CullItem, isShaped: Bool = false) {
        (self.desk, self.item, self.isShaped) = (desk, item, isShaped)
        _look = ViewState(initialValue: desk.look(of: item.id))
    }

    var body: some View {
        ZStack {
            Theme.panel
            PhotoThumb(item: item, loader: desk.loader, turn: look.turn, adjustment: look.adjustment).opacity(look.marks.flag == .reject ? 0.38 : 1)
        }
        .modifier(Shaped(shape: isShaped ? item.record.shape(turned: look.turn, crop: look.adjustment.crop) : nil))
        .clipShape(RoundedRectangle(cornerRadius: Theme.control))
        .overlay(alignment: .bottomLeading) { MarkBadge(marks: look.marks, isDrawnOn: look.isDrawnOn).padding(5) }
        .overlay(alignment: .topTrailing) {
            if look.alert != nil {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.alert)
                    .padding(.horizontal, 6).frame(height: 20)
                    .captionGround(in: Capsule()).padding(5)
            } else if look.isBest {
                Text("Best").font(.system(size: 11, weight: .semibold)).padding(.horizontal, 7).frame(height: 20)
                    .captionGround(in: Capsule()).padding(5)
            } else if let remark = look.remarks.first {
                Image(systemName: remark.symbol).font(.system(size: 11, weight: .semibold)).padding(.horizontal, 6).frame(height: 20)
                    .captionGround(in: Capsule()).padding(5)
                    .help(look.remarks.map { loc(key: $0.rawValue) }.joined(separator: ", "))
            }
        }
        .overlay {
            if look.isCurrent || look.isCompared {
                RoundedRectangle(cornerRadius: Theme.control).strokeBorder(look.isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(Theme.soft), lineWidth: 3)
            }
        }
        .anchorPreference(key: CurrentPhotoFrame.self, value: .bounds) { [isCurrent = look.isCurrent] in isCurrent ? $0 : nil }
        .accessibilityElement()
        .accessibilityLabel(([item.name, look.alert ?? "", look.marks.spoken, look.isBest ? loc("Suggested best") : ""] + look.remarks.map { loc(key: $0.rawValue) }).filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityAddTraits(look.isCurrent ? [.isButton, .isSelected] : .isButton)
        .onAppear(perform: update)
        .onReceive(desk.touched.merge(with: desk.marks.changed.map(Optional.some)).filter { [id = item.id] in $0?.contains(id) ?? true }) { _ in update() }
    }

    private func update() {
        let new = desk.look(of: item.id)
        if new != look { look = new }
    }
}

private struct Shaped: ViewModifier {
    let shape: CGSize?

    func body(content: Content) -> some View {
        // Without a shape, this modifier would not leave the size alone.
        if let shape { content.aspectRatio(shape, contentMode: .fit) } else { content }
    }
}

/// Clicks, dragging and the menu of a photo in a strip.
private struct StripTouch: ViewModifier {
    let desk: PhotoDesk
    @ObservedObject var settings: ScreenSettings
    let item: CullItem
    let place: MarkLook.Place

    func body(content: Content) -> some View {
        content
            .overlay {
                PhotoHandle(files: { item.record.files }, picture: { desk.loader.thumbnail(item.id, desk.marks.adjustment(of: item.id)) }) { keys, _ in
                    if keys.contains(.command) { desk.toggleCompared(item.id) } else { desk.show(item.id) }
                } menu: {
                    Button("Open", systemImage: "photo") { desk.show(item.id) }
                    Button("Compare", systemImage: "rectangle.split.2x1") { desk.toggleCompared(item.id) }
                    Divider()
                    ForEach(settings.choices.markSets(in: place), id: \.index) { index, set in
                        Button(loc("Mark with \(set.name)"), systemImage: set.symbol) {
                            desk.show(item.id)
                            if desk.markSet != index { desk.toggleMarking(index) }
                        }
                    }
                    Divider()
                    if !desk.isOnCard { Button("Export…", systemImage: "square.and.arrow.up") { desk.export([item]) } }
                    OpenWithMenu(records: [item.record])
                    Button("Show in Finder", systemImage: "finder") { NSWorkspace.shared.activateFileViewerSelecting(item.record.files) }
                }
            }
            .accessibilityAction { desk.show(item.id) }
    }
}

/// A small picture that is made when it comes into view.
struct PhotoThumb: View {
    let item: CullItem
    let loader: PhotoLoader
    var turn = LiveTurn.none
    var adjustment = PhotoAdjustment()

    @ViewState private var picture: CGImage?

    var body: some View {
        ZStack {
            if let picture = adjustment.isEmpty ? picture ?? loader.thumbnail(item.id) : loader.thumbnail(item.id, adjustment) ?? picture {
                Image(decorative: picture, scale: 1, orientation: turn.orientation).resizable().scaledToFit()
            } else {
                Color.clear
            }
        }
        .task(id: item.record.size) {
            guard picture == nil else { return }
            if loader.thumbnail(item.id) == nil {
                // Photos that only fly past while scrolling are not opened.
                try? await Task.sleep(for: .milliseconds(40))
                guard !Task.isCancelled else { return }
            }
            picture = await loader.loadThumbnail(item)
        }
    }
}
