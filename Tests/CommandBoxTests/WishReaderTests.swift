import Assist
import Cameras
@testable import CommandBox
import Shoots
import Shortcuts
import Testing

@Suite struct WishReaderTests {
    private func series(_ text: String) -> SeriesPlan? {
        guard case .series(let plan)? = WishReader.read(text).wishes.first, WishReader.read(text).wishes.count == 1, WishReader.read(text).isWhole else { return nil }
        return plan
    }

    @Test(arguments: ["focus stack, front to back", "Focus stack front to back", "take a focus stack from front to back", "stack from near to far", "focus stacking, foreground to background"])
    func stacksFromFrontToBack(_ text: String) throws {
        let plan = try #require(series(text))
        #expect(plan.shot == .stack && plan.stackDirection == .far && plan.stackCount == 10 && plan.rounds == 1)
    }

    @Test func readsAStackInDetail() throws {
        for text in ["focus stack, back to front, 25 photos, medium steps", "stack 25 shots back to front in medium steps", "25 photo focus stack, medium steps, far to near", "focus stack of 25, medium steps, back to front"] {
            let plan = try #require(series(text), "\(text)")
            #expect(plan.stackCount == 25 && plan.stackStep == .medium && plan.stackDirection == .near, "\(text)")
        }
        #expect(series("focus stack 20 photos, 3 steps apart")?.stackSpacing == 3)
        #expect(series("stack 20")?.stackCount == 20)
        #expect(series("stack twenty photos front to back")?.stackCount == 20)
    }

    @Test func readsBrackets() throws {
        for text in ["bracket 5 shots one stop apart", "bracket 5 photos, 1 stop", "5 shot bracket one stop apart", "exposure bracket of 5, a stop each", "bracket 5"] {
            let plan = try #require(series(text), "\(text)")
            #expect(plan.shot == .bracket && plan.bracketCount == 5 && abs(plan.bracketStops - 1) < 0.01, "\(text)")
        }
        #expect(series("hdr")?.bracketCount == 3)
        #expect(series("bracket plus minus 2 stops")?.bracketStops == 2)
        #expect(abs((series("bracket 3 shots a third of a stop apart")?.bracketStops ?? 0) - 1.0 / 3) < 0.01)
        #expect(series("bracket by aperture")?.bracketSetting == .aperture)
        #expect(series("iso bracket 3 photos")?.bracketSetting == .iso)
        // Always odd, and the line says so.
        #expect(series("bracket 4")?.bracketCount == 5)
    }

    @Test func readsTimes() throws {
        let hour = try #require(series("a photo every 10 seconds for an hour"))
        #expect(hour.shot == .single && hour.interval == 10 && hour.rounds == 361)
        #expect(series("take 100 photos every 5 seconds").map { [$0.rounds, Int($0.interval)] } == [100, 5])
        #expect(series("timelapse every 2 seconds until I stop").map { [$0.rounds, Int($0.interval)] } == [0, 2])
        #expect(series("time lapse, 200 frames, every 3 seconds").map { [$0.rounds, Int($0.interval)] } == [200, 3])
        #expect(series("take a photo every minute")?.interval == 60)
        #expect(series("take a photo in 10 seconds").map { [$0.rounds, Int($0.delay)] } == [1, 10])
        #expect(series("10 second timer")?.delay == 10 && series("self timer")?.delay == 10 && series("self-timer 5 seconds")?.delay == 5)
        #expect(series("bulb 2 minutes")?.bulbSeconds == 120 && series("90 second exposure")?.bulbSeconds == 90 && series("long exposure for 45 seconds")?.bulbSeconds == 45)
        #expect(series("focus stack every 10 minutes, 6 times").map { [$0.rounds, Int($0.interval)] } == [6, 600])
    }

    /// Something in it is not clear, so nothing may start by itself.
    @Test(arguments: ["focus stack the cups", "stack the chairs", "bracket the shelf", "every photo", "stack 5000 photos", "bracket 40", "front to back", "timer problems", "small steps", "in 10 seconds"])
    func startsNoSeriesByMistake(_ text: String) {
        #expect(!WishReader.read(text).wishes.contains { if case .series = $0 { WishReader.read(text).isWhole } else { false } })
    }

