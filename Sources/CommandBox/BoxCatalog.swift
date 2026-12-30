import Foundation
import Words

/// What the app can do that has no command, and how photographers ask for it. The app adds what each does and whether it is on.
public struct BoxCatalog: Sendable {
    public struct Item: Sendable {
        public let id: String, title: String, symbol: String, detail: String
        let words: String
        let says: [String]
        public let isSwitch: Bool
        let percent: ClosedRange<Double>?

        init(_ id: String, _ title: String, _ symbol: String, _ detail: String, _ words: String = "", says: [String] = [], isSwitch: Bool = false, percent: ClosedRange<Double>? = nil) {
            (self.id, self.symbol, self.says, self.isSwitch, self.percent) = (id, symbol, says, isSwitch, percent)
            (self.title, self.detail) = (loc(key: title), loc(key: detail))
            self.words = WordTable.shared.isEnglish ? words : "\(title) \(words)"
       
        }

        /// - Parameters:
        ///   - now: added to the name, for what only tells something: "Battery" and "82%".
        ///   - obstacle: why it cannot be done now.
        public func entry(isOn: Bool? = nil, now: String? = nil, obstacle: String? = nil) -> BoxStock.Entry {
            .init(id, now.map { "\(title): \($0)" } ?? title, symbol, detail: detail, words: words, says: says, isOn: isOn, percent: percent, obstacle: obstacle)
        }
    }

    /// By its number: "crop 4:5" is `item("crop 4:5")`.
    public static let items: [String: Item] = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    private static func each(_ names: [String], _ item: (String) -> Item) -> [Item] { names.map(item) }

    public static let all: [Item] = answers + app + photos + library + screen + helpers

    // MARK: Asking

    /// They tell something and change nothing.
    static let answers: [Item] = [
        .init("battery", "Battery", "battery.75percent", "Right Now", "power charge percent left", says: ["battery", "battery level", "camera battery", "how much battery", "how much battery is left", "how much battery left", "how much power is left", "is battery low", "battery status"]),
        .init("card", "Photos Left on the Card", "sdcard", "Right Now", "card space memory room remaining shots", says: ["how many photos left", "how many photos are left", "how many shots left", "photos left", "shots left", "shots remaining", "card space", "space on card", "how full is card", "is card full", "memory card space", "remaining photos"]),
        .init("drive", "Room on the Drive", "internaldrive", "Right Now", "disk space free storage hard ssd", says: ["disk space", "drive space", "free space", "storage", "how much space is left", "how much disk space is left", "hard drive space", "is drive full", "storage left"]),
        .init("count", "Read Shutter Count", "number", "Right Now", "actuations clicks", says: ["shutter count", "what is my shutter count", "what is shutter count", "show shutter count", "actuations", "how many clicks", "how many actuations"]),
        .init("next name", "Next File Name", "textformat.123", "Right Now", "number photo", says: ["next file name", "what is next file name", "next photo name", "what will next photo be called"]),
        .init("exposure", "Exposure Now", "camera.aperture", "Right Now", "current settings values", says: ["current settings", "current exposure", "what are my settings", "what are settings", "what is exposure", "what exposure", "show current settings"]),
        .init("connection", "Connection", "cable.connector", "Right Now", "usb speed cable camera connected", says: ["is camera connected", "connection", "connection speed", "usb speed", "which camera is connected", "what camera", "cable speed"]),
    ]

    // MARK: The app

