import Cameras
import Testing

@Suite struct PhotoFormatTests {
    private let offered = ["Large Fine JPEG", "Small 2 JPEG", "RAW + Large Fine", "RAW + Small 2", "cRAW + Large Fine", "cRAW + Small 2", "RAW", "cRAW"]
        .map { SettingValue($0) }

    @Test func splitsAQuality() {
        let both = PhotoFormat(SettingValue("cRAW + Large Fine"))
        #expect(both.raw == "cRAW" && both.jpeg == "Large Fine" && both.name == "cRAW + Large Fine")
        #expect(PhotoFormat(SettingValue("Small 2 JPEG")).jpeg == "Small 2")
        #expect(PhotoFormat(SettingValue("Small 2 JPEG")).name == "Small 2 JPEG")
        #expect(PhotoFormat.raws(in: offered) == ["RAW", "cRAW"])
        #expect(PhotoFormat.jpegs(in: offered) == ["Large Fine", "Small 2"])
    }

    @Test func changesOneFileAndKeepsTheOther() {
        let both = PhotoFormat(SettingValue("RAW + Small 2"))
        #expect(both.with(raw: "cRAW", in: offered)?.name == "cRAW + Small 2")
        #expect(both.with(raw: nil, in: offered)?.name == "Small 2 JPEG")
        #expect(both.with(jpeg: nil, in: offered)?.name == "RAW")
    }

    @Test func neverDropsTheRawUnnoticed() {
        let few = ["Large Fine JPEG", "Small 2 JPEG", "RAW + Large Fine", "RAW"].map { SettingValue($0) }
        #expect(PhotoFormat(SettingValue("RAW + Large Fine")).with(jpeg: "Small 2", in: few) == nil)
        #expect(PhotoFormat(SettingValue("Small 2 JPEG")).with(raw: "RAW", in: few)?.name == "RAW + Large Fine")
    }

    @Test func alwaysLeavesOneFile() {
        #expect(PhotoFormat(SettingValue("RAW")).with(raw: nil, in: offered)?.name == "Large Fine JPEG")
        #expect(PhotoFormat(SettingValue("Small 2 JPEG")).with(jpeg: nil, in: offered)?.name == "RAW")
    }
}