    @Test func readsSeveralThingsInOrder() throws {
        let all = WishReader.read("f8, ISO 100, hide the grid and stack 20 photos front to back")
        #expect(all.isWhole)
        #expect(all.wishes.count == 3, "\(all)")
        #expect(all.wishes.first == .orders([.change(.aperture, "8"), .change(.iso, "100")]))
        #expect(all.wishes.dropFirst().first == .turn(.overlays, false))
        #expect(WishReader.read("f8 iso 100 focus stack front to back").wishes.count == 2)
        #expect(WishReader.read("manual mode, f11, 1/60 then bracket 3 shots 2 stops apart").wishes.count == 2)
        #expect(WishReader.read("turn on focus peaking and turn off the histogram").wishes == [.turn(.peaking, true), .turn(.histogram, false)])
        // One sentence as voice control reads it stays one.
        #expect(WishReader.read("f8, ISO 100 and take a photo").wishes == [.orders([.change(.aperture, "8"), .change(.iso, "100"), .shoot])])
    }

    @Test func namesWhatItLeavesOut() {
        let some = WishReader.read("f8 iso 100 with extra sparkle")
        #expect(!some.isWhole && !some.unclear.isEmpty && some.wishes == [.orders([.change(.aperture, "8"), .change(.iso, "100")])], "\(some)")
        #expect(WishReader.read("make me a sandwich").wishes.isEmpty)
    }

    @Test func keepsNamesAsTheyAreTyped() {
        #expect(WishReader.read("new shoot Smith & Jones, summer").wishes == [.newShoot("Smith & Jones, summer")])
        #expect(WishReader.read("Start a new shoot called iPhone cases, f8, ISO 100").wishes == [.newShoot("iPhone cases"), .orders([.change(.aperture, "8"), .change(.iso, "100")])])
        #expect(WishReader.read("new shoot").wishes == [.command(.newShoot)] && WishReader.read("new shoot called").wishes.isEmpty)
        #expect(WishReader.read("next set called LG TV").wishes == [.orders([.nextSet("LG TV")])])
    }

    @Test func findsPhotos() {
        for (text, search) in ["show my picks": "is:pick", "picks": "is:pick", "show rejected photos": "is:reject", "photos with 4 stars or more": "stars>=4", "find 5 star photos": "stars:5", "show photos with red label": "color:red",
                               "find red dress": "red dress", "search for iso>800": "iso>800", "find photos of cups": "cups", "show me the unrated photos": "is:unrated", "at least 3 stars": "stars>=3"] {
            #expect(WishReader.read(text).wishes == [.find(search)], "\(text): \(WishReader.read(text))")
        }
        // These are for one photo.
        #expect(WishReader.read("4 stars").wishes == [.orders([.act(.stars(4))])] && WishReader.read("pick").wishes == [.orders([.act(.flag(.pick))])])
        #expect(WishReader.read("find dust").wishes == [.command(.findFlaws)])
        #expect(WishReader.read("show the last photo").wishes == [.command(.newestPhoto)])
    }

    @Test func turnsOnAndOff() {
        for (text, wish) in ["turn on focus peaking": Wish.turn(.peaking, true), "peaking off": .turn(.peaking, false), "hide the histogram": .turn(.histogram, false), "show grid lines": .turn(.overlays, true), "no grid": .turn(.overlays, false),
                             "enable false color": .turn(.falseColor, true), "zebra on": .turn(.highlights, true), "turn off night mode": .turn(.nightMode, false), "switch on voice control": .turn(.voice, true)] {
            #expect(WishReader.read(text).wishes == [wish], "\(text): \(WishReader.read(text))")
        }
    }

    @Test func saysWhatASeriesWillDo() throws {
        #expect(SeriesWords.words(for: try #require(series("focus stack, 20 photos"))) == "Focus stack, 20 photos, near to far, small steps")
        #expect(SeriesWords.words(for: try #require(series("a photo every 10 seconds for an hour"))) == "361 photos every 10 seconds")
        #expect(SeriesWords.words(for: try #require(series("a photo every second until I stop"))) == "Photos every 1 second, until stopped")
        #expect(SeriesWords.words(for: try #require(series("take a photo in 10 seconds"))) == "1 photo, starts in 10 seconds")
    }
}
