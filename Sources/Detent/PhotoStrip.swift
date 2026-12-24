import AppKit
import Library
import SwiftUI

/// The photos of the shoot, newest first, beside the buttons for marking them.
struct PhotoStrip: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var desk: PhotoDesk
    @ObservedObject var settings: ScreenSettings
    @ObservedObject var marks: MarkBook
    let isVertical: Bool
    let size: CGFloat

    var body: some View {
        let arrangement = isVertical ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        arrangement {
            if !settings.choices.markSets(in: .shooting).isEmpty {
                MarkSwitches(desk: desk, settings: settings, place: .shooting, isRow: isVertical).frame(width: isVertical ? nil : 104)
            }
            Group {
                if isVertical { column } else { Filmstrip(desk: desk, marks: marks, settings: settings, place: .shooting, height: size) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                if desk.items.isEmpty {
                    Text("Your photos appear here")
                        .font(Theme.text(13))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
        }
    }

    private var column: some View {
        ScrollViewReader { scroller in
            ScrollView(showsIndicators: false) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: min(size, 140)), spacing: 10)], spacing: 10) {
                    ForEach(desk.items) { item in
                        VStack(alignment: .leading, spacing: 5) {
                            StripThumb(desk: desk, marks: marks, item: item).aspectRatio(1.5, contentMode: .fit)
                            Text(item.name).font(Theme.text(12)).foregroundStyle(Theme.soft).lineLimit(1).truncationMode(.head).frame(height: 18)
                        }
                        .modifier(StripTouch(desk: desk, settings: settings, item: item, place: .shooting))
                    }
                }
            }
            .onChange(of: desk.current?.id) { _, id in
                if let id { withAnimation(.easeOut(duration: 0.15)) { scroller.scrollTo(id) } }
            }
        }
    }
}

/// Photos in a row, with those of one moment on a common ground.
struct Filmstrip: View {
    @ObservedObject var desk: PhotoDesk
    @ObservedObject var marks: MarkBook
    @ObservedObject var settings: ScreenSettings
    let place: MarkLook.Place
    let height: CGFloat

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
            }
            .onChange(of: desk.current?.id) { old, id in
                guard let id else { return }
                // A key that is held down must not wait for an animation.
                let isNear = old.flatMap(desk.place(of:)).flatMap { from in desk.currentPlace.map { abs($0 - from) < 12 } } ?? false
                if isNear { withAnimation(.easeOut(duration: 0.12)) { scroller.scrollTo(id, anchor: .center) } } else { scroller.scrollTo(id, anchor: .center) }
            }
            .onAppear { if let id = desk.current?.id { scroller.scrollTo(id, anchor: .center) } }
        }
    }

    private func cell(_ index: Int, _ item: CullItem, _ thumb: CGFloat) -> some View {
        let group = desk.groups.group(of: index) ?? index..<index + 1
        let (isFirst, isLast, isGroup) = (index == group.lowerBound, index == group.upperBound - 1, group.count > 1)
        return VStack(alignment: .leading, spacing: 0) {
            StripThumb(desk: desk, marks: marks, item: item)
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
                    Text(isGroup ? "Group \((desk.groups.number(of: index) ?? 0) + 1), \(group.count) photos" : item.name)
                        .font(Theme.text(11)).foregroundStyle(Theme.soft).lineLimit(1).fixedSize(horizontal: isGroup, vertical: true)
                        .padding(.leading, 6)
                }
            }
        }
        .padding(.trailing, isLast ? 4 : 0)
    }
}

/// One photo in a strip, with its marks.
struct StripThumb: View {
    @ObservedObject var desk: PhotoDesk
    @ObservedObject var marks: MarkBook
    let item: CullItem

    var body: some View {
        let marks = marks[item.id], isCurrent = desk.current?.id == item.id, isCompared = desk.compared.contains { $0.id == item.id }
        ZStack {
            Theme.panel
            PhotoThumb(item: item, loader: desk.loader).opacity(marks.flag == .reject ? 0.38 : 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.control))
        .overlay(alignment: .bottomLeading) { MarkBadge(marks: marks).padding(5) }
        .overlay(alignment: .topTrailing) {
            if desk.suggestedBest(of: item.id) == item.id {
                Text("Best").font(.system(size: 11, weight: .semibold)).padding(.horizontal, 7).frame(height: 20)
                    .background(.regularMaterial, in: Capsule()).padding(5)
            } else if !desk.remarks(on: item.id).isEmpty {
                Image(systemName: "eye.trianglebadge.exclamationmark").font(.system(size: 11, weight: .semibold)).padding(.horizontal, 6).frame(height: 20)
                    .background(.regularMaterial, in: Capsule()).padding(5)
                    .help(desk.remarks(on: item.id).map(\.rawValue).joined(separator: ", "))
            }
        }
        .overlay {
            if isCurrent || isCompared {
                RoundedRectangle(cornerRadius: Theme.control).strokeBorder(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(Theme.soft), lineWidth: 3)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(([item.name, marks.spoken] + desk.remarks(on: item.id).map(\.rawValue)).filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
    }
}

/// Clicks and the menu of a photo in a strip.
private struct StripTouch: ViewModifier {
    let desk: PhotoDesk
    @ObservedObject var settings: ScreenSettings
    let item: CullItem
    let place: MarkLook.Place

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onTapGesture {
                if NSEvent.modifierFlags.contains(.command) { desk.toggleCompared(item.id) } else { desk.show(item.id) }
            }
            .accessibilityAction { desk.show(item.id) }
            .contextMenu {
                Button("Open", systemImage: "photo") { desk.show(item.id) }
                Button("Compare", systemImage: "rectangle.split.2x1") { desk.toggleCompared(item.id) }
                Divider()
                ForEach(settings.choices.markSets(in: place), id: \.index) { index, set in
                    Button("Mark with \(set.name)", systemImage: set.symbol) {
                        desk.show(item.id)
                        if desk.markSet != index { desk.toggleMarking(index) }
                    }
                }
                Divider()
                Button("Show in Finder", systemImage: "finder") { NSWorkspace.shared.activateFileViewerSelecting(item.record.files) }
            }
    }
}

/// A small picture that is made when it comes into view.
struct PhotoThumb: View {
    let item: CullItem
    let loader: PhotoLoader

    @ViewState private var picture: CGImage?

    var body: some View {
        ZStack {
            if let picture = picture ?? loader.ready(item.id, .thumbnail) {
                Image(decorative: picture, scale: 1).resizable().scaledToFit()
            } else {
                Color.clear
            }
        }
        .task(id: item.record.size) {
            guard picture == nil else { return }
            if loader.ready(item.id, .thumbnail) == nil {
                // Photos that only fly past while scrolling are not opened.
                try? await Task.sleep(for: .milliseconds(40))
                guard !Task.isCancelled else { return }
            }
            picture = await loader.load(item, .thumbnail)
        }
    }
}