    static let app: [Item] = [
        .init("settings", "Settings\u{2026}", "gearshape", "Settings", "preferences options", says: ["settings", "app settings", "preferences", "open settings", "clickstop settings"]),
        .init("quit", "Quit Clickstop", "power", "App", "exit close end", says: ["quit", "exit", "quit app", "close app", "quit clickstop"]),
        .init("purchase", "Clickstop Premium\u{2026}", "star", "App", "buy unlock price cost license full version days left restore", says: ["free trial", "trial", "start trial", "start free trial", "buy", "buy clickstop", "buy app", "unlock", "unlock clickstop", "premium", "get premium", "buy premium", "upgrade", "purchase", "full version", "restore purchase", "restore purchases"]),
        .init("full screen", "Full Screen", "arrow.up.left.and.arrow.down.right", "App", "window maximize", says: ["full screen", "fullscreen", "enter full screen", "go full screen", "exit full screen", "exit fullscreen", "leave full screen", "maximize"]),
        .init("toolbar", "Customize Toolbar\u{2026}", "menubar.rectangle", "App", "buttons add remove", says: ["customize toolbar", "customise toolbar", "edit toolbar", "change toolbar"]),
        .init("demo", "Use Demo Camera", "camera.badge.ellipsis", "App", "practice simulated pretend try without", says: ["demo camera", "demo", "practice camera", "try without camera", "simulated camera", "start demo"]),
        .init("setup lightroom", "Set Up Lightroom Classic", "photo.stack", "Lightroom", "plug-in plugin install connect adobe lr", says: ["set up lightroom", "setup lightroom", "connect lightroom", "install lightroom plug-in", "install lightroom plugin", "lightroom plugin", "lightroom plug-in"]),
        .init("open lightroom", "Open Lightroom Classic", "photo.stack", "Lightroom", "adobe lr launch", says: ["launch lightroom", "start lightroom", "open lightroom classic", "open lightroom"]),
        .init("backup", "Second Copy on Another Drive\u{2026}", "externaldrive.badge.plus", "Files", "backup back up duplicate safety mirror external", says: ["backup", "back up", "backups", "second copy", "make second copy", "copy to second drive", "backup drive", "backup to second drive", "back up to external drive", "back up photos", "choose backup drive", "external drive", "copy to external drive"]),
        .init("no backup", "Stop Second Copies", "externaldrive.badge.xmark", "Files", "backup back up", says: ["stop backup", "no backup", "turn off backup", "backup off", "stop second copy", "no second copy", "stop backing up"]),
        .init("movies", "Copy Movies to This Mac", "film", "Files", "videos download transfer", says: ["copy movies", "copy videos", "download movies", "movie copying", "copying movies"], isSwitch: true),
        .init("jpeg only", "Copy Only the JPEG", "doc", "Files", "raw stays on card transfer download pairs", says: ["only copy jpeg", "copy only jpeg", "only copy jpegs", "copy jpeg only", "transfer only jpeg", "only transfer jpeg", "download only jpeg", "leave raw on card", "keep raw on card"], isSwitch: true),
    ]

    // MARK: Photos

