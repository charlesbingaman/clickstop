extension Handbook {
    static let handingOn: [Article] = [
        Article("export", "Export", "square.and.arrow.up", "One button for everyone who waits for a photo.", step: "copies", words: "airdrop mail email messages share send deliver jpeg resize smaller web client copyright save as", """
            Choose photos in the library, open one, or pick them while culling, and press {export}. Clickstop remembers what you chose, so the next time it is {export} and {=Return}.

            It all works from the keyboard: {=Left} and {=Right} choose where the photos go, {=Tab} goes on to the format and the size, and the arrow keys change them.

            @ dot.radiowaves.left.and.right | AirDrop, Mail, Messages | The Mac's own windows open with the photos in them.
            @ folder | Folder | For a client, a drive or another program. Nothing in it is replaced.
            @ photo.stack | Lightroom Classic | Adds the photos where they are, with their marks. It has to be [set up](lightroom) once.

            ## The format
            @ arrow.down.right.and.arrow.up.left | Smaller JPEG | For screens and messages. The long edge has 2,048 pixels, or as many as you choose.
            @ arrow.up.left.and.arrow.down.right | Full-size JPEG | For printing. Of a RAW, it is the picture that the camera made of it.
            @ doc | Original files | RAW and JPEG as the camera wrote them. To a folder, they can take your marks along: see [Copy photos to a folder](copies).

            A JPEG is upright, has colors that every screen shows alike, and carries your copyright, caption and keywords. If you [adjusted or cropped](adjust) the photo, the JPEG shows it that way. Where it was taken stays out. Your originals stay as they are.

            ! export copyToFolder sendToLightroom
            """),
        Article("lightroom", "Lightroom Classic", "photo.stack", "Photos appear in the open catalog as you shoot, in place and without a second copy.", step: "lightroom",
                words: "adobe catalog plug-in plugin collection preset develop send sync", """
            ## Once
            1. Click the camera button in the toolbar, or open **Settings > Lightroom**, and choose **Set Up Lightroom Classic**.
            2. Quit Lightroom Classic and open it again.
            3. In Lightroom, **Library > Plug-in Extras > Clickstop Status** says whether it works.

            > If your Clickstop is from the App Store, step 1 opens Lightroom's own folder in a window. Click **Choose** there, so that macOS lets Clickstop add the plug-in.

            ## While you shoot
            Turn on **Send photos as I shoot** in New Shoot, under **More options**. Each photo is then added to the open catalog where it is, in a collection for its set. A RAW and JPEG in the same
            folder are stacked. If Lightroom is closed, the photos wait and follow when it opens.

            @ slider.horizontal.3 | A look from the start | Choose a develop preset for the shoot. Each photo gets it once, when it is added.
            @ star | Marks | Flags, stars and colors go along, and later changes to them too.
            @ dial.medium | Exposure, color and crop | What you [adjusted](adjust) arrives as normal develop settings, which you can go on changing in Lightroom.

            ## Afterward
            Choose photos in the library, or pick them while culling, press {export} and choose **Lightroom Classic**. **Photo > Send to Lightroom Classic** does it at once.

            > Clickstop sends to Lightroom Classic. The cloud-based Lightroom has no way in for other apps. Add the folder there by hand.

            ! sendToLightroom sendDescription
            """),
        Article("copies", "Copy photos to a folder", "doc.on.doc", "The original files for a retoucher or another program, with all your marks.", words: "export deliver send xmp sidecar jpeg drive share finder open with photoshop clipboard paste duplicate another shoot album project", """
            Choose photos in the library, or pick them while culling, and press {copyToFolder}. If nothing is picked, the open photo is copied. The options are in the window where you choose the folder:

            @ doc | Files | RAW and JPEG, or only one of the two.
            @ star | Marks | Flags, stars, colors and captions in an XMP file beside each RAW, for Adobe's and other programs.
            @ pencil.tip.crop.circle | Drawings | A JPEG with the drawing on it, for each photo you drew on.
            @ slider.horizontal.below.sun.max | Adjusted photos | A finished JPEG with your [exposure, white balance and crop](adjust), rotated as on screen.
            @ folder | Folders | Each shoot in a folder of its own, if you like.

            ## Copy and paste
            Press **Command-C** on selected photos or on a large one, and **Command-V** where they should go:

            @ folder | Another shoot | Choose it in the library's sidebar and paste, or right-click it and choose **Paste Photos**. Marks, drawings, captions and [adjustments](adjust) go along. Photos that you copied in the Finder can be pasted in the same way.
            @ macwindow | The Finder and other apps | The files go there just as the camera made them, a RAW together with its JPEG. Marks and adjustments stay in Clickstop. [Export](export) and {copyToFolder} hand them on.

            Pasting in Clickstop only ever copies. The originals stay where they are, no photo is replaced, and one that is there already is not copied again. **Edit > Undo** moves the copies to the Trash.

            > In the Finder, Option-Command-V moves files instead of copying them. Use Command-V, so that the shoot stays complete.

            ## Without copying
            Drag photos out of the library or the filmstrip into another app, or choose **Photo > Open With**. {showInFinder} shows the files.

            ! copyToFolder showInFinder
            """),
        Article("automation", "Shortcuts and AppleScript", "gearshape.2", "Let other apps work the camera, and let each new photo set off what you would do by hand.",
                words: "apple shortcuts automate automation script applescript javascript osascript siri spotlight action workflow run event trigger terminal", """
            ## Actions for Apple Shortcuts
            The Shortcuts app lists them under Clickstop. Some are ready to use there and in Spotlight.

            @ camera | Shooting | Take a photo, focus, start and stop a series or a movie. **Take Photo** waits until the photo is on the Mac and passes it on to the next action.
            @ dial.medium | Camera settings | Read and change any setting, make the photo brighter or darker by stops, or use a [saved setup](setups).
            @ folder | Shoots and photos | Start a shoot or a set, find photos by flag, stars and set, mark them, and send them to Lightroom Classic.
            @ command | Everything else | **Run Command** does what any key does, such as false color or the second display.

            Type values as you would say them: 5.6, 1/250, 400 or Daylight. If the camera does not have the value, the shortcut stops and says so.

            > Current versions of macOS run these actions only if Clickstop is signed with an Apple developer account. A copy that you built yourself lists them, and then says that it
            could not communicate with the app. **Settings > Automation** tells you which one you have. In such a copy, use the action **Run AppleScript** with the scripts below.

            ## Run a shortcut by itself
            Choose one in **Settings > Automation** for each of these moments:

            - A photo is saved. The shortcut gets its JPEG, or the RAW if there is no JPEG.
            - A photo is picked.
            - A series is finished. The shortcut gets all of its photos.
            - A set or a shoot starts. The shortcut gets the folder.
            - A camera connects. The shortcut gets its name.

            They run one after the other beside Clickstop, so shooting never waits for them. What a shortcut does in Clickstop does not start another one.

            > Shortcuts get the photo itself, not a copy. Let them write to another place if the original should stay as it is.

            ## AppleScript
            **Settings > Automation > Open Dictionary** shows every word in Script Editor. The first time, macOS asks whether the other app may control Clickstop. This takes one
            photo at each of three shutter speeds and picks the last one:

            $ tell application "Clickstop"
            $     start shoot "Bottles" in set "Green"
            $     set aperture to "8"
            $     repeat with speed in {"1/60", "1/125", "1/250"}
            $         set shutter speed to speed
            $         set lastPhoto to take photo without focusing
            $     end repeat
            $     set flag of lastPhoto to picked
            $     set stars of lastPhoto to 3
            $ end tell

            This sends the photos with five stars to Lightroom Classic and goes on with the next set:

            $ tell application "Clickstop"
            $     send to Lightroom (photos whose stars is 5)
            $     next set
            $ end tell
            """),
    ]
}
