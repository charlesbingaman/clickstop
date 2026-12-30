import Shortcuts
import Words

/// What someone does most with the app. The tour, the practice and the first page of the manual follow it.
public enum MainUse: String, CaseIterable, Codable, Sendable, Identifiable {
    case products, food, portraits, groups, artwork, importing

    public var id: String { rawValue }

    public var title: String { loc(key: english) }

    private var english: String {
        switch self {
        case .products: "Products"
        case .food: "Food"
        case .portraits: "Portraits"
        case .groups: "Groups and teams"
        case .artwork: "Artwork and documents"
        case .importing: "Import and choose"
        }
    }

    public var symbol: String {
        switch self {
        case .products: "shippingbox"
        case .food: "fork.knife"
        case .portraits: "person.crop.square"
        case .groups: "person.3"
        case .artwork: "photo.artframe"
        case .importing: "square.and.arrow.down"
        }
    }

    /// The keys that are worth having in the fingers first, the most used first.
    public var keys: [KeyCommand] {
        switch self {
        case .products: [.takePhoto, .changeSet, .switchView, .zoom, .pick, .focusControls, .series, .highlights, .overlays, .flipReference, .aperture, .library]
        case .food: [.takePhoto, .switchView, .rotateLeft, .pictureOverlay, .zoom, .pick, .changeSet, .highlights, .overlays, .whiteBalance, .aperture, .library]
        case .portraits: [.takePhoto, .switchView, .pick, .reject, .focusAreas, .compare, .keepOnly, .closeUps, .voice, .clientDisplay, .library, .nextGroup]
        case .groups: [.takePhoto, .switchView, .onSet, .focusAreas, .pick, .compare, .keepOnly, .closeUps, .nextGroup, .zoom, .library, .drive]
        case .artwork: [.takePhoto, .changeSet, .ownLines, .overlays, .zoom, .focusControls, .histogram, .whiteBalance, .switchView, .takeWithoutFocus, .rotateLeft, .library]
        case .importing: [.importPhotos, .judgeCard, .nameShoot, .joinDay, .startImport, .openLarge, .nextPhoto, .pick, .reject, .keepOnly, .nextUnrated, .findPhotos]
        }
    }

    /// Its own page in the manual.
    public var article: Article {
        switch self {
        case .products: Self.productPage
        case .food: Self.foodPage
        case .portraits: Self.portraitPage
        case .groups: Self.groupPage
        case .artwork: Self.artworkPage
        case .importing: Self.importPage
        }
    }

    private static let productPage = Article("products", "Products", "shippingbox", "The same light on every item, sharp from front to back, and no dust you find out about later.",
                                             step: "stack", words: "packshot ecommerce e-commerce still life catalog jewelry watch bottle tabletop", """
        ## Before the first photo
        1. Name the shoot with {newShoot}, and use a **set per product**. If the items carry barcodes, turn on
        [names from barcodes](shoots) and hold the code into the live view.
        2. Set the exposure by hand on **M**, and white balance on Kelvin or [from something gray](color).
        3. Turn on a grid or a crop with {overlays@live}, so that every item sits in the same place. A layout from the client can
        [lie over the live view](picture-overlay).
        4. Save all of it as a [setup](setups). Tomorrow one key brings it back.

        ## For each item
        @ scope | Focus | Click the front edge, or open the focus controls with {focusControls} and move the lens in small steps.
        @ square.3.layers.3d | Sharp from front to back | Set the near and the far end on the live view, and Clickstop turns the way between them into a [focus stack](series).
        @ sun.max | Glass and metal | {highlights@live} paints what is blown in red before you take the photo.
        @ arrow.right.circle | Next item | {changeSet}, type the name, Return.

        ## What to leave to the Mac
        @ eye | The set watch | Turn on [Watch the set](set-watch). It says when the camera was bumped, a light did not fire or a prop moved.
        @ sparkle.magnifyingglass | Dust and hair | [Look for dust](dust) goes from speck to speck at 100% while the item is still on the table.

        ## Keys worth learning first
        ! takePhoto changeSet switchView zoom focusControls series highlights overlays flipReference
        """)

    private static let foodPage = Article("food", "Food", "fork.knife", "An overhead camera, a dish that will not wait, and light that has to stay warm without tipping over.",
                                          step: "rotate", words: "overhead top down flat lay recipe restaurant drinks tabletop", """
        ## Before the dish arrives
        1. **Camera above the table?** {rotateLeft} and {rotateRight} rotate the live view until it is the way you stand, and it [stays like that](vertical). The photos are not changed.
        2. Set light and exposure with a stand-in plate, and take the white balance [from something gray](color).
        3. Lay the **layout or the last photo** over the live view with {pictureOverlay}. Scroll over the picture to fade it, and move plates until they fit.
        4. Drinks, steam or a pour? Set **Drive** to continuous and hold {takePhoto} for a burst.

        ## When it is on the table
        @ hand.tap | Focus where the fork goes | Click that place in the live view. {zoom@live} shows it at 5 and 10 times.
        @ thermometer.medium | Warm, not orange | The warmth is right if a white plate reads almost gray under the pointer with the [histogram](light) on. Red is the first color to blow, so look at the red curve.
        @ clock | Work fast | {switchView} opens the newest photo, {pick} marks it, {switchView} goes back. No need to touch the mouse.
        @ waveform | Hands full | Say "Camera, shoot" with [voice control](voice).

        ## What to leave to the Mac
        Pick the first photo that everyone likes. From then on, [Watch the set](set-watch) compares each new photo with it and tells you when a glass
        moved or the light changed.

        ## Keys worth learning first
        ! takePhoto switchView rotateLeft pictureOverlay zoom pick changeSet highlights whiteBalance
        """)