    static let photos: [Item] = [
        .init("export AirDrop", "Export with AirDrop", "dot.radiowaves.left.and.right", "Export", "share send iphone", says: ["airdrop", "airdrop this", "airdrop this photo", "airdrop photo", "airdrop photos", "airdrop picks", "send by airdrop", "send with airdrop", "export to airdrop", "send to iphone", "send to my phone", "send to phone"]),
        .init("export Mail", "Export by Mail", "envelope", "Export", "share send email e-mail", says: ["email", "mail", "e-mail", "email this", "email this photo", "email photo", "email photos", "email picks", "mail this photo", "send by mail", "send by email", "export to mail", "send photo by email", "attach to email"]),
        .init("export Messages", "Export by Messages", "message", "Export", "share send imessage text", says: ["message photo", "text photo", "text this photo", "send by message", "send as message", "imessage", "imessage this photo", "export to messages"]),
        .init("export Folder", "Export to a Folder", "folder", "Export", "save desktop disk", says: ["export to folder", "export to desktop", "save to desktop", "save to folder", "export to disk", "save photo to desktop", "save this photo", "save photo"]),
        .init("export small", "Export as Smaller JPEG", "arrow.down.right.and.arrow.up.left", "Export", "web instagram low resolution size", says: ["export small jpeg", "export small jpegs", "export smaller jpeg", "export for web", "export for instagram", "export low res", "export low resolution", "export web size", "save for web"]),
        .init("export full", "Export as Full-Size JPEG", "arrow.up.left.and.arrow.down.right", "Export", "high resolution print", says: ["export as jpeg", "export jpeg", "export jpegs", "export picks as jpeg", "export full jpeg", "export full size", "export full size jpeg", "export full resolution", "export high res", "export for print", "convert to jpeg"]),
        .init("export original", "Export Original Files", "doc.on.doc", "Export", "raw", says: ["export raw", "export raws", "export originals", "export original", "export raw files", "export original files", "send raw files"]),
        .init("look group", "Give Its Group the Same Look", "square.stack.3d.forward.dottedline", "Adjusting", "copy paste sync adjustments apply match", says: ["apply to group", "sync group", "copy adjustments to group", "same look for group", "apply look to group", "sync adjustments to group"]),
        .init("look all", "Give All Photos the Same Look", "photo.stack", "Adjusting", "copy paste sync adjustments apply match everything", says: ["apply to all", "apply to all photos", "sync all", "sync settings", "sync adjustments", "copy adjustments to all", "copy adjustments to all photos", "same look for all", "same look for all photos", "apply adjustments to all photos", "apply look to all photos"]),
        .init("look new", "Give New Photos This Look", "camera.badge.clock", "Adjusting", "copy apply adjustments next capture incoming preset", says: ["use for new photos", "use look for new photos", "use adjustments for new photos", "apply to new photos", "apply look to new photos", "apply adjustments to new photos", "same look for new photos", "apply to next photos"], isSwitch: true),
        .init("look gray", "Pick Something Gray in the Photo", "eyedropper", "Adjusting", "white balance neutral eyedropper color", says: ["pick gray in photo", "pick gray", "pick grey", "neutralize photo", "fix white balance", "fix color cast", "remove color cast"]),
        .init("moves on", "Go On after Marking", "arrow.right.to.line", "Culling", "auto-advance rating stars next", says: ["auto advance", "auto-advance", "advance after rating", "move on after rating", "go to next photo after rating", "advance automatically", "auto next"], isSwitch: true),
        .init("suggestions", "Suggest Closed Eyes and Missed Focus", "eye.trianglebadge.exclamationmark", "Culling", "warnings blink blurry check", says: ["culling suggestions", "suggestions", "closed eyes warning", "missed focus warning", "check for closed eyes", "check for blinks", "ai suggestions"], isSwitch: true),
        .init("taste", "Suggest by What I Picked Before", "sparkles", "Culling", "learn taste ai", says: ["learn from my picks", "learn my taste", "suggest picks", "suggest keepers", "learned suggestions"], isSwitch: true),
        .init("marking bar", "Marking Bar", "flag", "Culling", "buttons rating", says: ["marking buttons", "rating bar", "rating buttons"], isSwitch: true),
        .init("info none", "Write Nothing over Photos", "textformat", "Culling", "caption name exposure", says: ["nothing over photo", "clean photo", "hide file name", "hide file names", "no file name"]),
        .init("info name", "Write the Name over Photos", "textformat", "Culling", "caption file", says: ["show file name", "show file names", "show name on photo"]),
        .init("info exposure", "Write Name and Exposure over Photos", "textformat", "Culling", "caption file settings", says: ["show exposure on photo", "show name and exposure", "show settings on photo"]),
        .init("captions", "Describe Photos with Captions and Keywords", "text.below.photo", "Suggestions", "ai automatic", says: ["automatic captions", "auto captions", "automatic keywords", "auto keywords", "describe photos", "ai captions", "ai keywords"], isSwitch: true),
        .init("send captions", "Send Captions to Lightroom Automatically", "text.below.photo", "Suggestions", "keywords lr", says: ["captions to lightroom", "send captions", "send keywords to lightroom"], isSwitch: true),
    ]

    // MARK: Library

