import Cameras
import Foundation
import Shoots

/// Divides a sentence into orders. There are often several ways, and the one with the least guessing wins: in "ISO four hundred
/// one one hundredth" the ISO is 400 and not 401, because 400 is a value that cameras have.
struct SpokenGrammar {
    struct Word: Equatable {
        let text: String
        /// The Mac heard a pause here, or the end of a sentence.
        var endsClause = false
    }

    /// What some of the words mean, how many they are, and how much was guessed.
    struct Match {
        var commands: [SpokenCommand]
        var count: Int
        var cost = 1.0
        /// "It's too dark": what is wrong. Where it is followed by what to do, only that counts.
        var isReason = false
    }

    private let words: [String]
    private let ends: [Bool]
    /// Whether it was surely meant for the app, so that it may be said in more ways.
    private let isAddressed: Bool

    init(_ words: [Word], isAddressed: Bool) {
        (self.words, ends, self.isAddressed) = (words.map(\.text), words.map(\.endsClause), isAddressed)
    }

    // MARK: The whole sentence

    /// The orders in their order, and the words that are none.
    func parse() -> SpokenOrder {
        guard !words.isEmpty else { return SpokenOrder() }
        // Nobody gives a camera more in a breath, and what waits for something else cannot be done now.
        guard words.count <= 48, !words.contains(where: Self.conditions.contains) else { return SpokenOrder(unclear: [words.joined(separator: " ")]) }
        // One word that is too short for a sentence, but clear after the name.
        if isAddressed, words.count == 1, ["photo", "picture", "shot", "click", "snap", "cheese"].contains(words[0]) { return SpokenOrder(commands: [.shoot], share: 1, beginsWell: true) }
        enum Step { case match(Match), filler(Int), unknown }
        var best: [(cost: Double, step: Step)] = Array(repeating: (0, .filler(1)), count: words.count + 1)
        for place in words.indices.reversed() {
            var choice: (cost: Double, step: Step) = (10 + best[place + 1].cost, .unknown)
            if let cost = filler(words[place]), cost + best[place + 1].cost < choice.cost { choice = (cost + best[place + 1].cost, .filler(1)) }
            if isAddressed, let count = skip(place, Self.asides), 0.6 + best[place + count].cost < choice.cost { choice = (0.6 + best[place + count].cost, .filler(count)) }
            for match in matches(at: place) {
                // What belongs together is said without a pause.
                let breaks = Double(ends[place..<(place + match.count - 1)].count { $0 }) * 0.4, cost = match.cost + breaks + best[place + match.count].cost
                if cost < choice.cost { choice = (cost, .match(match)) }
            }
            best[place] = choice
        }
        var order = SpokenOrder(), place = 0, known = 0, all = 0, unknown: [Range<Int>] = [], isJoined = false, late: [SpokenCommand] = [], reasons: [SpokenCommand] = []
        while place < words.count {
            switch best[place].step {
            case .match(let match):
                if known == 0 { order.beginsWell = all == 0 }
                if match.isReason {
                    reasons += match.commands
                    (known, all, isJoined) = (known + match.count, all + match.count, false)
                    place += match.count
                    continue
                }
                if !match.commands.allSatisfy(\.isSetting) {
                    order.commands += late
                    late = []
                }
                // "Take a photo at f 8": the aperture comes first.
                if match.commands.last == .shoot, let next = words[(place + match.count)...].first, ["at", "with", "using"].contains(next) { late = match.commands } else { order.commands += match.commands }
                (known, all, isJoined) = (known + match.count, all + match.count, false)
                place += match.count
            case .unknown:
                // "f 2.8, no, f 4", "take a photo, no, stop"
                if words[place] == "no", unknown.isEmpty {
                    let better = SpokenGrammar(zip(words[(place + 1)...], ends[(place + 1)...]).map { Word(text: $0, endsClause: $1) }, isAddressed: isAddressed).parse()
                    if better.isWhole, known > 0 || better.commands.allSatisfy(\.isSetting) {
                        order.commands += late
                        if order.commands.last?.isSetting == false { order.commands.removeLast() }
                        order.commands = Self.tidy(order.commands + better.commands)
                        (order.share, order.beginsWell) = (1, true)
                        return order
                    }
                }
                // "and don't shoot": from here on, it says what not to do.
                if Self.negations.contains(words[place]) {
                    order.unclear = unknown.map { words[$0].joined(separator: " ") } + [words[place...].joined(separator: " ")]
                    order.share = Double(known) / Double(all + words.count - place)
                    order.commands += late
                    if order.commands.isEmpty { order.commands = reasons }
                    return order
                }
                // "me an email": what stands between two unknown words belongs to them.
                if isJoined, let last = unknown.last { unknown[unknown.count - 1] = last.lowerBound..<(place + 1) } else { unknown.append(place..<(place + 1)) }
                (all, isJoined) = (all + 1, true)
                place += 1
            case .filler(let count): place += count
            }
        }
        order.commands += late
        if !order.commands.contains(where: \.isSetting) { order.commands = reasons + order.commands }
        // "Camera, aperture", and then a pause to think: the value comes in the next sentence.
        if let last = unknown.last, Self.isOpen(words[last.lowerBound...]) {
            order.open = zip(words[last.lowerBound...], ends[last.lowerBound...]).map { Word(text: $0, endsClause: $1) }
            unknown.removeLast()
            all -= last.count
        }
        order.commands = Self.tidy(order.commands)
        order.unclear = unknown.map { words[$0].joined(separator: " ") }
        order.share = all > 0 ? Double(known) / Double(all) : 0
        return order
    }

    /// Leaves out what would be done for nothing.
    private static func tidy(_ commands: [SpokenCommand]) -> [SpokenCommand] {
        var all: [SpokenCommand] = []
        for command in commands {
            // "Zoom in and check the focus" is one step.
            if command == all.last, [.focus, .act(.zoom), .act(.compare)].contains(command) { continue }
            // "f 2.8, sorry, f 4": only the last value counts, unless a photo was taken with the first.
            if case .change(let setting, _) = command, let place = all.lastIndex(where: { if case .change(setting, _) = $0 { true } else { false } }), all[place...].allSatisfy(\.isSetting) { all.remove(at: place) }
            all.append(command)
        }
        return all
    }

    /// "Take a photo when I say so" is no order for now.
    static let conditions: Set<String> = ["if", "when", "unless", "until", "while", "once", "whenever", "before"]
    static let negations: Set<String> = ["don't", "dont", "not", "never", "without", "wait", "didn't", "isn't", "doesn't", "won't", "shouldn't", "can't", "cannot", "no"]

    /// Whether only the value is missing.
    private static func isOpen(_ words: ArraySlice<String>) -> Bool {
        var words = words
        while ["to", "at", "of"].contains(words.last ?? "") { words.removeLast() }
        return words.elementsEqual(["f"]) || settings.contains { words.elementsEqual($0.words) }
    }

    // MARK: Words that say nothing here

    private static let fillers: Set<String> = ["please", "and", "then", "okay", "ok", "now", "um", "uh", "the", "so", "thanks", "also", "go", "to", "set"]
    private static let polite: Set<String> = [
        "hey", "can", "could", "would", "will", "you", "i", "i'd", "i'll", "i'm", "we", "we'll", "want", "need", "like", "let's", "let", "me", "us", "give", "make", "it", "change", "switch", "turn", "put",
        "use", "have", "get", "try", "with", "at", "on", "in", "a", "an", "my", "our", "this", "that", "is", "be", "for", "just", "maybe", "actually", "alright", "all", "right", "great", "good", "perfect", "nice",
        "cool", "thank", "well", "lens", "settings", "setting", "after", "first", "finally", "quickly", "do", "keep", "plus", "but", "again", "sorry", "mean", "camera", "of", "by", "image", "picture", "photo", "shot",
    ]

    /// The same for several words together, each of which could mean something alone.
    private static let asides: [[String]] = [
        "this one", "that one", "these two", "from now on", "over here", "in here", "here", "there", "oh", "for me", "for us", "real quick", "right now", "a second", "one second", "if you can", "if you could",
        "for the flash", "for the flashes", "for the strobe", "for the strobes", "for the background", "on the lens", "of it", "of them", "of these", "of those", "some", "as well", "too", "you know",
        "bring it down to", "bring it up to", "bring it to", "take it down to", "take it up to", "take it to", "go down to", "go up to", "go back to", "back to", "that was great", "that was good", "that was perfect", "that was nice", "that's great", "that's good", "that's perfect", "looks good", "looks great",
    ].map { $0.split(separator: " ").map(String.init) }

