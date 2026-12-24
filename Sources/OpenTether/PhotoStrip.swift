import AppKit
import SwiftUI

/// The photos taken since the camera was connected, newest first.
struct PhotoStrip: View {
    @ObservedObject var model: ShootingModel
    let isVertical: Bool
    let size: CGFloat

    var body: some View {
        ScrollView(isVertical ? .vertical : .horizontal, showsIndicators: false) {
            if isVertical {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: min(size, 140)), spacing: 10)], spacing: 10) { photos }
            } else {
                LazyHStack(spacing: 10) { photos }
            }
        }
        .overlay {
            if model.photos.isEmpty {
                Text("Your photos appear here")
                    .font(.system(size: 13))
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
                        }
                    }
                    .aspectRatio(1.5, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay {
                        if model.reviewed?.id == photo.id {
                            RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.ink, lineWidth: 3)
                        }
                    }
                    Text(photo.name).font(.system(size: 13)).foregroundStyle(Theme.soft).lineLimit(1).truncationMode(.head)
                        .frame(height: 18)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(photo.files) }
            }
        }
    }
}
