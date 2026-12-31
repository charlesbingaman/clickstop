import Cameras
import Shortcuts

/// Whole phrases that mean one certain thing, because a photographer says them that way. Names and their other words are looked for by
/// how well they fit. These are not: "manual focus" is never the mode M and a focus.
enum Phrases {
    static let commands: [KeyCommand: [String]] = [
        .takeWithoutFocus: ["shoot without focusing", "take photo without focus", "take photo without autofocus", "shoot without autofocus"],
        .focusBeforeShot: ["autofocus before shot", "autofocus before each shot", "focus before shooting", "focus before every shot"],
        .recordMovie: ["video", "record video", "movie", "film"],
        .newestPhoto: ["open last photo", "show last photo", "open latest photo", "last photo taken", "show newest", "review last photo", "check last shot", "show last shot"],
        .liveView: ["close photo", "close this photo"],
        .zoom: ["zoom to 100%", "zoom 100%", "100 percent", "zoom to 100 percent", "actual size", "pixel peep", "magnify"],
        .rotateRight: ["rotate", "rotate live view", "turn live view", "rotate photo", "rotate this photo", "rotate clockwise", "rotate 90"],
        .rotateLeft: ["rotate counterclockwise", "rotate anticlockwise"],
        .histogram: ["levels", "histograms"],
        .highlights: ["zebra", "zebras", "zebra stripes", "blinkies", "clipping", "clipping warning", "highlight warning", "highlight alert", "highlight clipping", "exposure warning", "overexposure warning", "blown out highlights"],
        .shadows: ["shadow clipping", "shadow warning", "crushed blacks", "crushed shadows"],
        .falseColor: ["false colour", "false colors", "exposure map"],
        .mono: ["black and white", "black and white preview", "b&w", "monochrome preview", "grayscale", "greyscale"],
        .peaking: ["peaking", "focus highlighting"],
        .focusAreas: ["af points", "focus boxes", "autofocus points", "af boxes"],
        .overlays: ["grid", "grids", "guides", "guide lines", "overlays", "lines", "composition lines", "composition grid"],
        .pictureOverlay: ["overlay picture", "picture overlay", "image overlay", "photo overlay", "onion skin", "ghost image", "layout overlay"],
        .mirror: ["mirror live view", "flip live view", "flip image", "flip horizontally", "mirror image", "mirror picture", "selfie view"],
        .ownLines: ["add guide line", "add line", "add guide", "draw line", "draw guide line", "add guideline", "own lines", "edit guide lines", "edit lines"],
        .focusControls: ["focus bar", "focus slider", "move focus", "move lens", "focus by hand"],
        .focusNearer: ["focus closer", "move focus closer", "move focus nearer", "move focus forward", "focus little closer", "focus bit closer", "bring focus closer"],
        .focusFarther: ["focus further", "focus further back", "move focus back", "move focus back little", "move focus further", "move focus farther", "focus back little", "focus bit further", "push focus back"],
        .focusMuchNearer: ["focus much closer", "focus lot closer"], .focusMuchFarther: ["focus much further", "focus lot further"],
        .depth: ["depth of field", "dof preview", "show depth of field", "preview depth of field", "stop down preview"],
        .resetExposure: ["set everything to auto", "everything to auto", "everything on auto", "all auto", "full auto", "reset exposure", "auto exposure", "exposure auto", "auto everything"],
        .neutral: ["pick white balance from picture", "pick white balance", "white balance picker", "white balance eyedropper", "eyedropper", "custom white balance", "set white balance from gray card", "set white balance from grey card", "gray card", "grey card", "neutral picker"],
        .cameraSettings: ["camera settings", "all settings of camera", "camera menu", "menu", "image settings"],
        .customizeControls: ["customize dials", "customise dials", "add dial", "add button", "remove dial", "change dials", "choose dials", "edit dials", "edit controls", "customize controls", "arrange controls"],
        .allControls: ["more controls", "advanced controls", "advanced mode", "expert mode", "every control", "full controls"],
        .firstPhoto: ["go to first photo", "jump to first photo", "to start"], .lastPhoto: ["go to last photo", "jump to end"],
        .nextUnrated: ["next unrated", "go to next unrated photo", "next unjudged photo"],
        .compare: ["compare", "compare photos", "compare two photos", "compare last two", "compare last two photos", "compare with last photo", "side by side", "split view"],
        .combine: ["preview stack", "preview focus stack", "preview hdr", "preview bracket", "combine photos", "merge photos", "focus stack preview", "hdr preview", "check stack"],
        .keepOnly: ["keep only this", "keep only this one", "reject others", "reject rest", "best of group"],
        .draw: ["draw", "annotate", "annotate photo", "mark up", "markup", "write on photo", "draw on this"],
        .closeUps: ["faces", "check eyes", "check faces", "show faces", "face close-ups", "zoom on faces"],
        .photoInfo: ["photo details", "metadata", "exif", "shooting info", "shooting data", "camera info"],
        .layOver: ["use this photo as overlay", "use this as overlay", "overlay this photo", "lay this over live view"],
        .sendToLightroom: ["lightroom", "send to lr", "add to lightroom", "open in lightroom", "import to lightroom", "send photo to lightroom", "send this to lightroom", "push to lightroom"],
        .clientPreview: ["remove background", "cut out product", "clean background", "client preview"],
        .editMarkingButtons: ["edit marking buttons", "customize marking buttons", "change rating buttons"],
        .reject: ["delete", "delete photo", "delete this", "delete this photo", "trash", "trash this"],
        .clearMarks: ["remove rating", "clear rating", "unflag", "remove flag", "remove label", "clear label", "remove marks", "reset rating"],
        .newShoot: ["new shoot", "start new shoot", "create new shoot", "new session", "new project", "new job", "start shoot", "create shoot"],
        .changeSet: ["change set", "switch set", "other set", "choose set"],
        .barcodes: ["scan barcode", "scan barcodes", "barcode scanner", "read barcodes", "qr codes"],
        .shoot: ["go to live view", "shooting screen", "back to shoot", "back to shooting", "go back to shooting", "tether"],
        .library: ["all photos", "show library", "open library", "browse photos", "gallery", "catalog", "photos"],
        .findPhotos: ["search photos", "search", "find photo", "find", "search library"],
        .saveSearch: ["save search", "save filter", "smart album", "new smart album", "smart collection"],
        .largerPhotos: ["bigger photos", "bigger thumbnails", "larger thumbnails"], .smallerPhotos: ["smaller thumbnails", "more photos per row"],
        .export: ["share", "share photo", "share this photo", "save as jpeg", "export photo", "export photos", "export this photo", "export picks", "deliver photos", "export selection"],
        .copyToFolder: ["copy to folder", "copy picks to folder", "copy photos", "copy picks"],
        .showInFinder: ["where are my photos", "where are my files", "where are my raw files", "where are photos saved", "where is this photo", "open folder", "open shoot folder", "reveal in finder", "show file", "show files", "finder"],
        .addFolder: ["add folder", "open folder of photos", "add photos"],
        .importPhotos: ["import", "import card", "import from card", "import from memory card", "import from sd card", "import from camera", "ingest", "copy card", "download photos from camera", "download card", "offload card"],
        .useReference: ["use as reference", "set reference", "set as reference", "make reference", "this is reference", "hero shot"],
        .flipReference: ["compare with reference", "compare to reference", "show reference", "before after", "toggle reference"],
        .adjust: ["adjust", "adjust photo", "edit", "edit photo", "edit this photo", "develop", "develop photo", "adjustments", "photo adjustments", "develop panel", "sliders"],
        .crop: ["crop", "crop photo", "crop picture", "crop image", "crop this", "crop this photo", "crop tool", "trim photo"],
        .showOriginal: ["show original", "original", "show original photo", "show photo without adjustments", "before", "before and after adjustments"],
        .findFlaws: ["check for dust", "find dust", "look for dust", "check for flaws", "find flaws", "check for hair"],
        .voice: ["listen", "listen to me", "voice", "voice commands", "talk to camera", "microphone"],
        .onSet: ["choose microphone", "change microphone", "which microphone", "microphone settings", "set watch settings"],
        .watchSet: ["set watch", "watch continuity", "continuity check"],
        .inspector: ["side panel", "add caption", "caption", "captions", "copyright", "add copyright", "add keywords", "keywords", "edit caption", "edit photo info", "iptc"],
        .clientDisplay: ["second screen", "second display", "external display", "external monitor", "client screen", "client monitor", "show on tv", "projector"],
        .shareWithClient: ["client page", "client web page", "client link", "share link", "share with client", "ipad for client", "client ipad", "send link to client", "let client choose"],
        .phoneRemote: ["control from phone", "phone remote", "remote control", "use my phone", "use my iphone", "use my ipad", "control from ipad", "iphone remote", "phone"],
        .wireless: ["wifi", "connect wifi", "connect over wifi", "connect wirelessly", "wireless", "pair camera", "pair with camera", "connect camera"],
        .nightMode: ["red screen", "astro mode", "dark room mode"],
        .help: ["shortcuts", "keyboard shortcuts", "show shortcuts", "hotkeys", "show keyboard shortcuts"],
        .activityLog: ["log", "what happened", "show errors", "errors"],
        .manual: ["help", "manual", "user guide", "documentation", "instructions"],
        .tour: ["tour", "tutorial", "show me around", "teach me", "getting started", "learn clickstop"],
        .saveSetup: ["save setup", "save this setup", "save settings", "save preset", "new preset", "save these settings", "save current settings", "new setup", "create preset"],
    ]