    private static let portraitPage = Article("portraits", "Portraits", "person.crop.square", "Stay with the person, and let the Mac look after eyes and focus.",
                                              step: "burst", words: "people headshot fashion beauty model studio", """
        ## Before the person sits down
        1. Set **Focus mode** to Servo and **Focus area** to Face and Tracking with the buttons below the dials.
        2. {focusAreas@live} shows where the camera focuses.
        3. Set **Drive** to continuous. Now {takePhoto} takes one photo when you tap it, and a burst while you hold it.
        4. Put the live view or the newest photo on a [second display](client) with {clientDisplay}, if the client is in the room.

        ## While you shoot
        @ eyes | Closed eyes | In the library, Clickstop writes "Eyes closed" and "Soft" on photos, and suggests the best of a burst. It never marks one by itself.
        @ face.smiling | Close-ups | An open photo has its faces beside it, large. {closeUps} shows or hides them.
        @ waveform | Away from the Mac | "Camera, shoot." "Two stops down." "Mark that one." See [Voice control](voice).
        @ star | Mark now, choose later | {pick} and {stars} work the moment a photo arrives.

        ## Choosing afterward
        Photos taken in one go are a group. {nextGroup@culling} goes from group to group, {compare} puts the photos of a group side by side,
        and {keepOnly} keeps the one on screen and rejects the rest of its group. See [Culling](culling).

        ## Keys worth learning first
        ! takePhoto switchView pick reject compare keepOnly closeUps clientDisplay voice
        """)

    private static let groupPage = Article("groups", "Groups and teams", "person.3", "Know that everyone has a good photo before anyone leaves.",
                                           step: "follow", words: "family wedding team people group shot blink", """
        ## Before the group stands
        1. Take a test photo and check the edges with {zoom@live}. The outer faces need as much depth of field as the middle: close the aperture and look with {depth}.
        2. Set **Drive** to continuous, and hold {takePhoto} for short bursts.
        3. Open **On Set** with {onSet} and turn on [Follow everyone in group shots](group-shots).

        ## While they stand
        An orange triangle in the filmstrip means that there is no photo yet in which everyone looks good. {onSet} says more. Go on until the triangle is gone.

        ## Choosing afterward
        @ person.2.crop.square.stack | Faces beside each other | **Compare Faces of the Group** shows everyone in every photo, with the best of each person outlined.
        @ rectangle.split.2x1 | Side by side | {compare} puts the photos of a group next to each other, with one zoom for all.
        @ checkmark.circle | Keep one | {keepOnly} keeps the photo on screen and rejects the rest of its group. {=⌘Z} takes it back.

        ## Keys worth learning first
        ! takePhoto switchView onSet focusAreas compare keepOnly nextGroup
        """)

    private static let artworkPage = Article("artwork", "Artwork and documents", "photo.artframe", "Square to the camera, even light, and neutral color.",
                                             step: "own-lines", words: "reproduction painting archive copy stand scan museum book", """
        ## Square to the camera
        1. {ownLines} places your own lines on the live view. Drag one to each edge of the work, and scroll over the picture to rotate the chosen line a little.
        2. Move the camera until edges and lines agree. {zoom@live} shows the corners large.
        3. Lines stay with the set of grid lines, so the next work of the same size is ready at once.

        ## Light and color
        @ chart.bar.xaxis | Even light | With the histogram on, move the pointer over the four corners and compare the numbers. They should be the same.
        @ eyedropper | Neutral color | Take the [white balance](color) from a gray card in the live view, then leave it alone.
        @ circle.lefthalf.filled | Gray around the picture | Settings > Appearance puts middle gray around the live view, so that your eye is not misled.

        ## Many works in a row
        @ barcode.viewfinder | Names from the label | Turn on [names from barcodes](shoots), hold the label into the live view, and the next photos carry its name.
        @ lock | Nothing moves | {takeWithoutFocus} takes the photo without focusing again. {focusBeforeShot} turns focusing off for all of them.

        ## Keys worth learning first
        ! takePhoto changeSet ownLines overlays zoom focusControls histogram takeWithoutFocus
        """)

    private static let importPage = Article("importing", "Import and choose", "square.and.arrow.down", "From a full card to named shoots with a few good photos.",
                                            step: "library", words: "event wedding travel card reader cull workflow", """
        ## Bring them in
        1. Put the card into a reader, or connect the camera, and press {importPhotos}.
        2. Clickstop has already split the card into shoots by day and by breaks in time. {nameShoot} names one, {joinDay} makes one of the whole day.
        3. {startImport} copies them. Each copy is read back and compared before it counts.

        You do not have to wait: {cullImported} starts choosing while the rest arrives. Or press {judgeCard} to choose on the card first, and copy only what you keep.

        ## Choose
        1. {openLarge@grid} opens the first photo large.
        2. {pick} and {reject} mark it, and {nextPhoto@culling} goes on.
        3. In a burst, {keepOnly} keeps this one and rejects the others.
        4. {nextUnrated@culling} jumps to what is still open.

        > Turn on **Settings > Marking > Auto-advance on rating** if one mark per photo is enough. Then the next photo comes by itself.

        ## Hand them on
        {export} sends the picks to AirDrop, Mail, a folder or [Lightroom Classic](lightroom). See [Export](export).

        ## Keys worth learning first
        ! importPhotos judgeCard startImport openLarge nextPhoto pick reject keepOnly nextUnrated findPhotos
        """)
}
