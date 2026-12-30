import Cameras
import SwiftUI
import Words

/// Holds the plan for the next press of the shutter and carries it out.
@MainActor
final class SeriesControl: ObservableObject {
    private static let key = "series"

    @Published var plan: SeriesPlan {
        didSet { if plan != oldValue, usual == nil { keep() } }
    }
    /// What the shutter does otherwise, while a plan is there for one time only.
    private var usual: SeriesPlan?
    private var once: SeriesPlan?
    /// Nil while nothing is being shot.
    @Published private(set) var progress: SeriesProgress? {
        didSet { if (oldValue == nil) != (progress == nil) { onChange?() } }
    }
    /// Called when a series starts or ends.
    var onChange: (() -> Void)?
    /// Called right before each photo.
    var onPress: (() -> Void)?
    @Published private(set) var isStopping = false
    /// Whether the series panel is open.
    @Published var isOpen = false {
        // Closed without a start, a plan for one time is over too. Start closes the panel just before it starts.
        didSet { if oldValue, !isOpen { Task { if !isOpen, !isRunning { planAsBefore() } } } }
    }

    private var task: Task<Void, Never>?

    init() {
        plan = Storage.defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(SeriesPlan.self, from: $0) } ?? SeriesPlan()
    }

    private func keep() { if let data = try? JSONEncoder().encode(plan) { Storage.defaults.set(data, forKey: Self.key) } }

    var isRunning: Bool { progress != nil }

    /// Plans the next series and no other. It is not saved, so after a crash the shutter does what it always did.
    func planOnce(_ plan: SeriesPlan) {
        usual = usual ?? self.plan
        once = plan
        self.plan = plan
    }

    /// Whoever goes on working with a plan wants to keep it.
    func keepPlan() {
        (usual, once) = (nil, nil)
        keep()
    }

    /// Back to what the shutter did before, unless the plan was changed by hand since.
    func planAsBefore() {
        guard let before = usual else { return }
        let isUnchanged = plan == once
        (usual, once) = (nil, nil)
        if isUnchanged { plan = before } else { keep() }
    }

    /// A few words for the shutter button.
    var summary: String {
        let round = switch plan.shot {
        case .single: plan.rounds == 1 ? loc("1 photo") : ""
        case .bracket: "\(plan.bracketCount) × \(Self.stops(plan.bracketStops))"
        case .stack: loc("Stack of \(plan.stackCount)")
        case .bulb: loc("Bulb \(Self.time(plan.bulbSeconds))")
        }
        let rounds = plan.rounds == 0 ? loc("until stopped") : plan.rounds == 1 ? "" : plan.shot == .single ? loc("\(plan.rounds) photos") : loc("\(plan.rounds) times")
        let delay = plan.schedule.map { loc("at \(SeriesSchedule.name(of: $0.start))") } ?? (plan.delay > 0 && plan.rounds == 1 ? loc("in \(Self.time(plan.delay))") : "")
        return [round, rounds, delay].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    func run(on camera: any RemoteCamera, autofocus: Bool, ended: @escaping (SeriesProgress, (any Error)?) -> Void) {
        guard task == nil else { return }
        progress = SeriesProgress(total: plan.photos)
        let runner = SeriesRunner(plan, on: camera, autofocus: autofocus) { [weak self] news in
            await self?.show(news)
        }
        task = Task {
            var fault: (any Error)?
            do { try await runner.run() } catch where !(error is CancellationError) { fault = error } catch {}
            let last = progress ?? SeriesProgress()
            progress = nil
            isStopping = false
            task = nil
            planAsBefore()
            ended(last, fault)
        }
    }

    private func show(_ news: SeriesProgress) {
        guard let progress else { return }
        if news.started > progress.started { onPress?() }
        self.progress = news
    }

    /// The camera still finishes the photo it is taking and gets its settings back.
    func stop() {
        guard isRunning else { return }
        isStopping = true
        task?.cancel()
    }

    static func stops(_ stops: Double) -> String { loc("\(stops.formatted(.number.precision(.fractionLength(0...1)))) EV") }

    static func time(_ seconds: Double) -> String {
        guard seconds >= 60 else { return "\(seconds.formatted(.number.precision(.fractionLength(0...1)))) s" }
        let whole = Int(seconds.rounded())
        let hours = whole / 3600, minutes = whole / 60 % 60
        if hours > 0 { return loc("\(hours) h \(minutes) min") }
        return whole % 60 == 0 ? loc("\(minutes) min") : loc("\(minutes) min \(whole % 60) s")
    }
}

