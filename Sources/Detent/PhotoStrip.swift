import AppKit
import SwiftUI

/// The photos of the shoot, newest first, beside the buttons for marking them.
struct PhotoStrip: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var settings: ScreenSettings
    @ObservedObject var marks: MarkBook
    let isVertical: Bool
    let size: CGFloat

    var body: some View {
        let arrangement = isVertical ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        arrangement {
            MarkSwitches(model: model, settings: settings, isRow: isVertical).frame(width: isVertical ? nil : 104)
            strip
        }
    }

    private var strip: some View {
        ScrollViewReader { scroller in
            ScrollView(isVertical ? .vertical : .horizontal, showsIndicators: false) {
                if isVertical {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: min(size, 140)), spacing: 10)], spacing: 10) { photos }
                } else {
                    LazyHStack(spacing: 10) { photos }
                }
            }
            .onChange(of: model.reviewed?.id) { _, id in
                if let id { withAnimation(.easeOut(duration: 0.15)) { scroller.scrollTo(id) } }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            if model.photos.isEmpty {
                Text("Your photos appear here")
                    .font(Theme.text(13))
                    .foregroundStyle(Theme.faint)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private var photos: some View {
        ForEach(model.photos) { photo in
            Button { model.review(photo) } label: {
                VStack(alignment: .leading, spacing: 5) {
                    ZStack {
                        Theme.panel
                        if let preview = photo.preview {
                            Image(decorative: preview, scale: 1).resizable().scaledToFit()
                                .opacity(marks[photo].flag == .reject ? 0.35 : 1)
                        }
                    }
                    .aspectRatio(1.5, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.notch))
                    .overlay(alignment: .bottomLeading) { MarkBadge(marks: marks[photo]).padding(5) }
                    .overlay {
                        if model.reviewed?.id == photo.id {
                            RoundedRectangle(cornerRadius: Theme.notch).strokeBorder(Theme.ink, lineWidth: 3)
                        }
                    }
                    Text(photo.name).font(Theme.text(13)).foregroundStyle(Theme.soft).lineLimit(1).truncationMode(.head)
                        .frame(height: 18)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .id(photo.id)
            .task { await model.loadPreview(of: photo) }
            .onDisappear { model.dropPreview(of: photo) }
            .contextMenu {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(photo.files) }
            }
        }
    }
}