    /// Some names say by themselves that something is to be off.
    static let turningOff: [KeyCommand: [String]] = [
        .allControls: ["simple mode", "simple screen", "simple view", "fewer controls", "fewer buttons", "fewer dials", "less controls", "hide controls", "basic mode", "beginner mode", "simplify", "make it simple"],
        .mono: ["in color", "in colour", "back to color", "back to colour", "show colors"], .focusBeforeShot: ["shoot without autofocus always", "never autofocus", "back button focus"],
    ]

    /// How a list of values is asked for by words that no camera writes. Each choice is a list of parts that a name must have; "!" is one that
    /// it must not have, and "=" is the whole name. The first that the camera offers counts.
    struct Value: Sendable {
        let setting: CameraSetting
        let says: [String]
        let picks: [String]
        /// How the camera's own switch is turned, for "silent shutter on".
        init(_ setting: CameraSetting, _ says: [String], _ picks: [String]) { (self.setting, self.says, self.picks) = (setting, says, picks) }

        func pick(from offered: [SettingValue]) -> SettingValue? {
            for pick in picks {
                let parts = pick.split(separator: " ").map(String.init)
                let found = offered.first { value in
                    let name = value.name.lowercased()
                    return parts.allSatisfy { part in part.hasPrefix("=") ? name == part.dropFirst().replacingOccurrences(of: "_", with: " ") : part.hasPrefix("!") ? !name.contains(part.dropFirst()) : name.contains(part) }
                }
                if let found { return found }
            }
            return nil
        }
    }