    /// What it costs to pass over a word, or nil if it means something.
    private func filler(_ word: String) -> Double? {
        if Self.fillers.contains(word) { return 0.5 }
        return isAddressed && Self.polite.contains(word) ? 0.7 : nil
    }

    // MARK: One order

    private func matches(at place: Int) -> [Match] {
        let rest = words[place...]
        var all = Self.phrases.filter { rest.starts(with: $0.words) && (!Self.isLoose($0.words) || isOver(place + $0.words.count)) }.map { Match(commands: [$0.command], count: $0.words.count) }
        all += glued(place) + sets(place) + stars(place) + photos(place) + values(place) + changes(place) + warmth(place) + flaws(place) + freeze(place)
        // "One more stop" is no photo.
        if words[place] == "one", skip(place, [["one", "more", "stop"], ["one", "more", "stops"]]) != nil { all.removeAll { $0.commands == [.shoot] } }
        return all.filter { $0.count > 0 && place + $0.count <= words.count }
    }

    /// Whether something else begins here, or nothing.
    private func isOver(_ place: Int) -> Bool { place >= words.count || ends[place - 1] || ["and", "then", "please", "now"].contains(words[place]) }

    /// "Put it back on the table" and "throw it out the window" are about things.
    private static func isLoose(_ words: [String]) -> Bool { ["put", "throw", "toss", "change"].contains(words[0]) && words.count <= 5 && words.last != "was" || words == ["grab", "it"] || words == ["take", "it"] || words == ["get", "one"] }

    /// Whether these words stand there. The longest of them wins.
    private func skip(_ place: Int, _ phrases: [[String]]) -> Int? {
        guard place <= words.count else { return nil }
        return phrases.filter { words[place...].starts(with: $0) }.map(\.count).max()
    }

    private func pass(_ place: Int, _ some: Set<String>) -> Int {
        var place = place
        while place < words.count, some.contains(words[place]) { place += 1 }
        return place
    }

    // MARK: Fixed phrases

    static let phrases: [(words: [String], command: SpokenCommand)] = {
        let table: [(SpokenCommand, [String])] = [
            (.shoot, ["shoot", "take a photo", "take the photo", "take a picture", "take the picture", "take one", "take another", "take another one", "take another photo", "take another picture", "one more", "one more photo", "take the shot", "take a shot",
                      "take it", "fire", "capture", "press the shutter", "snap a photo", "snap a picture", "shoot it", "get the shot", "shoot one", "take a pic", "grab one", "grab a frame", "grab a shot", "grab a photo", "grab a picture", "grab it", "grab another", "grab another one", "another one", "another photo", "another picture", "another shot", "another frame", "get a photo", "get a picture", "get a shot", "get one"]),
            (.focus, ["focus", "autofocus", "auto focus", "focus again", "refocus", "focus on it", "get focus", "focus the lens"]),
            (.record(true), ["start recording", "record", "start the recording", "start the movie", "start a movie", "record a movie", "record a video", "start rolling", "roll camera", "start filming"]),
            (.record(false), ["stop recording", "stop the recording", "stop the movie", "end the recording", "stop filming"]),
            (.act(.flag(.pick)), ["pick", "pick it", "pick that", "pick this", "pick that one", "pick this one", "mark it", "mark that", "mark this", "mark that one", "mark this one", "mark the one",
                                  "keep it", "keep that", "keep that one", "keep this one", "flag it", "flag that one", "that's the one", "love it", "that's a keeper", "a keeper", "that's a winner", "a winner", "is a keeper", "is a winner"]),
            (.act(.flag(.reject)), ["reject", "reject it", "reject that", "reject this", "reject that one", "reject this one", "not that one", "not this one", "throw it out", "throw that out", "throw that one out", "toss it", "toss that one"]),
            (.act(.flag(nil)), ["unflag", "no flag", "remove the flag", "unmark", "unmark it", "unmark that one"]),
            (.act(.clear), ["clear marks", "clear the marks", "clear all marks"]),
            (.act(.color(nil)), ["no color", "no label", "remove the color", "remove the label"]),
            (.act(.stars(0)), ["no stars", "zero stars", "remove the stars"]),
            (.act(.next), ["next", "next photo", "next picture", "next one", "forward", "following photo", "following picture", "following one", "jump to the next one", "jump to the following picture", "jump to the next photo", "jump to the next picture"]),
            (.act(.previous), ["previous", "previous photo", "previous picture", "previous one", "back", "go back", "last one", "one back", "go back one", "go back to one", "the one before"]),
            (.act(.nextGroup), ["next group", "next burst"]),
            (.act(.previousGroup), ["previous group", "previous burst"]),
            (.act(.zoom), ["zoom", "zoom in", "zoom in on it", "magnify", "magnify it", "show focus", "check focus", "check the focus", "is it sharp", "look closer", "closer look", "a closer look", "take a closer look", "go in closer", "see that bigger", "see it bigger", "make it bigger", "show it bigger"]),
            (.act(.compare), ["compare", "compare them", "compare these", "compare it", "compare the photos", "compare these two", "compare side by side", "side by side", "next to each other", "these side by side", "these two side by side", "these two next to each other", "them next to each other", "them side by side", "show me both", "show both", "see both"]),
            (.leave(.zoom), ["zoom out", "zoom back out", "zoom all the way out", "show the whole photo", "show the whole picture", "fit to screen", "the whole photo", "the whole picture", "bring back the whole photo", "bring back the whole picture", "back to the whole photo", "back to the whole picture"]),
            (.leave(.compare), ["stop comparing", "stop the comparison", "stop compare", "close the comparison", "just this one", "only this one"]),
            (.latest, ["latest", "latest photo", "latest picture", "newest", "newest photo", "show the latest", "show the latest photo", "show the last one", "show the last photo", "show me the last one", "show me the last photo", "show me the latest", "see the last one", "see the last photo", "see the latest", "see the latest photo", "see the last shot", "show me the last shot", "the last photo", "last photo", "show me the photo", "show the photo", "the one i just took", "the photo i just took", "the picture i just took", "show me the one i just took", "show me the photo i just took", "show me what i just took", "show the one i just took"]),
            (.undo, ["undo", "undo that", "undo it", "take that back", "undo the last one", "put that back", "put it back", "change it back", "change that back", "put that back the way it was", "put it back the way it was", "back the way it was", "back to the way it was", "back to how it was", "go back to how it was"]),
            (.makeReference, ["use as reference", "use as a reference", "use as the reference", "use this as reference", "use this as a reference", "use this as the reference", "use that as the reference",
                              "make this the reference", "this is the reference", "set reference", "set the reference", "this is how the set should look", "this is how it should look", "this is how it's supposed to look"]),
            (.findFlaws, ["check for dust", "check for flaws", "find flaws", "find dust", "look for dust", "look for flaws", "any dust", "is it clean", "is there any dust", "check it for dust", "check it for flaws", "check the photo", "is the plate clean"]),
            (.showLiveView, ["live view", "show live view", "back to live view", "back to the live view", "go to live view", "show the live view", "live", "live picture", "the live picture", "see the live picture", "see the live view", "show me the live view", "show me the live picture"]),
            (.showPhotos, ["library", "show the library", "show photos", "show the photos", "open the library", "go to the library", "show all photos"]),
            (.stopListening, ["stop listening", "stop voice", "voice off", "stop voice control", "voice control off", "turn off voice control", "turn voice control off", "turn yourself off"]),
            (.halt, ["stop", "stop it", "stop that", "cancel", "cancel that", "cancel it", "never mind", "forget it", "stop now", "stop the series", "enough"]),
            (.beQuiet, ["quiet", "be quiet", "stop talking", "silence", "shut up", "shush", "don't talk", "don't answer", "no more talking", "stop answering", "stop repeating", "stop repeating that", "answer silently", "silent answers"]),
            (.speakUp, ["talk to me", "answer out loud", "answer aloud", "speak to me", "say it out loud", "start talking", "speak your answers"]),
            (.stops(nil, 1.0 / 3), ["brighter", "a bit brighter", "a little brighter", "lighter"]),
            (.stops(nil, -1.0 / 3), ["darker", "a bit darker", "a little darker"]),
            (.stops(.aperture, -1), ["stop down", "close down", "close the aperture", "more depth of field", "more in focus", "everything in focus", "everything sharp", "front to back in focus", "everything from front to back in focus", "sharp from front to back", "more of it in focus", "a sharper background", "sharper background"]),
            (.stops(.aperture, 1), ["open up", "open the aperture", "less depth of field", "shallower depth of field", "shallow depth of field", "a shallow depth of field", "a shallower depth of field", "more background blur", "blur the background", "blur the background more", "blur the background a bit more", "blur the background a little more", "blur out the background", "blurrier background", "a blurrier background", "softer background", "a softer background", "make the background blurrier", "make the background softer", "background blurrier", "background softer", "background should be blurrier", "background should be softer"]),
            (.stops(.iso, 1), ["double the iso"]),
            (.stops(.iso, -1), ["halve the iso", "half the iso", "cut the iso in half"]),
            // Further than any lens goes, so it ends at the widest that this one has.
            (.stops(.aperture, 20), ["wide open", "all the way open", "open all the way", "widest aperture", "open it all the way"]),
            (.change(.mode, "M"), ["manual mode", "manual modes", "manual", "manual exposure", "full manual"]),
            (.change(.mode, "Av"), ["aperture priority", "aperture priority mode", "av mode", "a v mode"]),
            (.change(.mode, "Tv"), ["shutter priority", "shutter priority mode", "tv mode", "t v mode"]),
            (.change(.mode, "P"), ["program mode", "program auto", "p mode"]),
            (.change(.mode, "Fv"), ["flexible priority", "flexible priority mode", "flexible mode", "fv mode", "f v mode"]),
        ]
        var all = table.flatMap { command, texts in texts.map { ($0.split(separator: " ").map(String.init), command) } }
        // "white balance daylight", "daylight balance", "set the white balance to daylight"
        for (value, names) in ["Auto": ["auto", "automatic"], "Daylight": ["daylight", "sun", "sunny", "sunlight"], "Shade": ["shade", "shady"], "Cloudy": ["cloudy", "clouds"], "Tungsten": ["tungsten", "incandescent"], "Fluorescent": ["fluorescent"], "Flash": ["flash", "strobe", "strobes"]] {
            // "Tungsten light". The sun and a flash are talked about for other reasons, too.
            if ["Daylight", "Shade", "Cloudy", "Tungsten", "Fluorescent"].contains(value) { all += names.filter { !["sun", "clouds"].contains($0) }.flatMap { [([$0, "light"], .change(.whiteBalance, value)), ([$0, "settings"], .change(.whiteBalance, value))] } }
            for name in names { for lead in [["white", "balance"], ["white", "balance", "to"], ["white", "balance", "for"], ["white", "balance", "on"]] { all += [(lead + [name], .change(.whiteBalance, value)), ([name, "white", "balance"], .change(.whiteBalance, value)), ([name, "balance"], .change(.whiteBalance, value))] } }
        }
        for color in PhotoMarks.Color.allCases {
            for lead in [[], ["label"], ["mark", "it"], ["mark", "that"], ["color"], ["label", "it"], ["make", "that", "one"], ["make", "this", "one"], ["mark", "that", "one"], ["mark", "this", "one"], ["label", "that", "one"], ["label", "this", "one"]] { all.append((lead + [color.rawValue], .act(.color(color)))) }
        }
        return all.map { (words: $0.0, command: $0.1) }
    }()