    static let library: [Item] = [
        .init("sort Newest First", "Newest First", "arrow.up.arrow.down", "Sort the Library", "sort order date time latest recent", says: ["newest first", "sort by date", "sort by newest", "sort by time", "latest first", "most recent first", "sort newest first", "sort by capture time", "newest on top"]),
        .init("sort Oldest First", "Oldest First", "arrow.up.arrow.down", "Sort the Library", "sort order date time", says: ["oldest first", "sort by oldest", "sort oldest first", "chronological", "in order taken", "earliest first"]),
        .init("sort Name", "Sort by Name", "arrow.up.arrow.down", "Sort the Library", "order file alphabetical", says: ["sort by name", "sort by file name", "alphabetical", "sort alphabetically", "order by name"]),
        .init("sort Most Stars First", "Most Stars First", "arrow.up.arrow.down", "Sort the Library", "sort order rating best", says: ["most stars first", "sort by rating", "sort by stars", "best first", "best photos first", "highest rated first", "order by rating"]),
        .init("sort Suggested First", "Suggested First", "arrow.up.arrow.down", "Sort the Library", "sort order taste ai", says: ["suggested first", "sort by suggestion", "sort by taste", "best guesses first"]),
        .init("clear filters", "Clear Filters", "line.3.horizontal.decrease.circle", "Library", "search reset everything", says: ["clear filters", "clear filter", "reset filter", "reset filters", "remove filter", "remove filters", "clear search", "show all photos", "show every photo", "stop filtering"]),
        .init("select all", "Select All Photos", "checkmark.circle", "Library", "selection everything", says: ["select all", "select everything", "select all photos"]),
        .init("copy", "Copy Photos to the Clipboard", "doc.on.doc", "Library", "finder files duplicate", says: ["copy", "copy these photos", "copy this photo", "copy the selection", "copy to clipboard"]),
        .init("paste", "Paste Photos into This Shoot", "doc.on.clipboard", "Library", "finder files copy clipboard", says: ["paste", "paste photos", "paste here", "paste into this shoot"]),
        .init("select none", "Select Nothing", "circle.dashed", "Library", "deselect selection clear", says: ["deselect", "deselect all", "select none", "clear selection", "unselect", "unselect all"]),
        .init("counter", "Restart Counter", "textformat.123", "Files", "number names reset", says: ["restart counter", "reset counter", "restart numbering", "reset numbering", "start counting again", "reset file numbers"]),
    ]

    // MARK: The screen

    /// Shapes and what else they are called.
    private static let crops: [(String, [String])] = [
        ("1:1", ["square", "instagram square"]), ("4:5", ["instagram", "instagram portrait", "8:10"]), ("5:7", []), ("2:3", []), ("3:4", []), ("9:16", ["story", "stories", "reel", "reels", "tiktok", "vertical video"]), ("5:4", []), ("7:5", []), ("4:3", []),
        ("16:9", ["widescreen", "video", "youtube", "hd"]), ("1.91:1", ["facebook", "landscape instagram", "instagram landscape"]), ("2.39:1", ["cinema", "cinematic", "anamorphic", "scope", "movie"]),
    ]

    static let screen: [Item] = live + steps + peaking + limits + corners + scopes + crop + shapes + overlay + blends + tints + surrounds + glasses + looks

