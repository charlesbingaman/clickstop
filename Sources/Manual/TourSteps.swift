extension Tour {
    // MARK: Chapters

    static let essentials = TourChapter("essentials", "The essentials", "camera", "One photo from the cable to a pick.",
                                        ["place", "name", "dial", "focus", "shoot", "look", "mark", "back", "set"])
    static let checking = TourChapter("checking", "Check the picture", "chart.bar.xaxis", "Zoom, histogram, warnings and grid lines.", ["zoom", "histogram", "histogram-view", "warnings", "grid", "grid-design"])
    static let choosing = TourChapter("choosing", "Choose", "rectangle.stack", "From all photos to the few good ones.",
                                      ["library", "cull", "next", "cull-mark", "undo", "compare", "keep", "zones", "search"])
    static let camera = TourChapter("camera", "The camera in detail", "camera.aperture", "Formats, automatic values and setups.", ["type", "format", "own-dials", "auto", "lock", "series", "setups"])
    static let watching = TourChapter("watching", "Let the Mac watch", "eye", "What it can look after while you look at the subject.", ["watch", "dust", "follow", "voice"])
    static let handingOn = TourChapter("handing-on", "Hand photos on", "paperplane", "To Lightroom, to a folder, to the client.", ["lightroom", "copies", "client", "shortcuts"])
    static let importing = TourChapter("importing", "Import a card", "square.and.arrow.down", "From a full card to named shoots.", ["import", "import-look", "import-close"])

    static func special(_ use: MainUse) -> TourChapter {
        let (summary, steps): (String, [String]) = switch use {
        case .products: ("A focus stack, a steady set and no dust.", ["stack", "stack-near", "stack-far", "stack-take", "stack-reset", "watch", "dust"])
        case .food: ("An overhead camera, a layout over the picture and a steady set.", ["rotate", "rotate-back", "layover", "fade", "layover-off", "watch"])
        case .portraits: ("Bursts, quick picks, and hands-free work.", ["burst", "burst-take", "compare", "keep", "voice", "client"])
        case .groups: ("Bursts, and a good photo of everyone.", ["burst", "burst-take", "follow", "compare", "keep"])
        case .artwork: ("Lines of your own, and photos without focusing again.", ["own-lines", "own-lines-end", "no-focus", "histogram"])
        case .importing: ("From a full card to named shoots.", [])
        }
        return TourChapter("special-\(use.rawValue)", use.title, use.symbol, summary, steps)
    }

    // MARK: Steps

    public static let steps: [TourStep] = [
        // The essentials
        TourStep("place", "This is where you shoot", "The live view, your photos, and the camera's settings around it. When you do what this card says, it goes on by itself. Drag it aside if it is in your way.",
                 at: .picture, more: "screen"),
        TourStep("name", "Name the shoot", "Press {newShoot}, type a name, and press Return. Every photo is filed and named from it.", .on(.shoot), at: .shoot, more: "shoots"),
        TourStep("dial", "Set the exposure", "Point at a dial and scroll. Or press {shutterSpeed}, {aperture} or {iso@live}, and then {valueUp} or {valueDown}. Or press {commandBox} and just type it: \"f8, ISO 100\".", .change([.exposure]), at: .dials, needs: .connected, more: "dials"),
        TourStep("focus", "Focus", "Click the place in the live view that should be sharp.", .change([.focus]), at: .picture, needs: .connected, more: "focus"),
        TourStep("shoot", "Take a photo", "Press {takePhoto}, or the round button. The photo is large for two seconds.", .more(.photos, 1), at: .shutter, needs: .connected, more: "take"),
        TourStep("look", "Look at it", "{switchView} opens the newest photo. Its histogram and notes stand beside it, never on it.", .on(.photoOpen), at: .strip, needs: .photos, more: "look"),
        TourStep("mark", "Say what you think", "{pick} is a pick, {reject} a reject, and {stars} give stars. Rejecting never deletes anything.", .change([.marks]), at: .picture, in: .photo, needs: .photos, more: "marks"),
        TourStep("back", "Back to the live view", "{switchView} again. This one key goes back and forth all day.", .off(.photoOpen), at: .picture, in: nil, more: "look"),
        TourStep("set", "Next item, next set", "Press {changeSet}, type a name such as \"Pears\", and press Return. The next photos go into a folder of their own.", .change([.set]), at: .shoot, needs: .shoot, more: "shoots"),

        // Products
        TourStep("stack", "Open the focus controls", "For something that has to be sharp from front to back. Press {focusControls}.", .on(.focusBar), at: .picture, needs: .connected, more: "series"),
        TourStep("stack-near", "Set the near end", "Scroll over the live view until the front is sharp. Then click **Set Stack Start** in the bar below it.", .on(.stackStart), at: .picture, needs: .focusBar, more: "series"),
        TourStep("stack-far", "Set the far end", "Scroll on until the back is sharp, and click **Set End**. The lens goes back to the start by itself.", .change([.series]), at: .picture, needs: .focusBar, more: "series"),
        TourStep("stack-take", "Take the stack", "The shutter button now says how many photos it takes. Press {takePhoto}.", .more(.photos, 2), at: .shutter, needs: .connected, more: "series"),
        TourStep("stack-reset", "Back to one photo", "Press {series} and choose **Reset to One Photo**.", .on(.onePhoto), at: .series, more: "series"),

        // Food
        TourStep("rotate", "Rotate the live view", "The camera hangs over the table and the picture is the wrong way round? Press {rotateLeft} or {rotateRight}.", .change([.rotation]), at: .picture, needs: .connected, more: "zoom"),
        TourStep("rotate-back", "And back", "Rotate it until it is as you like it. Only your view changes, never the photo.", .change([.rotation]), at: .picture, needs: .connected, more: "zoom"),
        TourStep("layover", "Lay the last photo over it", "Press {pictureOverlay}. Now you can put the next plate exactly where the last one was.", .on(.pictureOverlay), at: .picture, needs: .photos, more: "picture-overlay"),
        TourStep("fade", "Fade it", "Scroll over the live view. A layout from the client works too: drop the file on the picture.", .change([.pictureFade]), at: .picture, needs: .pictureOverlay, more: "picture-overlay"),
        TourStep("layover-off", "And away", "{pictureOverlay} again.", .off(.pictureOverlay), at: .picture, more: "picture-overlay"),

        // People
        TourStep("burst", "Shoot in bursts", "Press {drive@live} and choose a continuous setting.", .on(.continuous), at: .tiles, needs: .connected, more: "take"),
        TourStep("burst-take", "Hold it down", "Hold {takePhoto} for a second. A short press still takes one photo.", .more(.photos, 2), at: .shutter, needs: .connected, more: "take"),

        // Artwork
        TourStep("own-lines", "Place your own lines", "Press {ownLines}. Drag the line to the edge of the work, and scroll over the picture to rotate it a little.", .on(.editingLines), at: .picture, needs: .connected, more: "grid-lines"),
        TourStep("own-lines-end", "Done with the lines", "Press {=Return}. They stay where they are, for the next work too.", .off(.editingLines), at: .picture, more: "grid-lines"),
        TourStep("no-focus", "Without focusing again", "Nothing moves on a copy stand. {takeWithoutFocus} takes the photo and leaves the focus as it is.", .more(.photos, 1), at: .shutter, needs: .connected, more: "take"),

        // Checking
        TourStep("zoom", "Look closely", "Press {zoom@live} to magnify, again for more, and once again to go back.", .change([.zoom]), at: .picture, needs: .connected, more: "zoom"),
        TourStep("histogram", "Histogram", "{histogram@live} shows or hides it. While it is there, point at the picture to read a color.", .change([.histogram]), at: .histogram, needs: .connected, more: "light"),
        TourStep("histogram-view", "Five views of the light", "{nextScope} goes from the histogram to waveform, parade, vectorscope and zones, and around again.", .change([.scope]), at: .histogram, needs: .connected, more: "light"),
        TourStep("warnings", "Lost highlights", "{highlights@live} paints red what is too bright to hold any detail. The same key takes it away.", .change([.highlights]), at: .picture, needs: .connected, more: "light"),
        TourStep("grid", "Grid lines", "{overlays@live} shows or hides them, as does this button.", .change([.grid]), at: .grid, needs: .connected, more: "grid-lines"),
        TourStep("grid-design", "Another design", "{nextGrid@live} goes from thirds to spirals and on. The arrow below the button lists all of them.", .change([.gridDesign]), at: .grid, needs: .connected, more: "grid-lines"),

        // Choosing
        TourStep("library", "Open the library", "Press {library}. Every photo you have is there, the newest day first.", .on(.library), at: .place, in: nil, more: "library"),
        TourStep("cull", "One photo at a time", "Choose a photo with the arrow keys and press {openLarge@grid}.", .on(.culling), in: .grid, more: "culling"),
        TourStep("next", "Go through them", "{nextPhoto@culling} and {previousPhoto@culling} go from photo to photo, {nextGroup@culling} and {previousGroup@culling} from group to group.", .change([.photo]), in: .culling, more: "culling"),
        TourStep("cull-mark", "Pick or reject", "{pick}, {reject}, {stars}, or {labels} for a color. The same keys as while you shoot.", .change([.marks]), in: .culling, more: "marks"),
        TourStep("undo", "Changed your mind?", "{=⌘Z} takes back the last mark, and the one before it.", .change([.marks]), in: .culling, more: "marks"),
        TourStep("compare", "Side by side", "{compare} puts photos of the same moment beside each other. Zoom into one, and all of them follow.", .change([.compared]), in: .culling, more: "culling"),
        TourStep("keep", "Keep the best", "{keepOnly} picks this photo and rejects the rest of its group. {=⌘Z} takes that back too.", .change([.marks]), in: .culling, more: "culling"),
        TourStep("zones", "With a finger", "Click a marking button beside the filmstrip. The photo below gets zones to tap, or to press with the numbers on them.", .change([.zones]), in: .culling, more: "marking-buttons"),
        TourStep("search", "Find a photo", "Press {findPhotos} and type part of a name, a lens, or iso>800.", .on(.search), at: .search, in: .grid, more: "search"),

        // The camera
        TourStep("type", "Type what you want", "Click the bar in the middle of the title bar, or press {commandBox}. Type \"f4, ISO 800\" and press {=Return}. Everything in Clickstop can be typed like this, in your own words.", .change([.exposure]), at: .dials, needs: .connected, more: "command-box"),
        TourStep("format", "RAW, JPEG and size", "Click the first button below the dials, and choose another format in the grid.", .change([.format]), at: .tiles, needs: .connected, more: "camera-settings"),
        TourStep("own-dials", "Only what you use", "Press {customizeControls}, or the small button beside the round one, and choose the dials and buttons that stand here. Fewer dials are larger.", .on(.choosesControls), at: .shutter, needs: .connected, more: "layout"),
        TourStep("auto", "Let the camera help", "Choose **Fv** or **Av** here. The dials show what the camera would take right now.", .change([.mode]), at: .mode, needs: .connected, more: "modes"),
        TourStep("lock", "Take a value back", "On Fv, turn a dial to lock it. {resetValue} gives it back to the camera.", .change([.exposure]), at: .dials, needs: .connected, more: "modes"),
        TourStep("series", "One press, many photos", "{series} opens brackets, focus stacks, intervals and Bulb. Have a look, and close it with {=Esc}.", at: .series, needs: .connected, more: "series"),
        TourStep("setups", "Keep it all as a setup", "Choose **Save Current Setup** here and give it a name. One key brings everything back.", .change([.setups]), at: .setups, more: "setups"),

        // On set
        TourStep("watch", "Watch the set", "Press {onSet} and turn on **Watch the set**. From your first pick on, it says when the camera, the light or a prop has moved.", .on(.watchesSet), at: .onSet, more: "set-watch"),
        TourStep("dust", "Dust and hair", "In the same panel, turn on **Look for dust and hair in new photos**. Or press {findFlaws} for one photo.", .on(.looksForDust), at: .onSet, more: "dust"),
        TourStep("follow", "Everyone in the group", "Press {onSet} and turn on **Follow everyone in group shots**. It says who has no good photo yet.", .on(.followsGroup), at: .onSet, more: "group-shots"),
        TourStep("voice", "Hands full?", "{voice} turns on voice control. Then say \"Camera, take a photo\", or several things at once: \"Camera, f8, ISO 200, a bit warmer\". It needs macOS 26 and the microphone.", at: .onSet, more: "voice"),

        // Handing on
        TourStep("lightroom", "Lightroom Classic", "The camera button shows how Lightroom is doing. Set it up there once. Then **Send photos as I shoot** in New Shoot, under **More options**, adds each photo by itself.", at: .camera, more: "lightroom"),
        TourStep("copies", "Send photos to the client", "In the library, choose photos and press {export}: AirDrop, Mail, a folder or Lightroom, as smaller JPEGs with your copyright in them.", in: .grid, more: "export"),
        TourStep("client", "Show it", "Open **Client** here for a second display, or a page for the client's phone.", .on(.clientPanel), at: .client, more: "client"),
        TourStep("shortcuts", "Your keys", "{help} lists all shortcuts beside your work. In Settings > Shortcuts you can change every one of them, and this tour follows.", in: nil, more: "shortcuts"),

        // Importing
        TourStep("import", "Open the import", "Press {importPhotos}. It reads the card in the camera, a card in a reader, or a folder.", .on(.importing), at: .importing, in: nil, more: "import"),
        TourStep("import-look", "Shoots, already sorted", "The card is split by day and by breaks in time. {nameShoot} names a shoot, {joinDay} makes one of the whole day, and {startImport} copies them.", in: .importing, more: "import"),
        TourStep("import-close", "And back", "Import a shoot if you like, or close the import with {=Esc}.", .off(.importing), in: nil, more: "import-cull"),
    ]
}
