extension Handbook {
    static let shooting: [Article] = [
        Article("dials", "Dials", "dial.medium", "Shutter speed, aperture, ISO and compensation turn like the ring of a lens.", step: "dial",
                words: "exposure triangle settings scroll drag f-stop iso shutter aperture ev change value", """
            There are five ways to change a value, and they all do the same:

            @ computermouse | Scroll | Point at a dial and scroll. No click is needed.
            @ hand.draw | Drag | Pull the ring sideways with the mouse or a finger.
            @ cursorarrow.click | Click a value | The ring turns to it.
            @ keyboard | Keys | {shutterSpeed}, {aperture}, {iso@live} and {compensation@live} choose a dial. {valueUp} and {valueDown} turn it.
            @ character.cursor.ibeam | Type | Double-click the dial, or press {typeValue}, then type the value: 250, 2.8 or 400.

            The ring turns and the blue dot stays. The dot marks where to read.

            ## Your own dials and buttons
            {customizeControls}, or the round button beside the shutter button, opens the choice. So does a right click on any dial or button.

            @ checkmark.square | On and off | A check mark shows a dial or a button. Fewer dials are larger.
            @ arrow.up.arrow.down | Order | Drag a line up or down.
            @ arrow.counterclockwise | Reset | Brings back shutter speed, aperture, ISO and compensation, and the six buttons the app comes with.

            The same choice is in **Settings > Layout**, and a [setup](setups) keeps it with everything else.

            ## Dials that come by themselves
            **Compensation** is there whenever the camera chooses a value, also when you have switched it off: on P, Tv, Av and Fv, and on M with the ISO on Auto. On M with a fixed ISO it has no effect, so it turns gray and says so. The **color temperature** comes while the white balance is on Kelvin.

            ! shutterSpeed aperture iso compensation kelvin valueUp valueDown typeValue customizeControls

            > If a dial changes when you only wanted to scroll past, turn scrolling off or slow it down in [Settings > Shortcuts](pointer).
            """),
        Article("modes", "Shooting modes and Auto", "a.circle", "Who decides about the exposure: you, the camera, or both.", step: "auto",
                words: "fv flexible priority av tv p m manual aperture priority program lock meter exposure compensation", """
            The modes stand in the middle of the toolbar. {modes} choose them in that order. On a camera with a real mode dial, such as the EOS 5DS R, the dial on
            the camera decides, and Clickstop shows which one is on.

            @ m.circle | M | You set all three. The best choice for flash and for sets that have to match.
            @ a.circle | Av and Tv | You set the aperture or the shutter speed, and the camera the rest. Its dial has a blue **Auto** and turns by itself. You can't turn it, but compensation, ISO and light move it.
            @ f.circle | Fv | Each value by itself is yours or the camera's. The most flexible mode, and all of it is in reach here.

            ## What the camera chooses
            A dial on Auto shows what the camera would take now. After a change, Clickstop wakes the camera's meter with a short half press, without focusing or taking a photo. If only the light has changed, point at the dial to measure again.

            @ arrow.left.and.right | At the end | **Widest**, **slowest** or another such word says that the camera can go no further with this value.
            @ exclamationmark.triangle | May be too dark or too bright | Everything on Auto is at its end. Change a value you have set yourself, or the light.
            @ number | Last 800 | Some cameras do not say which ISO they will choose. The dial then shows the ISO of the last photo.

            ## Fv in practice
            1. Everything begins on Auto. The dials show what the camera would take right now.
            2. **Turn a dial to lock its value.** The other values go on following the light.
            3. **Give it back.** {resetValue}, or a click on Auto, lets the camera choose the value again. {resetExposure} gives back all of them.
            4. Exposure compensation is always there on Fv. It makes the camera's own choices brighter or darker.

            Example for food by a window: lock f/4 and 1/200, leave ISO on Auto, and correct the look with compensation as clouds pass.
            """),
        Article("camera-settings", "File format and camera settings", "camera.aperture", "RAW, cRAW, JPEG and its size, and everything else the camera lets the Mac change.", step: "format",
                words: "raw craw c-raw jpeg jpg size quality drive metering af mode area picture style aspect ratio electronic shutter", """
            ## The buttons below the dials
            Click a button to open its values as a grid, or press its key. The arrow keys move in the grid, and {=Return} closes it.

            @ photo | File format | RAW, cRAW or none, and beside it the size of the JPEG. In the open grid, Up and Down change the RAW, Left and Right the JPEG.
            @ thermometer.medium | White balance | Presets, Kelvin, or [from something gray](color).
            @ square.stack.3d.down.right | Drive | One photo at a time, continuous, or the camera's own timer. With continuous, holding {takePhoto} takes a burst.
            @ circle.dashed | Metering | What the camera looks at when it chooses the exposure.
            @ scope | Focus mode and area | One Shot holds the focus. Servo follows. Face and Tracking finds people by itself.

            {cameraSettings@live} opens the list with everything, also picture style, aspect ratio and shutter type. What is dimmed there cannot be changed now, often because
            of the shooting mode.

            ## RAW and JPEG are one photo
            If the camera takes both, both files are kept. You see one photo, the RAW, and a mark counts for both. To save time on a slow cable, **Settings > Files** can
            leave the RAWs on the card while you shoot. [Import](import) brings them in later under the same names.

            ## Give them keys
            These have no key at first, apart from white balance and drive. Set the ones you need in [Settings > Shortcuts](shortcuts).
            ! quality whiteBalance drive metering focusMode focusArea pictureStyle aspectRatio shutterType cameraSettings
            """),
        Article("color", "White balance", "eyedropper", "Neutral color from one click on something gray.", words: "kelvin temperature color cast gray card grey tint warm cool", """
            1. Open the white balance with {whiteBalance} and choose **From something gray**.
            2. Click a gray card, or anything gray or white, in the live view. A white that is blown does not work.
            3. The white balance goes to Kelvin with the color temperature that makes this spot neutral, and a dial for it appears.

            From then on, turn the Kelvin dial to make the picture warmer or cooler on purpose.

            > A camera changes only the color temperature this way, not the tint between green and magenta. With LED or fluorescent light, correct the rest in the RAW.

            ! whiteBalance neutral kelvin
            """),
        Article("take", "Taking photos", "camera", "One key, one button, or the camera in your hand.", step: "shoot", words: "shutter release trigger burst fire capture self-timer hold", """
            @ space | {takePhoto} | Focuses and takes the photo.
            @ scope | {takeWithoutFocus} | Takes it at once and leaves the focus where it is.
            @ button.programmable | The round button | The same with the mouse or a finger. During a series it stops the series.
            @ camera | The camera's own button | Works as always. The photo arrives just the same.

            ## Bursts
            Set **Drive** to continuous. A short press takes one photo, and holding {takePhoto} or the round button goes on until you let go.

            ## If you focus by hand
            {focusBeforeShot} turns focusing before each photo off and on. Turn it off for anything on a tripod that does not move: it is faster, and the focus cannot jump.
            If the camera finds nothing to focus on, Clickstop offers to take the photo without focusing.

            ## What happens to the photo
            It stays on the card, is copied to the shoot's folder, gets its name, and appears in the filmstrip. If you have
            [a second drive](safety), it goes there a moment later. If the cable comes out, photos taken with the camera's own button are collected when it is back.

            ! takePhoto takeWithoutFocus focusBeforeShot
            """),
        Article("focus", "Focus", "scope", "Click where it should be sharp, or move the lens in steps finer than a finger can.", step: "focus",
                words: "autofocus manual focus peaking sharp af mf magnify lens steps near far", """
            ## Click
            Click the place in the live view. The frame is white while the camera focuses, green when it is sharp, and a broken line if it found nothing to hold on to.

            ## In steps
            {focusControls} opens the focus bar below the picture.
            1. Choose **small, medium or large** steps.
            2. Drag the ring, scroll over the picture, or press {focusNearer} and {focusFarther}. {focusMuchNearer} and {focusMuchFarther} take large steps.
            3. The picture is magnified by itself while the lens moves, and goes back a moment later. The switch for that is in the bar.

            > The switch on the lens has to stand on **AF**, or the camera cannot move it.

            ## See what is sharp
            @ plus.magnifyingglass | Magnify | {zoom@live} shows 5 times, then 10 times. Drag to look around.
            @ sparkles | Peaking | {peaking} draws a colored line along sharp edges. Color and strength are in the grid line inspector, {inspector}.
            @ dot.viewfinder | Focus points | {focusAreas@live} shows where the camera focuses, as in its own viewfinder.
            @ camera.aperture | Depth of field | {depth} closes the lens to the aperture of the photo, so that you see how much is sharp.

            ! focusControls focusNearer focusFarther focusMuchNearer focusMuchFarther peaking depth zoom
            """),
        Article("series", "Brackets, stacks and intervals", "square.stack", "One press, many photos, and the camera as it was before when they are done.", step: "stack",
                words: "bracketing hdr focus stacking intervalometer timelapse time lapse bulb timer long exposure schedule", """
            {series} opens the panel. What you choose stands on the shutter button until you choose **Reset to One Photo**.

            @ plusminus | Bracket | 3 to 19 photos with different shutter speeds, apertures or ISO values. **Automatic** takes the shutter speed on M and the compensation where the camera sets the exposure.
            @ square.3.layers.3d | Focus stack | Photos from near to far, for a product that has to be sharp all the way.
            @ timer | Bulb | Exposures as long as you like. Clickstop sets the camera to B and back. A camera with B on a mode dial needs the dial there first.
            @ repeat | Repeat | A timelapse, or any of these again: every few seconds or minutes, a number of times or until you stop it.
            @ calendar | Schedule | Starts and ends by the clock, also on chosen days of the week. Leave the Mac open and on power.

            {takePhoto} starts the series, and {takePhoto} or {=Esc} stops it. The Mac stays awake while it runs. The panel says beforehand how long it takes and whether it fits on the card.

            ## A focus stack, step by step
            1. Set the exposure on M, and put the camera on a tripod.
            2. {focusControls} opens the focus bar. Choose small steps for close work.
            3. Move the lens until the **nearest** part is sharp, and click **Set Stack Start**.
            4. Move it until the **farthest** part is sharp, and click **Set End**. The lens goes back to the start by itself.
            5. {takePhoto} takes the stack.

            Turn on **Each stack in its own folder** if a stacking program picks them up from there. Clickstop previews the result, but the final picture is made there.

            ## Is anything missing?
            Open a photo of the series and press {combine}. Clickstop lays the photos on each other and shows the sharp picture of a stack, or the light and dark parts of a bracket, at 2,560 pixels. It works for any photos: choose them in the library, or put them side by side.

            @ viewfinder | Gaps in focus | The card beside the picture says whether it gets soft between two photos, and about how many it takes.
            @ sun.max | Lost light | It says how much is white, or black, in every photo of a bracket.
            @ map | Where | The map shows which photo is sharp where, or where light is lost.
            @ square.and.arrow.down | For the client | **Save JPEG** puts a copy into the folder Client Previews. Your photos stay as they are.

            Flags, stars and colors go to all photos of the series while the preview is open.

            > If the last photo is not sharp at the far end, take a few photos more in the panel. Lenses do not return to exactly the same place.
            """),
        Article("movies", "Movies", "video", "Recorded on the card, and copied to the Mac afterward.", words: "video film record clip live view", """
            Choose **Camera > Record Movie**. Clickstop copies the movie when it has ended. Photos go first, so you can go on shooting. A movie of over 4 GB cannot be sent whole
            over the cable: it stays on the card, and a card reader brings it in. **Copy Movies to This Mac** in the same menu turns the copying off.

            **Camera > Record Live View** makes a small movie of what the live view shows, for a client or for behind the scenes. It works while you take photos.

            ! recordMovie recordLiveView
            """),
        Article("cameras", "Several cameras", "camera.on.rectangle", "One from the front, one from above, all into the same shoot.", words: "multiple second camera two bodies angle", """
            Connect a second camera by USB. It joins the first one, and photos of both go into the shoot.

            @ arrow.triangle.2.circlepath.camera | Change the picture | {nextCamera} shows the next camera. Live view and dials are for the one on screen.
            @ camera.badge.ellipsis | All at once | Turn on **Take photos with all cameras** in the camera panel of the toolbar. One press fires them all, a moment apart.
            @ textformat | Tell them apart | Add the camera to the [file names](names).

            Series, bursts and the Record Movie command use the camera on screen. Movies you start on another camera itself are copied too.

            If a cable comes out, that camera's waiting photos are copied as soon as it is back.

            ! nextCamera allCameras
            """),
        Article("setups", "Setups", "bookmark", "Bring back a whole way of working with one key.", step: "setups", words: "preset save settings recall workspace profile", """
            Set the camera and the screen as you like them. Then choose **Setups > Save Current Setup** in the toolbar and give it a name.
            {setups} bring back the first nine.

            A setup keeps five things, and you can leave out any of them in **Settings > Setups**:

            @ camera.aperture | Camera settings | Exposure, file format, white balance, drive and focus.
            @ grid | Grid lines and assistants | What lies over the picture, the crop and the warnings.
            @ rectangle.split.2x1 | Layout and dials | Where the panels stand, and which dials there are.
            @ square.stack | Series | What one press does.
            @ folder | Files and photo info | Names, RAW folders, Lightroom, captions and keywords.

            Their order in Settings decides which key each has. **Update to Current** saves a setup anew with how everything is now.

            ! saveSetup setup1 setup2 setup3 setup4 setup5 setup6 setup7 setup8 setup9
            """),
    ]
}
