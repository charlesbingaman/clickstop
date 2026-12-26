extension Handbook {
    static let files: [Article] = [
        Article("shoots", "Shoots and sets", "folder", "Name it once, and every photo finds its place.", step: "name", words: "folder structure session job project organize barcode qr new continue", """
            A **shoot** is one job or one day. A **set** is one product, dish or look in it. On the Mac each is a folder, and every shoot's folder begins with the date:

            - 2026.12.24 Winter still life
            - and in it: Pears, Oranges, Candles

            @ folder.badge.plus | New shoot | {newShoot} asks for a name, or continues a shoot from before. **More options** has the first set, the files, photo info and Lightroom, and shows what the next photo will be called.
            @ plus.rectangle.on.folder | Next set | {changeSet}, a name, Return. The sets you already have are listed below, to go back to one.
            @ barcode.viewfinder | From a barcode | Turn on **Name sets from barcodes** and hold a barcode or QR code into the live view. The code becomes the name of the next set.
            @ macwindow | The title bar | It always says what the next photo will be called.

            Without a shoot, photos go into a folder with the date.

            ! newShoot newSet changeSet barcodes showInFinder
            """),
        Article("names", "File and folder names", "textformat", "Put names together from parts, and see the result before the first photo.", words: "rename naming convention counter template token filename sequence", """
            At first a photo is called like its shoot and has the camera's own number: **2026.12.24_Winter still life_0156**. A RAW and its JPEG get the same name.

            To change it, open **Settings > Files**, or **Change Names** in New Shoot, under **More options**:
            @ plus.circle | Click a part | Shoot, set, date, time, camera, camera number, ISO, shutter speed, aperture or a counter.
            @ hand.draw | Drag it | To another place in the name.
            @ character.cursor.ibeam | Type between the parts | Your own words, spaces and lines.

            The next name is shown while you do it. Folders always begin with the date.

            > An existing file is never replaced. If a name is taken, the new photo gets "-2".
            """),
        Article("photo-info", "Photographer, captions and keywords", "text.badge.checkmark", "Type your name once. It goes along with every photo.", words: "metadata iptc copyright caption keywords credit author xmp notes", """
            Open **Photo Info** in New Shoot, under **More options**, or in the set menu, {changeSet}.

            @ person | Photographer | Stays for every shoot and import until you change it.
            @ c.circle | Copyright | Made from your name and the year. Type a line of your own, and it stays as you typed it.
            @ text.quote | Caption and keywords | For the photos from now on. The word shoot or set in curly braces becomes the name of the shoot or set.

            All of it goes into a small XMP file beside each RAW, which Lightroom and other programs read, and into Lightroom Classic directly. The photo itself is not
            changed. Every JPEG that you [export](export) has all of it inside.

            > The Mac can also describe photos by itself. See [Captions by the Mac](descriptions).
            """),
        Article("library", "The library", "photo.on.rectangle.angled", "Every photo you have, the newest day first.", step: "library", words: "browse grid thumbnails sort days catalog all photos sidebar", """
            {library} opens the library, and {shoot} goes back to shooting. Photos stand by day, and by shoot inside each day.

            @ sidebar.left | Sidebar | All photos, picks, rejected, unrated, the last import, each shoot with its sets, and searches you have saved. {sidebar} hides it.
            @ arrow.up.arrow.down | Sort | Newest or oldest first, by name, by stars, or the suggested ones first.
            @ line.3.horizontal.decrease | Filter | By flag, stars, color, file type, set, camera or lens. See [Search and filter](search).
            @ plus.magnifyingglass | Size | {largerPhotos} and {smallerPhotos}.
            @ info.circle | Info | {photoInfo@grid} opens the column with caption, keywords and what the camera wrote.

            The arrow keys choose a photo, Shift chooses several, and {openLarge@grid} opens it large to [cull](culling). Marks work on all chosen photos at once.

            The library only looks. It does not move, rename or delete photos, unless you ask it to [move a folder](folders) that you have added.

            ! library shoot sidebar largerPhotos smallerPhotos photoInfo openLarge
            """),
        Article("folders", "Add a folder", "folder.badge.plus", "Look through any folder of photos, wherever it is.", words: "external drive import existing archive old photos open", """
            Press {addFolder}, or drag a folder to the sidebar. It opens at once, whatever it is called and on whichever drive it is, and you can look through it, cull it and rate it like any shoot. The photos stay where they are. A folder that holds several shoots shows the photos of all of them.

            To take a folder out of the sidebar, Control-click it and choose **Stop Showing**. Nothing happens to the photos.

            ## Moving it to your other shoots
            Only if you ask for it: Control-click the folder and choose **Move to Clickstop Folder**.

            1. Give it a name. It gets a date in front, like every shoot.
            2. Your marks, drawings and captions go along.
            3. From another drive, each file is copied and checked before the original goes to the Trash. {=⌘Z} brings the folder back.

            ! addFolder
            """),
        Article("search", "Search and filter", "magnifyingglass", "By what is in the photo, by how it was taken, or by what you thought of it.", words: "find query smart album saved search keywords iso lens camera date", """
            {findPhotos} goes to the search field from anywhere. Plain words are looked for in names, shoots, sets, cameras, lenses, and in what the Mac saw in the photo.

            @ text.magnifyingglass | red dress, laughing | What is in the photo. Commas separate things that all have to be there.
            @ camera.aperture | iso>800 f<4 mm:35-85 | How it was taken.
            @ star | is:pick stars>=3 color:red | What you gave it.
            @ camera | camera:r5 lens:50 type:raw | With which camera, lens or file.
            @ calendar | date:2026.12, date>=2026.12.21 | When, or since when.
            @ minus.circle | -camera:r6 | Not these. A minus works before any word.

            The buttons beside the search do the same with the mouse, for flags, stars, colors, sets, cameras and lenses.

            **File > Save Search** keeps a search in the sidebar. It always shows the photos that fit now.

            ! findPhotos saveSearch
            """),
        Article("descriptions", "Captions by the Mac", "text.below.photo", "The Mac looks at each photo, so that you can find it by what is in it.", words: "ai captions keywords describe apple intelligence tags automatic alt text", """
            When nothing else is going on and the Mac is on power, it writes a caption and keywords for each photo. They stand in the info column of the library, {photoInfo@grid}. Read them before you use them: they
            can be wrong. What you correct there stays.

            **Photo > Send Description to Lightroom Classic** sends them there. A caption that is already there stays. The switch for this and for the describing itself is in **Settings > Suggestions**
            and **Settings > Lightroom**.

            Captions need macOS 27 with Apple Intelligence turned on. Without it, photos get keywords. Everything happens on this Mac.

            ! sendDescription
            """),
        Article("import", "Import", "square.and.arrow.down", "A card becomes named shoots, and every copy is checked.", step: "import", words: "copy card reader ingest offload download sd cfexpress transfer", """
            {importPhotos} opens the import. It reads the camera's card over the cable, a card in a reader, which is much faster, or any folder.

            1. **Look at the shoots.** Photos are split by day and by breaks in time. New photos are chosen, and those that are on the Mac already are not.
            2. **Name them.** {nameShoot} goes to the name, and Return to the next one.
            3. **Fit the split.** {joinDay} makes one shoot of a whole day or splits it again. {=Left} and {=Right} change how long a break has to be. **Join Shoots** stands in each gap.
            4. **Leave things out.** Click photos to select them, and press {=Space}. A blue check always means that a photo is copied.
            5. **Import** with {=Return}, or with {startImport} while you type a name.

            If you choose photos that are on the Mac already, Clickstop asks before it copies them a second time.

            > If your Clickstop is from the App Store, macOS wants you to allow each card once: click **Open Card** and then **Choose**. After that the card opens by itself.

            Go on working while it copies. {stopImport} stops it, and what is copied stays.

            ## Why it is safe
            @ checkmark.shield | Checked | Each copy is read back from the disk and compared before it gets its name.
            @ externaldrive.badge.plus | Twice | A second copy can go to another drive in the same go.
            @ arrow.clockwise | Interrupted | If the card comes out, the import goes on by itself when it is back.
            @ lock | Only reads | Nothing on the card is changed or deleted. Erase it in the camera when the summary says that all is copied.

            A movie of over 4 GB cannot come over the camera's cable. Use a card reader for it.

            ! importPhotos importFolder nameShoot joinDay startImport stopImport
            """),
        Article("import-cull", "Choose before you import", "eye", "Copy only what you want to keep.", words: "cull card preview select stars camera rating before copying", """
            {judgeCard@importing} opens the photos of a shoot large while they are still on the card. The keys are the same as in the library: {pick}, {reject}, {stars}, {keepOnly}, {compare}.

            @ xmark | Rejected | Photos you reject are not copied.
            @ checkmark | Keep Only Picks | Leaves out everything you did not pick.
            @ star | Stars from the camera | Stars you gave with the camera's rating button are shown. **Keep Only These** leaves out photos without stars.

            Marks go along with the copies. {judgeCard@card} goes back to the shoots.

            If you would rather not wait, start the import and press {cullImported}: you choose from what has arrived while the rest is copied.

            > Close-ups of faces and suggestions need a card reader, because the camera's cable is too slow for them.

            ! judgeCard cullImported
            """),
        Article("safety", "Where your photos are safe", "checkmark.shield", "What Clickstop does so that no photo is lost, and what is left to you.", words: "backup second copy drive raid lost delete recover cable disconnect quit", """
            @ sdcard | On the card | Clickstop never deletes a photo from the card. Until you format it, it is your first backup.
            @ internaldrive | On the Mac | A photo counts as copied only when all of it is there. A file that exists is never replaced.
            @ externaldrive | On a second drive | Choose a folder on another drive in **Settings > Files**, and each photo follows a moment later. If the drive is away, photos wait for it.
            @ cable.connector.slash | Cable out, or out of reach | Clickstop connects again by itself, copies what was waiting, and fetches the photos taken in the meantime.
            @ power | Quitting | If photos are still only in the camera, Clickstop copies them first, or asks.

            The camera button in the toolbar says whether your photos are in two places, and warns when a drive or the card fills up.

            ## What is left to you
            Take the second drive somewhere else, and format the card only when both copies are there. Marks, drawings and captions are kept on this Mac, in the Library folder of
            your account, and are part of a Time Machine backup.
            """),
    ]
}