    private static let live: [Item] = [
        .init("clean", "Hide Everything over the Picture", "rectangle", "Live View", "clean view overlays distraction", says: ["clean view", "clean screen", "hide overlays", "hide all overlays", "hide everything", "turn everything off", "turn off all overlays", "turn off overlays", "remove all overlays", "nothing on picture", "clear screen", "all assistants off", "turn off all assistants"]),
        .init("new photos", "Show New Photos Large", "photo", "Live View", "after shot preview review two seconds automatic", says: ["new photos large", "show new photos", "photo preview after shot", "instant review", "auto review", "show photo after shot", "show photo after shooting", "show each photo after shot", "new photo preview", "automatic preview"], isSwitch: true),
        .init("magnify", "Magnify While Focusing", "plus.magnifyingglass", "Focus", "zoom manual assist", says: ["focus assist", "focus magnifier", "magnify focus", "zoom while focusing"], isSwitch: true),
        .init("stack start", "Set Stack Start", "square.stack.3d.down.right", "Focus", "near point mark focus stacking begin", says: ["set stack start", "stack start", "set near", "set near point", "mark near", "set near focus", "set start of stack", "set first focus point"]),
        .init("stack end", "Set Stack End", "square.stack.3d.down.right", "Focus", "far point mark focus stacking", says: ["set stack end", "stack end", "set far", "set far point", "mark far", "set far focus", "set end of stack", "set last focus point", "set end"]),
    ]
    private static let steps: [Item] = each(["Small", "Medium", "Large"]) { size in .init("focus step \(size)", loc("\(loc(key: size)) Focus Steps"), "arrow.left.and.right", "Focus", "size lens", says: ["\(size) focus steps", "\(size) focus step", "focus steps \(size)", "focus step \(size)", "focus step size \(size)"]) }
    private static let peaking: [Item] = colors + strengths
    private static let colors: [Item] = each(["Green", "Red", "Yellow", "Blue", "White"]) { color in .init("peaking \(color)", loc("\(loc(key: color)) Focus Peaking"), "scope", "Focus Peaking", "color colour", says: ["\(color) peaking", "peaking \(color)", "peaking color \(color)", "peaking colour \(color)", "focus peaking \(color)", "focus peaking color \(color)", "make peaking \(color)"]) }
    private static let strengths: [Item] = each(["Low", "Medium", "High"]) { strength in .init("peaking \(strength)", loc("Focus Peaking Sensitivity \(loc(key: strength))"), "scope", "Focus Peaking", "strength amount", says: ["peaking \(strength)", "\(strength) peaking", "peaking sensitivity \(strength)", "peaking strength \(strength)", "\(strength) peaking sensitivity", strength == "High" ? "more peaking" : strength == "Low" ? "less peaking" : "medium peaking"]) }
    private static let limits: [Item] = [.init("highlight limit", "Highlight Warning Limit", "sun.max.trianglebadge.exclamationmark", "Live View", "zebra clipping level threshold", says: ["zebra", "zebras", "zebra level", "zebra limit", "highlight limit", "highlight warning", "highlight warning at", "clipping level", "blown highlights"], percent: 60...100),
                                         .init("shadow limit", "Shadow Warning Limit", "moon", "Live View", "clipping level threshold", says: ["shadow limit", "shadow warning", "shadow warning at", "blocked shadows"], percent: 0...30)]
    private static let corners: [Item] = each(["Top Left", "Bottom Left", "Bottom Right"]) { corner in
        let other = corner.replacingOccurrences(of: "Top", with: "Upper").replacingOccurrences(of: "Bottom", with: "Lower")
        return .init("corner \(corner)", loc("Histogram at the \(loc(key: corner))"), "chart.bar.fill", "Histogram View", "move corner position place", says: [corner, other].flatMap { corner in ["histogram \(corner)", "histogram to \(corner)", "histogram at \(corner)", "histogram in \(corner)", "move histogram to \(corner)", "move histogram \(corner)", "put histogram \(corner)", "put histogram in \(corner)", "put histogram at \(corner)", "move histogram to \(corner) corner", "histogram in \(corner) corner"] })
    }
    private static let scopes: [Item] = [
        .init("channels Colors and Brightness", "Histogram with Colors and Brightness", "chart.bar.fill", "Histogram View", "rgb channels", says: ["rgb histogram", "color histogram", "colour histogram"]),
        .init("channels Brightness", "Histogram of Brightness Only", "chart.bar.fill", "Histogram View", "luminance luma", says: ["brightness histogram", "luminance histogram", "luma histogram", "histogram brightness only"]),
        .init("channels Each Color on Its Own", "Histogram of Each Color on Its Own", "chart.bar.fill", "Histogram View", "separate rgb channels", says: ["separate channels", "separate rgb histogram", "histogram for each color", "split channels"]),
        .init("raise", "Raise Small Amounts in the Histogram", "chart.bar.fill", "Histogram View", "boost taller few", says: ["raise small amounts", "boost histogram"], isSwitch: true),
        .init("skin", "Skin Tone Line", "person", "Histogram View", "vectorscope", says: ["skin line", "skin tone line", "skin tones line"], isSwitch: true),
        .init("point", "Add Measuring Point", "plus.viewfinder", "Histogram View", "measure readout sample rgb values spot color picker", says: ["add measuring point", "measuring point", "measure point", "measure color", "measure brightness", "color readout", "rgb readout", "add readout", "add color sampler", "color sampler"]),
        .init("no points", "Remove Measuring Points", "xmark.circle", "Histogram View", "measure readout", says: ["remove measuring points", "remove measuring point", "clear measuring points", "remove readouts"]),
    ]
    private static let crop: [Item] = [
        .init("no crop", "No Crop Lines", "rectangle", "Crop Lines", "full picture frame remove off", says: ["no crop", "crop off", "turn off crop", "remove crop", "hide crop", "full frame", "full picture", "no crop lines", "clear crop", "reset crop"]),
        .init("crop border", "Crop Border", "crop", "Crop Lines", "outline frame", says: ["crop border", "crop outline"], isSwitch: true),
    ]
    private static let shapes: [Item] = crops.map { shape, others in
        .init("crop \(shape)", loc("Crop Lines \(shape)"), "crop", "Crop Lines", "frame format shape ratio aspect " + others.joined(separator: " "), says: ([shape] + others).flatMap { ["crop \($0)", "\($0) crop", "crop to \($0)", "crop lines \($0)", "\($0) crop lines", "\($0) frame", "crop for \($0)", "\($0) format", "show \($0) crop"] })
    }
    private static let overlay: [Item] = [
        .init("overlay last", "Lay the Last Photo over the Live View", "photo.on.rectangle", "Overlay", "onion skin ghost newest", says: ["overlay last photo", "overlay previous photo", "last photo overlay", "last photo as overlay", "onion skin last photo", "overlay last shot"]),
        .init("overlay file", "Choose Overlay Picture\u{2026}", "photo.badge.plus", "Overlay", "load layout file png comp magazine cover", says: ["load overlay", "load overlay picture", "load overlay image", "choose overlay", "choose overlay picture", "import overlay", "open overlay", "add overlay picture", "load layout", "choose layout picture", "overlay file", "overlay logo", "magazine cover"]),
        .init("overlay opacity", "Overlay Opacity", "circle.lefthalf.filled", "Overlay", "transparency transparent strength onion skin", says: ["overlay opacity", "opacity", "opacity of overlay", "overlay transparency", "onion skin opacity", "picture opacity", "overlay strength", "overlay"], percent: 5...100),
    ]
    private static let blends: [Item] = each(["Normal", "Multiply", "Screen", "Difference"]) { blend in .init("blend \(blend)", loc("Overlay Blending: \(loc(key: blend))"), "square.on.square", "Overlay", "blend mode", says: ["blend \(blend)", "\(blend) blending", "overlay \(blend)", "\(blend) overlay", "blend mode \(blend)", "overlay blend \(blend)", "overlay blending \(blend)"]) }
    private static let tints: [Item] = each(["Graphite", "Neutral", "Midnight", "Forest", "Umber", "Plum"]) { tint in
        let color = ["Graphite": "standard", "Neutral": "gray", "Midnight": "blue", "Forest": "green", "Umber": "brown", "Plum": "purple"][tint] ?? ""
        return .init("tint \(tint)", loc("App Tint: \(loc(key: tint))"), "paintpalette", "Appearance", "color colour theme app window \(color)", says: [tint, color].flatMap { ["tint \($0)", "\($0) tint", "\($0) theme", "\($0) app color", "make app \($0)", "\($0) window"] })
    }
    private static let around: [(String, [String])] = [("Match Toolbar", ["toolbar"]), ("Match Background", ["window"]), ("White", ["white"]), ("Light Gray", ["light gray", "light grey"]), ("Middle Gray", ["middle gray", "middle grey", "gray", "grey", "18% gray", "18% grey", "neutral gray", "medium gray", "medium grey", "mid gray"]), ("Dark Gray", ["dark gray", "dark grey"]), ("Black", ["black"])]
    private static let surrounds: [Item] = around.map { name, colors in
        .init("surround \(name)", loc("\(loc(key: name)) around the Picture"), "square.inset.filled", "Appearance", "background surround color", says: colors.flatMap { ["\($0) background", "background \($0)", "make background \($0)", "\($0) surround", "surround \($0)", "\($0) around photo", "\($0) around picture", "background color \($0)", "set background to \($0)"] })
    }
    private static let glasses: [Item] = each(["Clear", "Standard", "Tinted", "Solid"]) { glass in .init("glass \(glass)", loc("\(loc(key: glass)) Glass"), "square.on.circle", "Appearance", "liquid transparency transparent controls", says: ["glass \(glass)", "\(glass) glass", "liquid glass \(glass)"] + (glass == "Solid" ? ["no glass", "glass off", "turn off glass", "no transparency", "turn off liquid glass", "liquid glass off"] : [])) }
    private static let looks: [Item] = [
        .init("night brightness", "Night Mode Brightness", "moon", "Appearance", "dim darker red", says: ["night brightness", "night mode brightness", "night mode"], percent: 15...100),
        .init("night all", "Night Mode on All Displays", "moon", "Appearance", "client second screen", says: ["night mode everywhere"], isSwitch: true),
        .init("photos aside", "Photos beside an Upright Picture", "rectangle.portrait.split.2x1", "Layout", "vertical portrait filmstrip side", says: ["photos aside", "filmstrip at side", "filmstrip on side when vertical"], isSwitch: true),
        .init("panel sizes", "Reset Panel Sizes", "arrow.counterclockwise", "Layout", "layout default restore", says: ["reset layout", "reset panels", "reset panel sizes", "reset screen", "default layout", "restore layout"]),
    ]