    static let values: [Value] = [
        .init(.quality, ["raw", "raw only", "only raw", "shoot raw", "shoot in raw", "just raw", "full raw", "uncompressed raw", "switch to raw"], ["=raw", "raw !craw !+"]),
        .init(.quality, ["craw", "compressed raw", "small raw", "c-raw", "compact raw"], ["=craw", "craw !+", "sraw !+", "mraw !+", "compressed !+"]),
        .init(.quality, ["raw plus jpeg", "raw and jpeg", "raw jpeg", "raw jpg", "raw plus jpg", "raw and jpg", "shoot raw and jpeg", "shoot raw plus jpeg", "jpeg and raw", "jpeg plus raw", "raw with jpeg", "both raw and jpeg"], ["raw + large fine !craw !mraw !sraw !heif", "raw + !craw !mraw !sraw !heif", "raw + !heif"]),
        .init(.quality, ["jpeg", "jpg", "jpeg only", "jpg only", "only jpeg", "just jpeg", "shoot jpeg", "shoot in jpeg", "shoot jpg", "no raw", "large jpeg", "fine jpeg"], ["jpeg large fine !raw", "jpeg large !raw", "jpeg !raw"]),
        .init(.quality, ["small jpeg", "small jpeg only"], ["jpeg small !raw"]),
        .init(.quality, ["heif", "heic", "shoot heif", "heif only"], ["heif large !raw", "heif !raw", "heif"]),
        .init(.drive, ["burst", "burst mode", "burst shooting", "continuous", "continuous shooting", "continuous drive", "rapid fire", "machine gun", "sports mode", "fast burst", "high speed burst", "high speed", "high speed continuous", "continuous high"], ["=continuous_high", "high continuous !silent !+", "high continuous", "continuous !low", "continuous"]),
        .init(.drive, ["fastest burst", "maximum speed", "highest speed", "continuous high plus"], ["high+", "high continuous !silent", "continuous"]),
        .init(.drive, ["low speed", "slow burst", "low speed continuous", "continuous low"], ["low continuous !silent", "low continuous"]),
        .init(.drive, ["single shot", "single shots", "single frame", "single shooting", "single shot mode", "single photo mode", "one at a time", "one photo at a time", "burst off", "no burst", "turn off burst", "stop burst"], ["=single", "single !silent", "single"]),
        .init(.focusMode, ["manual focus", "mf", "af off", "autofocus off", "turn off autofocus", "no autofocus", "disable autofocus", "focus manually", "switch to manual focus"], ["manual", "=mf"]),
        .init(.focusMode, ["autofocus", "autofocus on", "af on", "af", "turn on autofocus", "back to autofocus", "single af", "one shot", "one shot af", "one-shot af", "af-s", "single autofocus", "switch to autofocus"], ["one shot", "one-shot", "single", "!manual !mf"]),
        .init(.focusMode, ["servo", "servo af", "ai servo", "continuous af", "continuous autofocus", "af-c", "tracking af", "focus tracking", "track subject", "follow focus", "servo on"], ["servo !focus", "servo", "continuous"]),
        .init(.focusMode, ["servo off"], ["one shot", "one-shot", "single"]),
        .init(.focusArea, ["eye af", "eye focus", "eye tracking", "eye autofocus", "face af", "face tracking", "face detection", "face detect", "focus on face", "focus on eyes", "focus on faces", "track faces", "track face", "subject tracking", "people tracking", "eye detection"], ["face", "eye", "track"]),
        .init(.focusArea, ["single point", "single point af", "one point", "one point af", "1 point", "1 point af", "single focus point"], ["1 point", "1-point", "single"]),
        .init(.focusArea, ["spot af", "spot focus", "small focus point", "pinpoint focus"], ["spot"]),
        .init(.focusArea, ["zone af", "zone focus", "large zone"], ["zone"]),
        .init(.metering, ["spot metering", "spot meter", "meter spot"], ["spot"]),
        .init(.metering, ["evaluative", "evaluative metering", "matrix metering", "multi metering", "whole frame metering"], ["evaluative", "multi", "matrix"]),
        .init(.metering, ["center weighted", "center weighted metering", "centre weighted metering", "average metering"], ["center average", "center", "average"]),
        .init(.metering, ["partial metering"], ["partial"]),
        .init(.shutterType, ["electronic shutter", "full electronic shutter", "e-shutter"], ["=electronic", "electronic !1st !first"]),
        .init(.shutterType, ["mechanical shutter", "mechanical"], ["mechanical"]),
        .init(.shutterType, ["electronic first curtain", "first curtain", "efcs", "electronic 1st curtain"], ["1st", "first"]),
        .init(.silentShutter, ["silent shutter on", "silent shutter", "silent mode", "quiet shutter", "silent", "shoot silently", "turn on silent shutter", "turn on silent mode", "quiet mode", "no shutter sound", "shutter sound off"], ["=on"]),
        .init(.silentShutter, ["silent shutter off", "turn off silent shutter", "silent mode off", "turn off silent mode", "shutter sound on"], ["=off"]),
        .init(.whiteBalance, ["sunny", "sunlight", "daylight balance"], ["daylight"]), .init(.whiteBalance, ["indoor light", "incandescent", "tungsten light", "light bulb"], ["tungsten"]),
        .init(.whiteBalance, ["overcast"], ["cloudy"]), .init(.whiteBalance, ["strobe", "strobes", "studio flash", "flash white balance"], ["flash"]),
        .init(.pictureStyle, ["shoot in black and white", "black and white picture style", "monochrome style"], ["monochrome"]),
    ]
}
