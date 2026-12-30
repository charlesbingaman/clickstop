import Assist
import Library
import SwiftUI
import Words

/// What the Mac may look at by itself, and what it has learned.
struct SuggestionsPane: View {
    let model: ShootingModel
    let library: LibraryModel

    var body: some View {
        Form {
            TasteSection(model: model, library: library, taste: library.taste)
            DescriptionSection(describer: library.describer)
        }
        .formStyle(.grouped)
    }
}

private struct TasteSection: View {
    let model: ShootingModel
    let library: LibraryModel
    @ObservedObject var taste: TasteKeeper
    @ViewState private var isForgetting = false

    var body: some View {
        let learned = taste.taste
        Section {
            Toggle("Suggest photos by what I picked before", isOn: $taste.isOn)
            if learned.groups > 0 {
                LabeledContent("Learned from", value: learned.groups == 1 ? loc("1 group") : loc("\(learned.groups.formatted()) groups"))
            }
            if let hits = learned.hits, let usual = learned.usualHits, let guess = learned.guessHits {
                LabeledContent {
                    Text(hits.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit()
                } label: {
                    Text("Suggests your pick first")
                    Text(loc("The usual rules do so in \(usual.formatted(.percent.precision(.fractionLength(0)))), a blind guess in \(guess.formatted(.percent.precision(.fractionLength(0))))"))
                }
            }
            if !learned.habits.isEmpty {
                LabeledContent("You tend to pick") { Text(learned.habits.joined(separator: ", ")).multilineTextAlignment(.trailing) }
            }
            HStack {
                if let progress = taste.progress {
                    ProgressView(value: Double(progress.done), total: Double(max(progress.all, 1)))
                    Text(loc("\(progress.done) of \(progress.all)")).monospacedDigit().foregroundStyle(.secondary)
                    Button("Stop", action: taste.stopStudying)
                } else {
                    Button("Learn from Past Shoots", action: library.studyPastShoots)
                    Spacer()
                    Button("Forget…", role: .destructive) { isForgetting = true }.disabled(learned.groups == 0)
                }
            }
        } header: {
            Text("Your Taste")
        } footer: {
            Text(state).formFooter()
        }
        .confirmationDialog("Forget what was learned?", isPresented: $isForgetting) {
            Button("Forget", role: .destructive, action: taste.forget)
        } message: {
            Text("Your photos and marks stay as they are. Clickstop starts learning again with the next photos you mark.")
        }
    }

    private var state: String {
        let learned = taste.taste
        guard taste.isOn else { return loc("Sharp photos with open eyes are suggested. Nothing is ever marked for you.") }
        if learned.groups < Taste.fewest {
            return loc("Clickstop learns when you mark one photo of a group better than another. After \(Taste.fewest) groups it begins to suggest by it. Nothing is ever marked for you.")
        }
        return learned.isBetter ? loc("Suggestions follow your taste. Nothing is ever marked for you.") : loc("Your taste does not beat the usual rules yet, so sharp photos with open eyes are suggested.")
    }
}

private struct DescriptionSection: View {
    @ObservedObject var describer: Describer

    var body: some View {
        Section {
            Toggle("Describe photos", isOn: $describer.choices.isOn)
            if describer.choices.isOn, describer.left > 0 {
                LabeledContent(describer.left == 1 ? loc("1 photo left") : loc("\(describer.left.formatted()) photos left")) {
                    switch describer.state {
                    case .working: ProgressView().controlSize(.small)
                    case .waiting(let reason): Text(reason)
                    case .resting: EmptyView()
                    }
                }
            }
        } header: {
            Text("Search and Captions")
        } footer: {
            Text(PhotoTeller.writesCaptions
                ? loc("Lets you search for what is in a photo, such as \u{201C}red dress, laughing\u{201D}, and writes captions and keywords. It happens on this Mac, only on the power adapter and not while you shoot.")
                : loc("Lets you search for what is in a photo. Whole captions need macOS 27 with Apple Intelligence turned on. Until then photos get keywords.")).formFooter()
        }
    }
}

struct SendsWords: View {
    @ObservedObject var describer: Describer

    var body: some View {
        Toggle(isOn: $describer.choices.sends) {
            Text("Send captions and keywords")
            Text("Written by this Mac. A caption that is already in Lightroom stays.")
        }
    }
}