    // MARK: On set

    static let helpers: [Item] = [
        .init("dust always", "Look for Dust and Hair in New Photos", "sparkle.magnifyingglass", "On Set", "flaws every each automatic", says: ["look for dust in every photo", "check every photo for dust", "always check for dust", "automatic dust check", "find flaws automatically", "dust check", "check new photos for dust"], isSwitch: true),
        .init("groups", "Follow Everyone in Group Shots", "person.3", "On Set", "faces eyes people family team", says: ["group shot", "group shots", "group photo", "group mode", "follow group", "group shot mode", "watch everyone", "family photo"], isSwitch: true),
        .init("signal Silent", "Set Watch: Silent", "bell.slash", "On Set", "warnings sound quiet", says: ["silent warnings", "no warning sound", "mute warnings"]),
        .init("signal Sound", "Set Watch: Sound", "bell", "On Set", "warnings", says: ["warning sound", "sound warnings"]),
        .init("signal Spoken Aloud", "Set Watch: Spoken Aloud", "speaker.wave.2", "On Set", "warnings voice say", says: ["speak warnings", "spoken warnings", "say warnings"]),
        .init("care Large Changes", "Watch for Large Changes Only", "eye", "On Set", "sensitivity low relaxed", says: ["watch less strictly", "only large changes"]),
        .init("care Clear Changes", "Watch for Clear Changes", "eye", "On Set", "sensitivity normal", says: ["watch normally"]),
        .init("care Small Changes", "Watch for Small Changes", "eye", "On Set", "sensitivity high strict", says: ["watch strictly", "watch more strictly", "strict watch"]),
        .init("voice name", "Voice Commands Need the Name", "waveform", "Voice Control", "wake word camera", says: ["wake word", "need wake word", "voice needs name"], isSwitch: true),
        .init("answer Nothing", "Voice Answers: Nothing", "speaker.slash", "Voice Control", "silent quiet", says: ["no voice answers", "silent voice control", "stop talking", "don't talk"]),
        .init("answer A Sound", "Voice Answers: A Sound", "speaker.wave.1", "Voice Control", "beep", says: ["answer with sound", "beep after commands"]),
        .init("answer The Mac Says It", "Voice Answers: The Mac Says It", "speaker.wave.2", "Voice Control", "speak aloud", says: ["answer aloud", "spoken answers", "talk back", "talk to me"]),
        .init("client live", "Client Sees the Live View", "person.2", "Client", "display screen source", says: ["show live view to client", "show client live view", "client live view", "live view on client display"]),
        .init("client photos", "Client Sees the Photos", "person.2", "Client", "display screen source", says: ["show photos to client", "show client photos", "client photos only", "only show photos to client"]),
        .init("client names", "File Names for the Client", "textformat", "Client", "display web page", says: ["client file names", "show client file names", "file names for client"], isSwitch: true),
        .init("client crop", "Crop Preview for the Client", "crop", "Client", "display web page", says: ["client crop", "show client crop", "crop for client"], isSwitch: true),
        .init("client grid", "Grid Lines for the Client", "grid", "Client", "display live view overlays", says: ["client grid lines", "client overlays", "show client overlays", "grid lines for client", "overlays for client"], isSwitch: true),
    ]