/// Everything that turns one press into several photos, with the time and card space it takes.
struct SeriesPanel: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var series: SeriesControl
    @FocusState private var hasFocus: Bool

    var body: some View {
        // Fits the smallest window: the rows scroll, while the warnings and Start stay in view.
        VStack(spacing: 0) {
            rows
            footer
        }
        .atMost(height: 640)
        .frame(width: 400)
        .monospacedDigit()
        .disabled(series.isRunning && series.isStopping)
        // Otherwise the first text field takes the keys, and Space would not take the photos that are set here.
        .focusable()
        .focusEffectDisabled()
        .focused($hasFocus)
        .onAppear { hasFocus = true }
    }

    /// Without what the camera cannot do, unless it is chosen: then the panel says why it cannot start.
    private var shots: [SeriesPlan.Shot] {
        SeriesPlan.Shot.allCases.filter { shot in
            guard model.isConnected, shot != series.plan.shot else { return true }
            let needed: CameraAbility? = switch shot {
            case .bulb: .bulb
            case .stack: .focusSteps
            case .single, .bracket: nil
            }
            return needed.map { model.camera.abilities.contains($0) } ?? true
        }
    }

    private var rows: some View {
        Form {
            Section {
                Picker("Each time", selection: $series.plan.shot) {
                    ForEach(shots, id: \.self) { Text(loc(key: $0.rawValue)).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                details
            }
            Section("Repeat") {
                Picker("How often", selection: $series.plan.rounds) {
                    Text("Once").tag(1)
                    ForEach(numbers(2, 3, 5, 10, 20, 50, 100, 200, 500, including: series.plan.rounds), id: \.self) { Text(loc("\($0) times")).tag($0) }
                    Text("Until stopped").tag(0)
                }
                if series.plan.rounds != 1 { seconds(loc("Every"), $series.plan.interval, 0.5, 1, 2, 5, 10, 15, 30, 60, 120, 300, 600) }
                if series.plan.schedule == nil { seconds(loc("Start after"), $series.plan.delay, 0, 2, 5, 10, 20, 30, 60) }
            }
            Section("Schedule") { ScheduleRows(schedule: $series.plan.schedule) }
            Section {
                if let photos = series.plan.photos { LabeledContent("Photos", value: photos.formatted()) }
                if let time = series.plan.duration(on: model.camera), time > 1 { LabeledContent("Takes about", value: SeriesControl.time(time)) }
                if let left = model.camera.photosLeft { LabeledContent("Room on the card", value: loc("\(left.formatted()) photos")) }
            }
        }
        .formStyle(.grouped)
        .scrollIndicatorsFlash(onAppear: true)
    }

    private var footer: some View {
        let problem = model.isConnected ? series.plan.problem(on: model.camera) : nil
        let warnings = model.isConnected ? [problem, series.plan.warning(on: model.camera)].compactMap { $0 } + model.seriesDoubts : []
        return VStack(alignment: .leading, spacing: 10) {
            ForEach(warnings, id: \.self) {
                Label($0, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.alert).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("Reset to One Photo") { series.plan = SeriesPlan() }.disabled(series.plan.isJustOnePhoto)
                Spacer()
                if series.isRunning {
                    Button("Stop", role: .destructive, action: series.stop)
                } else {
                    Button("Start") { series.isOpen = false; model.pressShutter() }
                        .buttonStyle(.keyed(.borderedProminent))
                        .disabled(!model.isConnected || problem != nil)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    @ViewBuilder private var details: some View {
        switch series.plan.shot {
        case .single:
            SettingPicker(model: model, setting: .drive)
        case .bracket:
            Picker("Photos", selection: $series.plan.bracketCount) { ForEach(Array(stride(from: 3, through: 19, by: 2)), id: \.self) { Text("\($0)").tag($0) } }
            Picker("Changes", selection: $series.plan.bracketSetting) {
                Text("Automatic").tag(CameraSetting?.none)
                ForEach([CameraSetting.shutterSpeed, .aperture, .iso], id: \.self) { Text($0.rowTitle).tag(CameraSetting?.some($0)) }
            }
            .help("Automatic takes the shutter speed on M, and exposure compensation where the camera sets the exposure")
            Picker("Difference", selection: $series.plan.bracketStops) {
                ForEach([1.0 / 3, 2.0 / 3, 1, 1.5, 2, 3], id: \.self) { stops in
                    Text(SeriesControl.stops(stops)).tag(stops)
                }
            }
            ownFolder(loc("Each bracket in its own folder"))
        case .stack:
            NumberRow(title: loc("Photos"), value: $series.plan.stackCount, range: 2...300)
            Picker("Lens step", selection: $series.plan.stackStep) { ForEach(FocusStep.allCases, id: \.self) { Text(loc(key: $0.rawValue)).tag($0) } }
            NumberRow(title: loc("Steps between photos"), value: $series.plan.stackSpacing, range: 1...20)
            Picker("Direction", selection: $series.plan.stackDirection) {
                Text("Near to far").tag(FocusDirection.far)
                Text("Far to near").tag(FocusDirection.near)
            }
            Button("Set the Range on the Live View…") {
                series.keepPlan()
                series.isOpen = false
                model.focus.isOpen = true
            }
            .disabled(!model.focus.canMove)
            ownFolder(loc("Each stack in its own folder"))
        case .bulb:
            seconds(loc("Exposure"), $series.plan.bulbSeconds, 1, 2, 5, 10, 15, 30, 45, 60, 90, 120, 180, 240, 300, 600, 900, 1800, 3600)
        }
    }

    private func ownFolder(_ title: String) -> some View {
        Toggle(title, isOn: Binding(get: { series.plan.ownFolders.contains(series.plan.shot) }, set: { isOn in
            if isOn { series.plan.ownFolders.insert(series.plan.shot) } else { series.plan.ownFolders.remove(series.plan.shot) }
        }))
    }

    /// A field for any number, with a menu for the usual ones.
    private func seconds(_ title: String, _ value: Binding<Double>, _ usual: Double...) -> some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                TextField(title, value: value, format: .number).labelsHidden().multilineTextAlignment(.trailing).frame(width: 64)
                Text("s").foregroundStyle(.secondary)
                Menu("Usual times", systemImage: "clock") {
                    ForEach(usual, id: \.self) { time in Button(time == 0 ? loc("At once") : SeriesControl.time(time)) { value.wrappedValue = time } }
                }
                .menuStyle(.borderlessButton).labelStyle(.iconOnly).fixedSize()
            }
        }
        .onChange(of: value.wrappedValue) { _, new in if new < 0 || new > 86_400 { value.wrappedValue = min(max(new, 0), 86_400) } }
    }

    private func numbers(_ usual: Int..., including own: Int) -> [Int] { own < 2 || usual.contains(own) ? usual : (usual + [own]).sorted() }
}

/// As high as its content, up to a limit from which the content has to do with less.
private struct AtMost: Layout {
    let height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let whole = subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) ?? .zero
        return CGSize(width: whole.width, height: min(whole.height, height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

extension View {
    /// For panels that scroll where the smallest window is lower than their rows.
    func atMost(height: CGFloat) -> some View { AtMost(height: height) { self } }
}

/// When a series starts by the clock, and when it ends.
private struct ScheduleRows: View {
    @Binding var schedule: SeriesSchedule?

    var body: some View {
        Toggle("Start at a time", isOn: Binding(get: { schedule != nil }, set: { schedule = $0 ? SeriesSchedule() : nil }))
        if let now = schedule {
            DatePicker("Starts", selection: time(\.start, now), displayedComponents: .hourAndMinute)
            Toggle("End at a time", isOn: Binding(get: { now.end != nil }, set: { schedule?.end = $0 ? (now.start + 60) % 1440 : nil }))
            if let end = now.end {
                DatePicker(end <= now.start ? loc("Ends the next day") : loc("Ends"), selection: Binding(
                    get: { Self.date(end) }, set: { schedule?.end = Self.minutes($0) }), displayedComponents: .hourAndMinute)
            }
            LabeledContent("Repeats") {
                HStack(spacing: 4) {
                    ForEach(SeriesSchedule.week(), id: \.self) { day in
                        Toggle(Calendar.current.veryShortStandaloneWeekdaySymbols[day - 1], isOn: Binding(get: { now.days.contains(day) }, set: { isOn in
                            if isOn { schedule?.days.insert(day) } else { schedule?.days.remove(day) }
                        }))
                        .toggleStyle(.button)
                        .accessibilityLabel(Calendar.current.weekdaySymbols[day - 1])
                    }
                }
            }
            if let next = now.next(at: Date()) {
                Text(loc("\(now.days.isEmpty ? loc("Runs once. ") : "")The next start is \(next.start.formatted(.dateTime.weekday(.wide).day().month().hour().minute())). ")
                    + loc("Press Start to arm it, and leave the Mac open and on power."))
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private func time(_ path: WritableKeyPath<SeriesSchedule, Int>, _ now: SeriesSchedule) -> Binding<Date> {
        Binding(get: { Self.date(now[keyPath: path]) }, set: { schedule?[keyPath: path] = Self.minutes($0) })
    }

    private static func date(_ minutes: Int) -> Date {
        Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
    }

    private static func minutes(_ date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }
}

/// The shutter. It takes a photo, starts what the series panel says, and stops it again. In a
/// continuous drive mode it fires for as long as it is held.
struct ShutterButton: View {
    @ObservedObject var model: ShootingModel
    @ObservedObject var series: SeriesControl

    var body: some View {
        VStack(spacing: 8) {
            Button(action: model.shutterClicked) { face }
                .buttonStyle(HoldStyle { isDown in if isDown { model.shutterHeld() } else { model.shutterLetGo() } })
                .disabled(!model.isConnected || (model.isShooting && !model.isHolding) || series.isStopping)
                .accessibilityLabel(series.isRunning ? loc("Stop") : loc("Take photo"))
                .accessibilityValue(series.isRunning ? caption(at: .now) : series.plan.isJustOnePhoto ? "" : series.summary)
            HStack(spacing: 8) {
                TimelineView(.periodic(from: .now, by: series.isRunning ? 0.5 : 60)) { Text(caption(at: $0.date)).monospacedDigit() }
                    .font(Theme.text(14)).foregroundStyle(Theme.soft).lineLimit(1).minimumScaleFactor(0.7)
                if series.isRunning { KeyCap(key: loc("Esc")) } else { CommandKey(command: .takePhoto) }
            }
        }
        .opacity(model.isConnected ? 1 : 0.45)
    }

    private var face: some View {
        ZStack {
            Circle().fill(Theme.accent.opacity(model.isShooting ? 0.5 : 1)).padding(6)
            if series.isRunning || model.camera.isRecording { RoundedRectangle(cornerRadius: 6).fill(Theme.onAccent).frame(width: 34, height: 34) }
        }
        .overlay {
            ZStack {
                Circle().strokeBorder(Theme.ink.opacity(series.isRunning ? 0.25 : 1), lineWidth: 5)
                if let progress = series.progress, let total = progress.total, total > 0 {
                    Circle().trim(from: 0, to: Double(progress.taken) / Double(total))
                        .stroke(Theme.ink, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90)).padding(2.5)
                }
            }
            .padding(-5)
        }
        .padding(5)
        .frame(width: 116, height: 116)
        .contentShape(Circle())
    }

    private func caption(at now: Date) -> String {
        if series.isStopping { return loc("Stopping") }
        guard let progress = series.progress else {
            if model.isShooting { return loc("Shooting") }
            if model.camera.isRecording { return loc("Stop Recording") }
            return series.plan.isJustOnePhoto ? loc("Take Photo") : series.summary
        }
        let count = progress.total.map { loc("\(progress.taken) of \($0)") } ?? "\(progress.taken)"
        switch progress.phase {
        case .waiting(let until), .exposing(let until):
            let left = until.timeIntervalSince(now)
            return left > 1 ? "\(count), \(SeriesControl.time(left.rounded(.up)))" : count
        case .shooting: return count
        }
    }
}

/// Tells when a button goes down and up, besides being clicked.
private struct HoldStyle: ButtonStyle {
    let changed: (Bool) -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .onChange(of: configuration.isPressed) { _, isDown in changed(isDown) }
    }
}