    // MARK: Sets, stars, photos

    static let newSet: [[String]] = {
        let leads: [[String]] = [["start", "a", "new"], ["start", "new"], ["next"], ["new"], ["on", "to", "the", "next"]]
        let things = ["set", "look", "setup", "dish", "plate", "product", "outfit"]
        return leads.flatMap { lead in things.map { lead + [$0] } }
    }()
    /// Words that belong to other commands. With them, it was more likely a command that was misheard than a name.
    private static let taken: Set<String> = Set(phrases.flatMap(\.words)).union(["stop", "stops", "stars", "star", "iso", "aperture", "shutter", "kelvin", "guys", "everyone", "everybody", "f"]).subtracting(PhotoMarks.Color.allCases.map(\.rawValue))

    static func named(_ words: ArraySlice<String>) -> String {
        let name = words.joined(separator: " ")
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    /// "next set", "new set called blue cups", and for the app also "next set, lipstick"
    private func sets(_ place: Int) -> [Match] {
        guard let start = Self.newSet.filter({ words[place...].starts(with: $0) }).map(\.count).max() else { return [] }
        var all = [Match(commands: [.nextSet(nil)], count: start)]
        if let called = skip(place + start, [["called"], ["named"], ["with", "the", "name"]]) {
            let first = place + start + called
            for count in stride(from: 1, through: min(8, words.count - first), by: 1) {
                all.append(Match(commands: [.nextSet(Self.named(words[first..<(first + count)]))], count: start + called + count, cost: 0.4 + 0.6 * Double(count)))
            }
        } else if isAddressed, place + start < words.count {
            let first = pass(place + start, Self.fillers.union(["for", "is", "it's", "will", "be", "with"])), end = ends[first...].firstIndex(of: true) ?? words.count - 1
            let name = first <= end ? words[first...end] : []
            // A long rest is a sentence that was misheard, and no name.
            if (1...3).contains(name.count), !name.contains(where: { Self.taken.contains($0) || $0.first?.isNumber == true }) {
                all.append(Match(commands: [.nextSet(Self.named(name))], count: end + 1 - place, cost: 3))
            }
        }
        return all
    }

    /// "Give this one the full five stars"
    private static let beforeStars: [[String]] = {
        let verbs = ["give", "mark", "rate"], things: [[String]] = [["it"], ["that"], ["this"], ["that", "one"], ["this", "one"]], much: [[String]] = [[], ["the", "full"], ["all"]]
        return verbs.flatMap { verb in things.flatMap { thing in much.map { [verb] + thing + $0 } } } + [["full"], ["all"]]
    }()

    private func stars(_ place: Int) -> [Match] {
        let lead = skip(place, Self.beforeStars) ?? 0
        guard let number = SpokenNumber(Self.heard(words[(place + lead)...])), !number.isPart, (1...5).contains(number.value), number.value == number.value.rounded(),
              skip(place + lead + number.words, [["star"], ["stars"]]) != nil else { return [] }
        return [Match(commands: [.act(.stars(Int(number.value)))], count: lead + number.words + 1)]
    }

    /// "take three photos"
    private func photos(_ place: Int) -> [Match] {
        guard let lead = skip(place, [["take"], ["shoot"], ["fire"], ["fire", "off"], ["capture"], ["snap"], ["grab"], ["get"]]) else { return [] }
        let start = pass(place + lead, ["me", "us", "another"])
        guard start < words.count, let number = SpokenNumber(Self.heard(words[start...])), !number.isPart, (1...20).contains(number.value), number.value == number.value.rounded() else { return [] }
        let next = pass(start + number.words, ["more", "quick"]), isOver = isOver(next)
        // "Take three", but not "take two stops off".
        let isWhole = isAddressed && ["take", "shoot", "grab"].contains(words[place]) && number.value > 1 && isOver
        guard let end = skip(next, [["photos"], ["photo"], ["pictures"], ["picture"], ["shots"], ["shot"], ["frames"], ["frame"], ["ones"]]) ?? (isWhole ? 0 : nil) else { return [] }
        return [Match(commands: Array(repeating: .shoot, count: Int(number.value)), count: next + end - place)]
    }

    /// "Is there a hair on the plate?", "any fingerprints on the glass"
    private func flaws(_ place: Int) -> [Match] {
        guard let lead = skip(place, [["is", "there"], ["are", "there"], ["any"], ["check", "for"], ["look", "for"], ["do", "you", "see"], ["can", "you", "see"]]) else { return [] }
        let start = pass(place + lead, ["a", "any", "some"])
        guard start < words.count, ["hair", "hairs", "dust", "dirt", "lint", "crumb", "crumbs", "fingerprint", "fingerprints", "smudge", "smudges", "scratch", "scratches", "flaws", "spots"].contains(words[start]) else { return [] }
        var end = start + 1
        if let on = skip(end, [["on", "the"], ["in", "the"], ["on", "my"], ["on", "this"], ["on", "that"]]), end + on < words.count { end += on + 1 } else { end += skip(end, [["on", "it"], ["on", "there"], ["in", "there"]]) ?? 0 }
        return [Match(commands: [.findFlaws], count: end - place)]
    }

    /// "Freeze the splash"
    private func freeze(_ place: Int) -> [Match] {
        guard isAddressed, words[place] == "freeze" else { return [] }
        let the = skip(place + 1, [["the"], ["that"], ["this"], ["his"], ["her"], ["their"]]) ?? 0, thing = place + 1 + the
        // "Freeze!" is for people.
        guard thing < words.count, the > 0 || ["motion", "movement", "action"].contains(words[thing]) else { return [] }
        return [Match(commands: [.stops(.shutterSpeed, -1)], count: the + 2)]
    }

    // MARK: A value

    private static let settings: [(words: [String], setting: CameraSetting)] = [
        (["shutter", "speed"], .shutterSpeed), (["shutter"], .shutterSpeed), (["exposure", "time"], .shutterSpeed), (["speed"], .shutterSpeed),
        (["aperture"], .aperture), (["f", "stop"], .aperture), (["f", "number"], .aperture), (["iris"], .aperture),
        (["iso"], .iso), (["i", "s", "o"], .iso), (["i", "so"], .iso), (["eye", "so"], .iso), (["sensitivity"], .iso),
        (["exposure", "compensation"], .exposureCompensation), (["compensation"], .exposureCompensation), (["ev"], .exposureCompensation), (["exposure"], .exposureCompensation),
        (["kelvin"], .kelvin), (["color", "temperature"], .kelvin), (["colour", "temperature"], .kelvin), (["temperature"], .kelvin), (["white", "balance"], .kelvin),
    ]

    private func setting(at place: Int) -> [(setting: CameraSetting, count: Int)] {
        guard place < words.count else { return [] }
        return Self.settings.filter { words[place...].starts(with: $0.words) }.map { ($0.setting, $0.words.count) }
    }

    /// "f 5.6", "aperture of 2.8", "ISO 400", "400 ISO", "1/250", "a hundredth of a second", "two seconds", "5600 kelvin", "ISO auto"
    private func values(_ place: Int) -> [Match] {
        var all: [Match] = []
        for (setting, count) in setting(at: place) {
            // "ISO up to 800"
            let isWay = skip(place + count, [["up", "to"], ["down", "to"]]) != nil
            let start = pass(place + count, isWay ? ["up", "down", "to"] : ["to", "at", "of", "is", "on", "a", "the", "value"])
            if let auto = skip(start, [["auto"], ["automatic"], ["automatically"]]), CameraStatus.exposure.contains(setting) {
                all.append(Match(commands: [.change(setting, "Auto")], count: start + auto - place))
            }
            if setting == .aperture { all += apertures(at: start).map { Match(commands: $0.commands, count: start + $0.count - place, cost: $0.cost) } }
            all += numbers(at: start, for: setting).map { Match(commands: $0.commands, count: start + $0.count - place, cost: $0.cost) }
            if words[place] != "white", place + count < words.count, words[place + count] == "a" {
                // "shutter a hundredth": here the "a" counts.
                all += numbers(at: place + count, for: setting).map { Match(commands: $0.commands, count: count + $0.count, cost: $0.cost) }
            }
        }
        if let auto = skip(place, [["auto"], ["automatic"]]) {
            for (setting, count) in setting(at: place + auto) where CameraStatus.exposure.contains(setting) { all.append(Match(commands: [.change(setting, "Auto")], count: auto + count)) }
        }
        all += apertures(at: place)
        // "Put the lens at five six"
        if isAddressed, let lead = skip(place, [["lens", "at"], ["lens", "to"], ["lens", "on"]]) { all += Self.apertures(Array(words[(place + lead)...])).map { Match(commands: $0.commands, count: lead + $0.count, cost: $0.cost) } }
        // The number first, and then what it is.
        for number in SpokenNumber.readings(words[place...]) where !number.isPart {
            for (setting, count) in setting(at: place + number.words) where [.iso, .kelvin].contains(setting) && words[place + number.words] != "white" {
                if let found = value(number, setting) { all.append(Match(commands: [.change(setting, found.text)], count: number.words + count, cost: found.cost)) }
            }
            if skip(place + number.words, [["k"]]) != nil, let found = value(number, .kelvin) { all.append(Match(commands: [.change(.kelvin, found.text)], count: number.words + 1, cost: found.cost)) }
        }
        all += times(at: place)
        // "exposure one second", "expose for half a second"
        if ["exposure", "expose", "exposed"].contains(words[place]) {
            let start = pass(place + 1, ["for", "of", "to", "at"])
            all += times(at: start).map { Match(commands: $0.commands, count: start - place + $0.count, cost: $0.cost) }
        }
        if isAddressed { all += bare(place) }
        // "raise the ISO to 800", "open up to two eight", "slow down to a sixtieth"
        for (words, way) in Self.verbs where self.words[place...].starts(with: words) {
            let start = pass(place + words.count, ["the", "my", "it"])
            for (setting, count) in setting(at: start) {
                guard let to = skip(start + count, [["to"], ["up", "to"], ["down", "to"], ["back", "to"]]) else { continue }
                all += numbers(at: start + count + to, for: setting).map { Match(commands: $0.commands, count: start + count + to + $0.count - place, cost: $0.cost) }
            }
            if let setting = way.setting, let to = skip(start, [["to"], ["up", "to"], ["down", "to"], ["back", "to"]]) {
                all += (numbers(at: start + to, for: setting) + (setting == .aperture ? apertures(at: start + to) : [])).map { Match(commands: $0.commands, count: start + to + $0.count - place, cost: $0.cost) }
            }
        }
        return all
    }

    /// Numbers right after the name of their setting.
    private func numbers(at place: Int, for setting: CameraSetting) -> [Match] {
        guard place < words.count else { return [] }
        switch setting {
        case .exposureCompensation: return compensation(at: place)
        case .aperture: return Self.apertures(Array(words[place...]))
        case .shutterSpeed:
            let whole = SpokenNumber.readings(words[place...]).filter { !$0.isPart && $0.value >= 2 }.map { number in
                // Without a word for it, the number is a part of a second, as on the dial.
                let under = Self.under(number.value, isFraction: false)
                return Match(commands: [.change(setting, Self.text(under))], count: number.words, cost: Self.isUsual(under, setting) ? 1.2 : 3)
            }
            return times(at: place) + whole
        default:
            return SpokenNumber.readings(Self.heard(words[place...], as: setting)).compactMap { number in
                guard let found = value(number, setting) else { return nil }
                var match = Match(commands: [.change(setting, found.text)], count: number.words, cost: found.cost)
                if setting == .kelvin, let unit = skip(place + number.words, [["kelvin"], ["k"], ["degrees"], ["degrees", "kelvin"]]) { match.count += unit }
                // "401 100th" is how "four hundred, one one-hundredth" may be written down.
                if setting == .iso, !Self.isUsual(number.value, .iso), Self.isUsual(number.value - 1, .iso), place + number.words < words.count,
                   let part = SpokenNumber(words[(place + number.words)...]), part.isPart {
                    match = Match(commands: [.change(setting, Self.text(number.value - 1))], count: number.words, cost: 1.3)
                }
                return match
            }
        }
    }

    private func value(_ number: SpokenNumber, _ setting: CameraSetting) -> (text: String, cost: Double)? {
        guard !number.isPart else { return nil }
        let range: ClosedRange<Double> = switch setting {
        case .iso: 50...409_600
        case .kelvin: 1500...20_000
        case .aperture: 0.7...64
        default: 0...100_000
        }
        guard range.contains(number.value) else { return nil }
        return (Self.text(number.value), Self.isUsual(number.value, setting) ? 1 : 3)
    }

    /// "f 2.8", "f2.8", "f two eight", "f/8"
    private func apertures(at place: Int) -> [Match] {
        guard place < words.count, words[place].hasPrefix("f") else { return [] }
        var spoken = Array(words[place...])
        let own = spoken[0].dropFirst()
        if own.isEmpty {
            spoken.removeFirst()
            spoken.removeFirst(spoken.prefix { ["of", "at", "to"].contains($0) }.count)
            guard let first = spoken.first else { return [] }
            // "f eight" is often written as "F H", "f four" as "F for".
            spoken[0] = ["h": "8", "for": "4", "too": "2", "ate": "8"][first] ?? first
        } else {
            // As if the letter stood alone.
            guard own.first?.isNumber == true else { return [] }
            spoken[0] = String(own)
        }
        let lead = words.count - place - spoken.count
        return Self.apertures(spoken).map { Match(commands: $0.commands, count: lead + $0.count, cost: $0.cost) }
    }

    /// "2.8", and also "two eight" and "28", because nobody says the point.
    private static func apertures(_ spoken: [String]) -> [Match] {
        func match(_ value: Double, _ count: Int) -> Match? {
            guard (0.7...64).contains(value) else { return nil }
            return Match(commands: [.change(.aperture, text(value))], count: count, cost: isUsual(value, .aperture) ? 1 : 3)
        }
        var all: [Match] = []
        let digits = spoken.prefix(2).compactMap(digit), isPair = digits.count == 2 && isUsual(Double(digits[0]) + Double(digits[1]) / 10, .aperture)
        if isPair { all += [match(Double(digits[0]) + Double(digits[1]) / 10, 2)].compactMap { $0 } }
        for number in SpokenNumber.readings(spoken[...]) where !number.isPart && !(isPair && number.words == 2) {
            // "Eleven" and "14" stay.
            let isRunTogether = number.value >= 10 && number.value < 100 && !isUsual(number.value, .aperture) && isUsual(number.value / 10, .aperture)
            if let match = match(isRunTogether ? number.value / 10 : number.value, number.words) { all.append(match) }
        }
        return all
    }

    private static func digit(_ word: String) -> Int? {
        if let number = Int(word), (0...9).contains(number) { return number }
        return ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine"].firstIndex(of: word)
    }

    /// "1/250", "a hundredth of a second", "one over sixty", "half a second", "two seconds"
    private func times(at place: Int) -> [Match] {
        guard place < words.count else { return [] }
        var all: [Match] = []
        let units = [["of", "a", "second"], ["of", "second"], ["second"], ["seconds"], ["sec"], ["s"], ["of", "the", "second"]], full = [["second"], ["seconds"], ["sec"], ["secs"], ["s"]]
        var spoken = words[place...], extra = 0
        // "a hundredth" is one of them, and so is "hundredth of a second".
        if ["a", "an"].contains(spoken.first ?? ""), spoken.count > 1, SpokenNumber.isPart(spoken[place + 1]) {
            spoken = ArraySlice(["one"] + spoken.dropFirst())
        } else if let first = spoken.first, SpokenNumber.isPart(first), first.first?.isNumber == false {
            spoken = ArraySlice(["one"] + spoken)
            extra = 1
        }
        let said = ["a", "an"].contains(words[place]) ? 1 : 0
        for number in SpokenNumber.parts(words[(place + said)...]) {
            let under = (1 / number.value).rounded(), count = said + number.words
            if Self.isUsual(under, .shutterSpeed) { all.append(Match(commands: [.change(.shutterSpeed, "1/\(Int(under))")], count: count + (skip(place + count, units) ?? 0), cost: 0.9)) }
        }
        for number in SpokenNumber.readings(spoken) {
            let count = number.words - extra, unit = skip(place + count, units)
            if number.isPart {
                guard number.value > 0, number.value <= 1, number.value >= 1.0 / 200_000 else { continue }
                // "a third" alone is no time, "1/250" is.
                guard unit != nil || number.value < 0.12 && extra == 0 else { continue }
                // Only "1/125" was surely meant like that. "1125th" is one more way to write it.
                let isWritten = spoken.first?.contains("/") == true || number.words > 1 || extra > 0, under = isWritten ? (1 / number.value).rounded() : Self.under((1 / number.value).rounded(), isFraction: true)
                all.append(Match(commands: [.change(.shutterSpeed, number.value == 1 ? "1s" : "1/\(Int(under))")], count: count + (unit ?? 0), cost: Self.isUsual(under, .shutterSpeed) ? 1 : 3))
            } else if let unit = skip(place + count, full), number.value > 0, number.value <= 900, isAddressed || place > 0 {
                // "One second!" is said to people, too.
                all.append(Match(commands: [.change(.shutterSpeed, Self.text(number.value) + "s")], count: count + unit, cost: number.value <= 60 ? 1 : 3))
            } else if number.value >= 2, let unit = skip(place + count, [["of", "a", "second"], ["of", "second"]]) {
                // "one hundredth of a second", heard as "100 of a second"
                all.append(Match(commands: [.change(.shutterSpeed, "1/\(Int(Self.under(number.value, isFraction: true)))")], count: count + unit, cost: 1.5))
            }
        }
        if let half = skip(place, [["half", "a", "second"], ["half", "second"], ["a", "half", "second"]]) { all.append(Match(commands: [.change(.shutterSpeed, "1/2")], count: half)) }
        if let half = skip(place, [["one", "and", "a", "half", "seconds"], ["a", "second", "and", "a", "half"], ["1", "and", "a", "half", "seconds"], ["1", "1/2", "seconds"]]) { all.append(Match(commands: [.change(.shutterSpeed, "1.5s")], count: half)) }
        return all
    }

    /// Only a number. Beside other settings it is clear what "2.8" and "400" are.
    private func bare(_ place: Int) -> [Match] {
        // "Switch to daylight", "f 4, daylight"
        if let light = ["daylight": "Daylight", "shade": "Shade", "cloudy": "Cloudy", "tungsten": "Tungsten", "fluorescent": "Fluorescent"][words[place]], isOver(place + 1), place == 0 || !["the", "this", "that", "in", "of", "some", "more", "less", "no", "much", "nice", "good"].contains(words[place - 1]) {
            return [Match(commands: [.change(.whiteBalance, light)], count: 1, cost: 2)]
        }
        // "2.8" is an aperture wherever it stands.
        if let number = SpokenNumber.readings(words[place...]).last, !number.isPart, number.value != number.value.rounded(), Self.isUsual(number.value, .aperture) {
            return [Match(commands: [.change(.aperture, Self.text(number.value))], count: number.words, cost: 3)]
        }
        guard words.contains(where: { ["iso", "f", "second", "aperture", "shutter"].contains($0) || $0.hasPrefix("1/") || $0.contains(".") && Double($0).map { Self.isUsual($0, .aperture) } == true || $0.hasPrefix("f") && $0.dropFirst().first?.isNumber == true }) else { return [] }
        return SpokenNumber.readings(words[place...]).compactMap { number in
            guard !number.isPart else { return nil }
            // "f 2.8, ISO 400, 125", and "f 8, 1200", which nobody says for an ISO
            let under = Self.under(number.value, isFraction: false)
            if words.contains("iso") || !Self.isUsual(number.value, .iso) && under != number.value {
                return number.value >= 30 && Self.isUsual(under, .shutterSpeed) ? Match(commands: [.change(.shutterSpeed, Self.text(under))], count: number.words, cost: 4) : nil
            }
            return number.value >= 100 && Self.isUsual(number.value, .iso) ? Match(commands: [.change(.iso, Self.text(number.value))], count: number.words, cost: 4) : nil
        }
    }

    /// The Mac hears "one one-hundredth" and writes "1100", and "1250th" for "one two-fiftieth". The first digit is the one part then.
    /// - Parameter isFraction: whether it was written as a part of a second: "160th" is the sixtieth, but "160" is what one would type.
    private static func under(_ value: Double, isFraction: Bool) -> Double {
        let digits = text(value)
        guard digits.count >= 3, digits.first == "1", let rest = Double(digits.dropFirst()), text(rest) == digits.dropFirst(), rest >= 8, isUsual(rest, .shutterSpeed) else { return value }
        // "One twenty-fifth" is said for 1/125 far more often than for 1/25.
        if value == 125 { return value }
        // 1/1250 is rare, and 1/250 is what most people work with.
        if value == 1250 { return rest }
        return !isFraction && (value < 1000 ? isUsual(value, .shutterSpeed) : value == 1600) ? value : rest
    }

    /// "f4160" and "ISO 400100th" are two numbers without a pause between them.
    private func glued(_ place: Int) -> [Match] {
        let isISO = words[place] == "iso", at = place + (isISO || ["f", "aperture"].contains(words[place]) ? 1 : 0)
        guard at < words.count else { return [] }
        let digits = words[at].hasPrefix("f") ? String(words[at].dropFirst()) : words[at], second = skip(at + 1, [["of", "a", "second"]]) ?? 0
        guard digits.first?.isNumber == true, digits.count >= 4 else { return [] }
        let isPart = digits.hasSuffix("th") || second > 0, plain = digits.hasSuffix("th") ? String(digits.dropLast(2)) : digits
        guard plain.allSatisfy({ $0.isNumber || $0 == "." }) else { return [] }
        let count = at - place + 1 + second, isLens = !isISO && (at > place || words[at].hasPrefix("f") || plain.contains("."))
        var all: [Match] = []
        for cut in 1..<max(plain.count - 1, 1) {
            let first = String(plain.prefix(cut)), second = String(plain.dropFirst(cut))
            guard second.first != "0", !second.contains("."), let value = Double(second), let one = Double(first), !first.hasSuffix(".") else { continue }
            let under = Self.under(value, isFraction: isPart)
            guard under >= 30, Self.isUsual(under, .shutterSpeed) else { continue }
            let time = SpokenCommand.change(.shutterSpeed, "1/\(Int(under))")
            if isLens, one > 1, Self.isUsual(one, .aperture), !Self.isUsual(Double(plain) ?? 0, .aperture) { all.append(Match(commands: [.change(.aperture, Self.text(one)), time], count: count, cost: 3 + Double(cut) * 0.01)) }
            if isISO, isPart {
                // "40100th" lost one of the zeros.
                for iso in [one, one * 10] where Self.isUsual(iso, .iso) { all.append(Match(commands: [.change(.iso, Self.text(iso)), time], count: count, cost: iso == one ? 2 : 2.5)) }
            }
        }
        return all
    }

    private func compensation(at place: Int) -> [Match] {
        if let zero = skip(place, [["zero"], ["0"], ["off"], ["none"], ["back", "to", "zero"], ["to", "zero"]]) { return [Match(commands: [.change(.exposureCompensation, "0")], count: zero)] }
        let sign = skip(place, [["plus"], ["minus"], ["negative"], ["positive"]]) ?? 0, isMinus = sign > 0 && ["minus", "negative"].contains(words[place])
        var found = amounts(at: place + sign).map { (value: $0.stops, count: $0.count) }
        for number in SpokenNumber.readings(words[min(place + sign, words.count)...]) where !number.isPart { found.append((number.value, number.words)) }
        return found.filter { $0.value <= 5 }.map {
            Match(commands: [.change(.exposureCompensation, (isMinus ? "-" : "") + Self.text($0.value))], count: sign + $0.count, cost: sign > 0 ? 1 : 1.3)
        }
    }

    // MARK: A change

    /// "two stops", "a third of a stop", "one and a half stops", "half a stop", "1.5 stops", "a couple of stops"
    private func amounts(at place: Int) -> [(stops: Double, count: Int, hasUnit: Bool)] {
        guard place < words.count else { return [] }
        // The Mac writes "a 3rd of a stop", and some voices say "stock".
        let spoken = Self.heard(words[place...]).map { ["3rd": "third", "3rds": "thirds", "stock": "stop", "stocks": "stops", "ev": "stop"][$0] ?? $0 }
        func has(_ at: Int, _ phrase: [String]) -> Bool { at <= spoken.count && spoken[at...].starts(with: phrase) }
        let parts: [([String], Double)] = [
            (["a", "half"], 0.5), (["half", "a"], 0.5), (["half"], 0.5), (["one", "half"], 0.5), (["1/2"], 0.5), (["a", "third"], 1.0 / 3), (["the", "third"], 1.0 / 3), (["another", "third"], 1.0 / 3), (["another", "half"], 0.5), (["one", "third"], 1.0 / 3), (["1", "third"], 1.0 / 3), (["third"], 1.0 / 3),
            (["1/3"], 1.0 / 3), (["two", "thirds"], 2.0 / 3), (["2", "thirds"], 2.0 / 3), (["2/3"], 2.0 / 3),
        ]
        var starts: [(Double, Int)] = parts.filter { has(0, $0.0) }.map { ($0.1, $0.0.count) }
        if has(0, ["a", "couple", "of"]) { starts.append((2, 3)) } else if has(0, ["a", "couple"]) { starts.append((2, 2)) }
        if has(0, ["a", "few"]) { starts.append((2, 2)) }
        if has(0, ["a"]) || has(0, ["another"]) { starts.append((1, 1)) }
        for number in SpokenNumber.readings(spoken[...]) where !number.isPart && number.value > 0 && number.value <= 10 {
            starts.append((number.value, number.words))
            let next = number.words + (has(number.words, ["and"]) ? 1 : 0)
            for part in parts where has(next, part.0) { starts.append((number.value + part.1, next + part.0.count)) }
        }
        return starts.flatMap { amount, count -> [(stops: Double, count: Int, hasUnit: Bool)] in
            var end = count
            for link in [["of", "a"], ["of"], ["full"], ["whole"], ["of", "a", "full"], ["more"], ["extra"], ["more", "full"]] where has(end, link) && has(end + link.count, ["stop"]) || has(end, link) && has(end + link.count, ["stops"]) { end += link.count; break }
            if has(end, ["stop"]) || has(end, ["stops"]) { return [(amount, end + 1, true)] }
            // "a" alone is no amount.
            return count == 1 && spoken[0] == "a" ? [] : [(amount, count, false)]
        }
    }

    private enum Way {
        /// Up is brighter, but a higher shutter speed is a shorter one.
        case up, down
        case brighter, darker, faster, slower, wider, narrower

        func sign(_ setting: CameraSetting?) -> Double {
            switch self {
            case .up: setting == .shutterSpeed ? -1 : 1
            case .down: setting == .shutterSpeed ? 1 : -1
            case .brighter, .slower, .wider: 1
            case .darker, .faster, .narrower: -1
            }
        }

        var setting: CameraSetting? {
            switch self {
            case .faster, .slower: .shutterSpeed
            case .wider, .narrower: .aperture
            default: nil
            }
        }
    }

    /// After an amount or a setting: "two stops down", "ISO higher"
    private static let after: [(words: [String], way: Way)] = [
        (["more", "light"], .brighter), (["less", "light"], .darker), (["more", "exposure"], .brighter), (["less", "exposure"], .darker), (["more", "exposed"], .brighter), (["less", "exposed"], .darker),
        (["of", "light"], .brighter), (["light"], .brighter), (["of", "exposure"], .brighter), (["over"], .brighter), (["under"], .darker), (["overexposed"], .brighter), (["underexposed"], .darker), (["brighter"], .brighter), (["lighter"], .brighter), (["darker"], .darker),
        (["up"], .up), (["down"], .down), (["higher"], .up), (["lower"], .down), (["more"], .up), (["less"], .down),
        (["faster"], .faster), (["quicker"], .faster), (["shorter"], .faster), (["slower"], .slower), (["longer"], .slower),
        (["wider"], .wider), (["more", "open"], .wider), (["narrower"], .narrower), (["smaller"], .narrower), (["tighter"], .narrower),
    ]
    /// Before them: "raise the ISO by a stop", "open up half a stop"
    private static let verbs: [(words: [String], way: Way)] = [
        (["raise"], .up), (["increase"], .up), (["bump", "up"], .up), (["bump"], .up), (["boost"], .up), (["push"], .up), (["bring", "up"], .up), (["turn", "up"], .up), (["go", "up"], .up), (["up"], .up),
        (["lower"], .down), (["decrease"], .down), (["reduce"], .down), (["drop"], .down), (["bring", "down"], .down), (["take", "down"], .down), (["turn", "down"], .down), (["go", "down"], .down), (["down"], .down),
        (["brighten"], .brighter), (["brighten", "up"], .brighter), (["lighten"], .brighter), (["lighten", "up"], .brighter), (["overexpose"], .brighter), (["darken"], .darker), (["underexpose"], .darker),
        (["open", "up"], .wider), (["open"], .wider), (["close", "down"], .narrower), (["stop", "down"], .narrower), (["speed", "up"], .faster), (["slow", "down"], .slower),
    ]
    private static let some: [(words: [String], stops: Double)] = [
        (["a", "little", "bit"], 1.0 / 3), (["a", "little"], 1.0 / 3), (["a", "bit"], 1.0 / 3), (["a", "touch"], 1.0 / 3), (["a", "tad"], 1.0 / 3), (["a", "hair"], 1.0 / 3), (["slightly"], 1.0 / 3), (["little"], 1.0 / 3), (["bit"], 1.0 / 3), (["some"], 1.0 / 3),
        (["a", "lot"], 1), (["much"], 1), (["way"], 1), (["a", "good", "bit"], 1),
    ]
    private static let objects: Set<String> = ["the", "it", "my", "this", "that", "image", "picture", "photo", "shot", "everything", "exposure", "things", "lens", "by", "to", "on", "a"]

    /// What is wrong with the picture, instead of what to do.
    private static let complaints: [(words: [String], command: SpokenCommand)] = [
        (["too", "dark"], .stops(nil, 2.0 / 3)), (["too", "bright"], .stops(nil, -2.0 / 3)), (["not", "bright", "enough"], .stops(nil, 2.0 / 3)), (["not", "dark", "enough"], .stops(nil, -2.0 / 3)),
        (["underexposed"], .stops(nil, 2.0 / 3)), (["overexposed"], .stops(nil, -2.0 / 3)), (["too", "noisy"], .stops(.iso, -1)), (["too", "grainy"], .stops(.iso, -1)),
        (["too", "cold"], .warmth(400)), (["too", "cool"], .warmth(400)), (["too", "blue"], .warmth(400)), (["too", "warm"], .warmth(-400)), (["too", "orange"], .warmth(-400)), (["too", "yellow"], .warmth(-400)),
    ]
    private static let seen: Set<String> = ["it", "it's", "that", "that's", "this", "is", "are", "the", "image", "picture", "photo", "shot", "exposure", "skin", "colors", "color", "background", "food", "whites", "everything", "a", "bit", "little", "way", "far", "much", "still", "just", "really", "looks", "look", "looking"]

    private func changes(_ place: Int) -> [Match] {
        var all: [Match] = []
        if isAddressed {
            let start = pass(place, Self.seen)
            for (said, command) in Self.complaints where words[start...].starts(with: said) { all.append(Match(commands: [command], count: start + said.count - place, isReason: true)) }
            // "It looks a bit cold", but not "it's cold in here"
            if words[place..<start].contains(where: { $0.hasPrefix("look") }), start < words.count, let warmer = ["cold": 200.0, "cool": 200, "blue": 200, "warm": -200, "orange": -200, "yellow": -200][words[start]] {
                all.append(Match(commands: [.warmth(warmer)], count: start + 1 - place, isReason: true))
            }
        }
        // "bring it down a stop", "take the exposure up a third"
        if ["bring", "take", "turn", "push", "pull", "move", "dial"].contains(words[place]) {
            for start in Set([place + 1, pass(place + 1, ["the", "my"]), pass(place + 1, Self.objects)]) where start < words.count && start > place {
                all += changes(start).map { Match(commands: $0.commands, count: start - place + $0.count, cost: $0.cost) }
            }
        }
        // "plus one stop", "minus a third of a stop"
        if let sign = ["plus": 1.0, "minus": -1][words[place]] {
            for amount in amounts(at: place + 1) where amount.hasUnit || isAddressed {
                let end = place + 1 + amount.count, named = skip(end, [["exposure"], ["exposure", "compensation"], ["compensation"], ["of", "exposure"]])
                if amount.hasUnit || named != nil { all.append(Match(commands: [.stops(nil, sign * amount.stops)], count: end + (named ?? 0) - place)) }
            }
        }
        func add(_ way: Way, _ setting: CameraSetting?, _ stops: Double, to end: Int, cost: Double = 1) {
            let setting = setting ?? way.setting
            // Nobody wants the compensation when "exposure" is only a word for how bright it is.
            all.append(Match(commands: [.stops(setting == .exposureCompensation ? nil : setting, way.sign(setting) * stops)], count: end - place, cost: cost))
        }
        func ways(_ from: Int, _ list: [(words: [String], way: Way)]) -> [(way: Way, end: Int)] {
            guard from < words.count else { return [] }
            return list.filter { words[from...].starts(with: $0.words) }.map { ($0.way, from + $0.words.count) }
        }
        /// "on the ISO", "with the shutter"
        func target(_ from: Int) -> [(CameraSetting, Int)] {
            let start = pass(from, ["on", "with", "in", "the", "my", "using", "of"])
            return setting(at: start).filter { $0.setting != .kelvin }.map { ($0.setting, start + $0.count) }
        }
        // "two stops down", "a bit brighter", "a stop faster", "a third of a stop up on the ISO"
        let few = Self.some.filter { words[place...].starts(with: $0.words) }.map { (stops: $0.stops, end: place + $0.words.count) }
        for (stops, end) in amounts(at: place).filter(\.hasUnit).map({ ($0.stops, place + $0.count) }) + few {
            for (way, last) in ways(end, Self.after) {
                // "A little more salt"
                if ![.up, .down].contains(way) || words[end - 1].hasPrefix("stop") || isOver(last) { add(way, nil, stops, to: last) }
                for (setting, last) in target(last) { add(way, setting, stops, to: last) }
            }
        }
        // "brighter", "higher ISO", "a faster shutter"
        for (way, end) in ways(place, Self.after) {
            for (setting, last) in target(end) where ![.brighter, .darker].contains(way) || setting != .exposureCompensation { add(way, setting, 1, to: last) }
            switch way {
            case .brighter, .darker: if !["light", "of", "over", "under"].contains(words[place]) { add(way, nil, 1.0 / 3, to: end) }
            case .faster, .slower, .wider, .narrower: if isAddressed { add(way, nil, 1, to: end, cost: 1.5) }
            case .up, .down: break
            }
            // "up a stop", "down by two stops"
            for amount in amounts(at: pass(end, ["by"])) where amount.hasUnit && [.up, .down].contains(way) { add(way, nil, amount.stops, to: pass(end, ["by"]) + amount.count) }
        }
        // "ISO two stops up", "aperture down by a stop", "ISO a bit higher"
        for (setting, count) in setting(at: place) where setting != .kelvin {
            let start = pass(place + count, ["by", "go", "goes"])
            for (stops, end) in amounts(at: start).filter(\.hasUnit).map({ ($0.stops, start + $0.count) }) + Self.some.filter({ words[start...].starts(with: $0.words) }).map({ ($0.stops, start + $0.words.count) }) {
                for (way, last) in ways(end, Self.after) { add(way, setting, stops, to: last) }
            }
            for (way, end) in ways(start, Self.after) {
                add(way, setting, 1, to: end, cost: 1.3)
                let next = pass(end, ["by"])
                for amount in amounts(at: next) { add(way, setting, amount.stops, to: next + amount.count, cost: amount.hasUnit ? 1 : 1.3) }
            }
        }
        // "raise the ISO by a stop", "bump it up a third", "open up one stop", "brighten the picture a little"
        for (way, end) in ways(place, Self.verbs) {
            let start = pass(end, Self.objects), targets = setting(at: start).filter { $0.setting != .kelvin }.map { (CameraSetting?.some($0.setting), start + $0.count) }
            for (setting, from) in targets + [(nil, end), (nil, start)] {
                let next = pass(from, ["up", "down", "by"])
                // "up" and "down" alone could mean anything.
                let isClear = setting != nil || ![.up, .down].contains(way)
                if isClear, setting != nil || way.setting == nil || end - place == 2 { add(way, setting, way == .brighter || way == .darker ? 1.0 / 3 : 1, to: from, cost: 1.4) }
                for at in Set([from, next]) {
                    for amount in amounts(at: at) where amount.hasUnit || isClear || isAddressed && at == next && from > end { add(way, setting, amount.stops, to: at + amount.count, cost: amount.hasUnit ? 1 : 1.5) }
                    guard at < words.count, isClear || from > end else { continue }
                    for few in Self.some where words[at...].starts(with: few.words) { add(way, setting, few.stops, to: at + few.words.count) }
                }
            }
        }
        return all
    }

    /// "a bit warmer", "much cooler"
    private func warmth(_ place: Int) -> [Match] {
        let few = Self.some.filter { words[place...].starts(with: $0.words) }.max { $0.words.count < $1.words.count }, next = place + (few?.words.count ?? 0)
        let ways: [([String], Double)] = [(["warmer"], 1), (["cooler"], -1), (["colder"], -1), (["warm", "it", "up"], 1), (["cool", "it", "down"], -1), (["bluer"], -1)]
        return ways.filter { next < words.count && words[next...].starts(with: $0.0) }.map {
            Match(commands: [.warmth($0.1 * (few.map { $0.stops < 1 ? 200 : 1000 } ?? 400))], count: next - place + $0.0.count)
        }
    }

    // MARK: Values that cameras have

    private static let usual: [CameraSetting: Set<Double>] = [
        .shutterSpeed: [8000, 6400, 6000, 5000, 4000, 3200, 3000, 2500, 2000, 1600, 1500, 1250, 1000, 800, 750, 640, 500, 400, 350, 320, 250, 200, 180, 160, 125, 100, 90, 80, 60, 50, 45, 40, 30, 25, 20, 15, 13, 10, 8, 6, 5, 4, 3, 2, 1],
        .aperture: [1, 1.1, 1.2, 1.4, 1.6, 1.7, 1.8, 2, 2.2, 2.4, 2.5, 2.8, 3.2, 3.3, 3.5, 4, 4.5, 4.8, 5, 5.6, 6.3, 6.7, 7.1, 8, 9, 9.5, 10, 11, 13, 14, 16, 18, 19, 20, 22, 25, 27, 29, 32],
        .iso: [50, 100, 125, 160, 200, 250, 320, 400, 500, 640, 800, 1000, 1250, 1600, 2000, 2500, 3200, 4000, 5000, 6400, 8000, 10000, 12800, 16000, 20000, 25600, 32000, 40000, 51200, 64000, 80000, 102_400],
    ]

    private static func isUsual(_ value: Double, _ setting: CameraSetting) -> Bool {
        setting == .kelvin ? value.truncatingRemainder(dividingBy: 100) == 0 : usual[setting]?.contains { abs($0 - value) < 0.001 } ?? true
    }

    private static func text(_ value: Double) -> String {
        let rounded = (value * 100).rounded() / 100
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
    }

    // MARK: From text to words

    /// "To stops" and "for stars" are how a Mac may write it down.
    private static func heard(_ words: ArraySlice<String>) -> ArraySlice<String> {
        guard let first = words.first, let number = ["to": "two", "too": "two", "for": "four", "won": "one"][first] else { return words }
        return ArraySlice([number] + words.dropFirst())
    }

    /// "ISO for hundred"
    private static func heard(_ words: ArraySlice<String>, as setting: CameraSetting) -> ArraySlice<String> {
        setting == .iso && ["hundred", "thousand"].contains(words.dropFirst().first ?? "") ? heard(words) : words
    }

    /// What the Mac runs together.
    private static let run = ["stopup": ["stop", "up"], "stopdown": ["stop", "down"], "stopsup": ["stops", "up"], "stopsdown": ["stops", "down"], "fh": ["f8"], "nevermind": ["never", "mind"], "autofocus": ["autofocus"]]

    /// How numbers and units are written, brought into one form.
    private static let forms: [(String, String)] = [
        // How the Mac writes down what it did not quite hear.
        (#"\b(wide|why|white|light|right|wife) balanced?\b"#, "white balance"), (#"\b(niso|dyso|dizo|diso|isot|isos)\b"#, "iso"), (#"\bi saw (?=\d)"#, "iso "), (#"\biso ?(lato|auto)\b"#, "iso auto"),
        (#"\bstop(s?) ?(writer|rider|bridger|righter)\b"#, "stop$1 brighter"), (#"\bstop(s?) ?(marker|barker)\b"#, "stop$1 darker"), (#"\ba big (?=warmer|cooler|brighter|darker)"#, "a bit "),
        (#"\b(raise|open|mark|lower|increase|reduce)e?d (?=the|up|it|that)"#, "$1 "),
        (#"\bf ?2(h|\.a|\.h)\b"#, "f2.8"), (#"\b(next|new) (step|sat|seth|sets)\b"#, "$1 set"), (#"(?<!there )(?<!see )(?<!any )\b(for )?(some hair|come pair|some pair|come pear|compere)[.!?]?$"#, "compare"), (#"\bf(h|a|as)\b"#, "f8"), (#"\b2nd\b"#, "second"), (#"\bone\.(?=\d)"#, "1."), (#"(?<=\d)\.one\b"#, ".1"), (#"\+\s?(?=[a-z])"#, "plus "),
        (#"\b(up|down) to (\d+\.?\d*)s\b"#, "$1 to $2"),
        // "one two-fiftieth" and "one 100 of a second"
        (#"\b(?:1|one) (?:to|2|two) 50(?=th|\b)"#, "1 250"), (#"\b(?:one|1) (\d{2,5})(?:th|s)?(?= of a)"#, "1/$1"), (#"\bone (?=\d+(?:th|rd|nd|st)\b)"#, "1 "),
        (#"\b(\d{2,})s(?= of a)"#, "$1th"), (#"\b(\d{3,})s\b"#, "$1th"),
        ("[\u{2018}\u{2019}]", "'"), ("[\u{2212}\u{2013}\u{2014}]", "-"), ("½", " 1/2"), ("⅓", " 1/3"), ("⅔", " 2/3"),
        // "1,600", but not "f2.8,400" and "400,100th"
        (#"(?<![\d.])(\d{1,3}),(\d{3})(?![\da-z])"#, "$1$2"),
        (#"(?<=\d),(?=\d)"#, ", "), (#"(\d)\s*/\s*(\d)"#, "$1/$2"), (#"\bf\s*/\s*(\d)"#, "f$1"), (#"\bf-(?=\d)"#, "f"),
        (#"\bi\.?\s?s\.?\s?o\b\.?[-\s]*"#, "iso "), (#"\biso(?=\d)"#, "iso "), (#"(\d)(?=iso\b)"#, "$1 "),
        // "ISO 4001/100" and "f2.81/100": the one belongs to the time.
        (#"\b(iso [1-9]\d*00)1/(\d)"#, "$1 1/$2"), (#"\b(f ?\d\.\d)1/(\d)"#, "$1 1/$2"),
        (#"(\d)\s+(th|ths|st|nd|rd)\b"#, "$1$2"), (#"(\d)(k|s|sec|secs)\b"#, "$1 $2"),
        (#"(^|\s)-\s?(?=\d)"#, "$1minus "), (#"(^|\s)\+\s?(?=\d)"#, "$1plus "),
    ]

    /// Lower case, without marks between sentences. "2.8" and "1/250" stay whole.
    static func words(in text: String) -> [Word] {
        let plain = forms.reduce(text.lowercased()) { $0.replacingOccurrences(of: $1.0, with: $1.1, options: .regularExpression) }
        var all: [Word] = [], last: Substring = ""
        for piece in plain.split(whereSeparator: \.isWhitespace) {
            // After a breath in "ISO, eight hundred" the Mac writes "ISO 800. 800." or "ISO 800 800." With a comma, both are meant.
            defer { last = piece }
            let before = last.dropLast(last.last == "." ? 1 : 0)
            if before.count > 1, before.allSatisfy(\.isNumber), piece.dropLast(piece.last == "." ? 1 : 0) == before {
                if piece.last == ".", !all.isEmpty { all[all.count - 1].endsClause = true }
                continue
            }
            let bare = piece.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?\"'()-\u{2026}\u{201C}\u{201D}"))
            let isEnd = piece.last.map { ".,;:!?\u{2026}".contains($0) } ?? false
            guard !bare.isEmpty else {
                if isEnd, !all.isEmpty { all[all.count - 1].endsClause = true }
                continue
            }
            // "two-stop" and "f-stop" are two words here; numbers such as "twenty-five" stay one.
            let parts = run[bare] ?? (bare.contains("-") && bare.contains("stop") ? bare.split(separator: "-").map(String.init) : [bare])
            all += parts.map { Word(text: $0) }
            if isEnd { all[all.count - 1].endsClause = true }
        }
        return all
    }
}