    // MARK: What has a name of its own

    public static func shoot(_ id: String, _ title: String, obstacle: String? = nil) -> BoxStock.Entry {
        .init("shoot \(id)", loc("Open Shoot \u{201C}\(title)\u{201D}"), "folder", detail: loc("Shoots"), words: "go back continue session project job last", says: ["shoot \(title)", "\(title) shoot", title], obstacle: obstacle)
    }

    public static func set(_ title: String, obstacle: String? = nil) -> BoxStock.Entry {
        .init("set \(title)", loc("Go to Set \u{201C}\(title)\u{201D}"), "folder", detail: loc("Sets of This Shoot"), words: "switch change look product", says: ["set \(title)", "\(title) set", title], obstacle: obstacle)
    }

    public static func setup(_ id: String, _ title: String) -> BoxStock.Entry {
        .init("setup \(id)", title, "bookmark", detail: loc("Setup"), words: "preset", says: ["\(title) setup", "setup \(title)", "\(title) preset", "preset \(title)"])
    }

    public static func appearance(_ name: String) -> BoxStock.Entry {
        .init("look \(name)", loc("\(name == "Light" ? loc("Light", "appearance") : loc(key: name)) Appearance"), ["Light": "sun.max", "Dark": "moon"][name] ?? "circle.lefthalf.filled", detail: loc("Appearance"), words: "theme mode app window", says: ["\(name) mode", "\(name) theme", "\(name) appearance"] + (name == "Auto" ? [] : ["make app \(name)", "make it \(name)", "make everything \(name)"]))
    }

