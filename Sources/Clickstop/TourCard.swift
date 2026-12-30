import Manual
import Shortcuts
import SwiftUI
import Words

/// What the tour says: one thing to do at a time.
struct TourCard: View {
    static let width: CGFloat = 330, corner: CGFloat = 18

    @ObservedObject var tour: TourGuide
    @ObservedObject var settings: ScreenSettings
    /// Called when someone has dragged the card.
    let moved: () -> Void
    @Environment(\.accessibilityReduceMotion) private var isCalm

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let chapter = tour.chapter {
                heading(chapter)
                if tour.stage == .end { end(of: chapter) } else if let step = tour.step { page(step) }
            }
        }
        .padding(16)
        .frame(width: Self.width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background(CardHandle(moved: moved))
        .environment(\.keys, settings.keys)
        // It never becomes the active window, and must not look as if it could not be used.
        .environment(\.controlActiveState, .key)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Guided Tour")
    }

    private func heading(_ chapter: TourChapter) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Label(chapter.title, systemImage: chapter.symbol).fontWeight(.medium)
                Spacer()
                if tour.stage != .end { Text(loc("\(tour.index + 1) of \(chapter.steps.count)")).monospacedDigit() }
                Button(action: tour.end) {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).frame(width: 22, height: 22).background(.quaternary, in: Circle()).contentShape(Circle())
                }
                .buttonStyle(.keyed(.plain))
                .help("End the tour. You can start it again from the Help menu.")
                .accessibilityLabel("End the Tour")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            HStack(spacing: 3) {
                ForEach(chapter.steps.indices, id: \.self) { index in
                    Capsule().fill(index < reached ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary)).frame(height: 3)
                }
            }
            .animation(isCalm ? nil : .easeOut(duration: 0.3), value: reached)
            .accessibilityHidden(true)
        }
        .allowsHitTesting(true)
    }

    /// How many of the steps lie behind.
    private var reached: Int {
        switch tour.stage {
        case .end: tour.chapter?.steps.count ?? 0
        case .done: tour.index + 1
        default: tour.index
        }
    }

    // MARK: A step

    @ViewBuilder private func page(_ step: TourStep) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(step.title).font(.title3.bold()).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            ManualLine(step.text, size: 13).frame(maxWidth: .infinity, alignment: .leading)
        }
        .allowsHitTesting(false)
        state(of: step)
        HStack(spacing: 14) {
            Button("Back", action: tour.back).buttonStyle(.keyed(.plain)).foregroundStyle(.secondary).disabled(tour.index == 0).opacity(tour.index == 0 ? 0 : 1)
            Spacer()
            Button("Learn More") { tour.help?.show(.article(step.article)) }.buttonStyle(.keyed(.plain)).foregroundStyle(.secondary)
            if canGoOn(step) {
                Button("Next", action: tour.next).buttonStyle(.keyed(.borderedProminent))
            } else {
                Button("Skip", action: tour.next).buttonStyle(.keyed(.bordered))
            }
        }
    }

    /// Whether there is nothing more to do.
    private func canGoOn(_ step: TourStep) -> Bool {
        switch tour.stage {
        case .open: step.goal == nil
        case .waiting: false
        case .already, .done, .end: true
        }
    }

    @ViewBuilder private func state(of step: TourStep) -> some View {
        switch tour.stage {
        case .done:
            Label("Done", systemImage: "checkmark.circle.fill").foregroundStyle(.green).fontWeight(.medium).transition(.opacity).allowsHitTesting(false)
        case .already:
            Label("It is like this already.", systemImage: "checkmark.circle").foregroundStyle(.secondary).allowsHitTesting(false)
        case .waiting(let fact):
            missing(fact)
        case .open:
            if tour.isInMoreMenu {
                Label("In a window this narrow, the button is in the \u{00BB} menu at the right end of the toolbar.", systemImage: "arrow.up.right")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).allowsHitTesting(false)
            }
        case .end:
            EmptyView()
        }
    }

    /// What has to be there first, and the way to it.
    private func missing(_ fact: TourState.Fact) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            switch fact {
            case .connected:
                note(loc("This needs a camera. Connect yours, or practice with a pretend one in a window of its own."))
                Button("Open the Practice Window") {
                    let step = tour.step?.id
                    tour.end()
                    tour.help?.startPractice(at: step)
                }
            case .photos where tour.isPractice:
                note(tour.isFilling ? loc("Taking a few photos") : loc("There are no photos yet."))
                Button("Take 5 Practice Photos", action: tour.takePhotos).disabled(tour.isFilling)
            case .photos: note(loc("Take a photo first, with {takePhoto}."))
            case .shoot: note(loc("Name a shoot first, with {newShoot}."))
            case .focusBar: note(loc("Open the focus controls first, with {focusControls}."))
            case .pictureOverlay: note(loc("Lay the last photo over the live view first, with {pictureOverlay}."))
            default: note(loc("Go one step back first."))
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
    }

    private func note(_ words: String) -> some View { ManualLine(Line(words), size: 12).foregroundStyle(.secondary) }

    // MARK: The end of a chapter

    @ViewBuilder private func end(of chapter: TourChapter) -> some View {
        let next = tour.following
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 26)).foregroundStyle(.green)
            VStack(alignment: .leading, spacing: 6) {
                Text(next == nil ? loc("That was the whole tour") : loc("That\u{2019}s it for this part")).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                if let next {
                    Text(loc("Next: **\(next.title)**. \(next.summary)")).fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Start it again whenever you like, from the Help menu.").fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .allowsHitTesting(false)
        HStack(spacing: 10) {
            Button("Back", action: tour.back).buttonStyle(.keyed(.plain)).foregroundStyle(.secondary)
            Spacer()
            if Storage.isPractice {
                Button("Quit Practice") { NSApp.terminate(nil) }.buttonStyle(.keyed(.bordered))
            } else if next != nil {
                Button("Stop Here", action: tour.end).buttonStyle(.keyed(.bordered))
            }
            if next != nil {
                Button("Continue", action: tour.next).buttonStyle(.keyed(.borderedProminent))
            } else if !Storage.isPractice {
                Button("Done", action: tour.end).buttonStyle(.keyed(.borderedProminent))
            }
        }
    }
}
