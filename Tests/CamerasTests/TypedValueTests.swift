import Cameras
import Testing

@Suite struct TypedValueTests {
    private let speeds = [SettingValue("2\"", amount: 2), SettingValue("1\"", amount: 1), SettingValue("0\"5", amount: 0.5),
                          SettingValue("1/60", amount: 1.0 / 60), SettingValue("1/250", amount: 1.0 / 250)]
    private let apertures = [SettingValue("f/2.8", amount: 2.8), SettingValue("f/5.6", amount: 5.6)]
    private let sensitivities = [SettingValue("Auto"), SettingValue("100", amount: 100), SettingValue("6400", amount: 6400)]

    @Test(arguments: [("1/250", "1/250"), ("250", "1/250"), ("60", "1/60"), ("2s", "2\""), ("2\"", "2\""), ("1", "1\""), ("0.5", "0\"5"), ("0,4", "0\"5")])
    func readsSpeeds(text: String, name: String) { #expect(speeds.typed(text, in: .shutterSpeed)?.name == name) }

    @Test(arguments: [("2.8", "f/2.8"), ("f2.8", "f/2.8"), ("f/5.6", "f/5.6"), ("f/6", "f/5.6")])
    func readsApertures(text: String, name: String) { #expect(apertures.typed(text, in: .aperture)?.name == name) }

    @Test func readsTheRest() {
        #expect(sensitivities.typed("auto", in: .iso)?.name == "Auto")
        #expect(sensitivities.typed("au", in: .iso)?.name == "Auto")
        #expect(sensitivities.typed("6000", in: .iso)?.name == "6400")
        let kelvin = [SettingValue("5200 K", amount: 5200), SettingValue("5600 K", amount: 5600)]
        #expect(kelvin.typed("5600k", in: .kelvin)?.name == "5600 K")
        let stops = [SettingValue("-1.3", amount: -4.0 / 3), SettingValue("0", amount: 0), SettingValue("+1", amount: 1)]
        #expect(stops.typed("-1.3", in: .exposureCompensation)?.name == "-1.3")
        #expect(stops.typed("1", in: .exposureCompensation)?.name == "+1")
        for text in ["", "  ", "/", "zebra", "1/0", "1/2/3"] { #expect(speeds.typed(text, in: .shutterSpeed) == nil) }
    }
}