    public static func layout(_ id: String, _ title: String) -> BoxStock.Entry { .init("layout \(id)", title, "rectangle.split.2x1", detail: loc("Layout"), words: "panels arrange screen", says: ["layout \(title)", "\(title) layout"]) }

    public static func grid(_ name: String) -> BoxStock.Entry {
        let others = ["Thirds": ["rule of thirds", "thirds grid"], "Golden Ratio": ["golden ratio", "phi grid", "golden mean"], "Golden Spiral": ["golden spiral", "fibonacci", "fibonacci spiral", "spiral"], "Golden Triangles": ["triangles"], "Diagonals": ["diagonal", "diagonal lines"],
                      "Center": ["center lines", "center cross", "crosshair", "cross hair", "center mark"], "Safe Area": ["title safe", "action safe", "safe areas"], "Your Own Lines": ["my own lines", "custom lines"]][name] ?? []
        return .init("grid \(name)", name.hasSuffix("Lines") || name == "Grid" || name == "Frame" ? loc("Lines: \(loc(key: name))") : loc(key: name), "grid", detail: loc("Grid Lines"), words: "overlay rule composition guides", says: ["\(name) grid", "\(name) overlay", "\(name) lines", "\(name) guides"] + (name == "Grid" || name == "Frame" || name == "Center" ? [] : [name]) + others)
    }

    public static func scope(_ name: String, _ symbol: String) -> BoxStock.Entry {
        let others = ["Waveform": ["wave form", "luma waveform"], "Parade": ["rgb parade", "color parade"], "Vectorscope": ["vector scope", "color scope"], "Zones": ["zone system", "ansel adams"]][name] ?? []
        return .init("scope \(name)", loc(key: name), symbol, detail: loc("Histogram View"), words: "scope exposure", says: [name, "\(name) view", "\(name) scope"] + others)
    }

    public static func search(_ id: String, _ name: String) -> BoxStock.Entry { .init("search \(id)", name, "folder.badge.gearshape", detail: loc("Saved Search"), words: "smart album", says: ["search \(name)", "\(name) album"]) }

    /// Pages of Settings and what is on them.
    public static let panes: [(name: String, entry: BoxStock.Entry)] = [
        ("Appearance", "circle.lefthalf.filled", "theme color tint glass contrast"), ("Layout", "rectangle.split.2x1", "panels"), ("Files", "folder", "names naming rename folder backup second copy"), ("Marking", "flag", "rating buttons"), ("Shortcuts", "keyboard", "keys customize change"),
        ("Setups", "bookmark", "presets"), ("Suggestions", "sparkles", "ai learning"), ("Automation", "gearshape.2", "applescript scripts"), ("Lightroom", "photo.stack", "plug-in plugin"),
    ].map { name, symbol, words in
        let others = ["Files": ["file names", "change file name", "change file names", "file naming", "rename files", "naming", "naming template", "folder names", "where photos are saved", "change folder", "shoots folder", "change save location"], "Shortcuts": ["change shortcuts", "customize shortcuts", "customise shortcuts", "edit shortcuts", "change keys"],
                      "Setups": ["edit setups", "manage setups", "manage presets", "rename setup", "delete setup"], "Appearance": ["change colors", "change colours", "change theme", "theme", "themes"], "Automation": ["automation", "applescript", "scripts"]][name] ?? []
        return (name, .init("pane \(name)", loc("\(loc(key: name)) Settings"), symbol, detail: loc("Settings"), words: "preferences options " + words, says: ["\(name) preferences", "\(name) settings", "\(name) options"] + others))
    }
}
