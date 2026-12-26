extension Handbook {
    static let choosing: [Article] = [
        Article("marks", "Flags, stars and colors", "star", "Say what you think of a photo with one key, anywhere in the app.", step: "mark", words: "rating rate label pick reject keeper favorite tag undo", """
            @ flag | {pick} | Pick. This one is good.
            @ xmark | {reject} | Reject. It stays on the Mac, gets dimmed and is left out later. **Nothing is ever deleted.**
            @ star | {stars} | Stars. {noStars} takes them away.
            @ tag | {labels} | Red, yellow, green and blue label.
            @ eraser | {clearMarks} | Clears flag, stars and color. To take one mark away, press its key again.

            These work on an open photo, on chosen photos in the library, and on photos that are still on a card. {=⌘Z} takes back every mark, one after the other.

            ## One mark, or several
            A photo stays on screen when you mark it, so that it can get stars and a color. If one mark is enough for you, turn on **Settings > Marking > Auto-advance on rating**.

            ## Where marks go
            Marks are kept beside the photos and not in them. They go along to [Lightroom Classic](lightroom) and into [copies](copies).

            ! pick reject clearMarks noStars star1 star2 star3 star4 star5 red yellow green blue purple
            """),
        Article("culling", "Culling", "rectangle.stack", "Hundreds of photos to a few good ones, without waiting for a single one.", step: "cull",
                words: "choose select edit sort best burst group compare fast review selects", """
            Choose a shoot in the library and press {openLarge@grid}. The next photos are opened before you reach them, so each appears at full size at once.

            @ arrow.left.arrow.right | From photo to photo | {nextPhoto@culling} and {previousPhoto@culling}, or swipe. {firstPhoto} and {lastPhoto} go to the ends.
            @ arrow.up.arrow.down | From group to group | Photos taken in one go are a group. {nextGroup@culling} and {previousGroup@culling} jump over the rest of it.
            @ checkmark.rectangle.stack | Keep one | {keepOnly} keeps this photo and rejects the others of its group.
            @ rectangle.split.2x1 | Compare | {compare} puts up to four photos of the group side by side with one shared zoom. {=Tab} goes around, and marks go to the chosen one.
            @ plus.magnifyingglass | Check the focus | {zoom@culling} zooms to 100% where the camera focused, and stays there from photo to photo.
            @ person.crop.square | Faces | {closeUps}, or the button beside the photo, shows the faces large.
            @ questionmark.circle | What is left | {nextUnrated@culling} goes to the next photo without a mark.

            {=Esc}, or the arrow at the top left, goes back to all photos.

            This is the same page as for a photo that you open beside the live view, with the same buttons and keys. Drag the bars beside the filmstrip and the column to resize them. For a vertical photo the filmstrip moves to the side, and if you run through many photos, it waits until you stop.

            ## A good order of work
            1. **First pass, fast.** Only {keepOnly} in bursts and {reject} for what is plainly wrong.
            2. **Second pass, picks.** Filter by unrated photos, and give {pick} to what you would show.
            3. **Third pass, stars.** Look at the picks only, and give stars to the best.

            How long the pause between two groups is, and what stands over the photo, is in the **Culling Options** of the toolbar.

            ! nextPhoto previousPhoto nextGroup previousGroup firstPhoto lastPhoto nextUnrated compare keepOnly closeUps openLarge backToLibrary
            """),
        Article("marking-buttons", "Marking buttons", "rectangle.grid.2x2", "Zones on the photo in the filmstrip, for a finger or four keys.", step: "zones",
                words: "touch zones quadrant rate label customize overlay buttons R B fast cull", """
            The two buttons beside the filmstrip divide the chosen photo into zones. At first **Rate** has a flag and stars, and **Label** has four colors.

            1. Press the key on the button, or click it. The zones appear on the photo in the filmstrip, never on the large picture.
            2. Tap a zone, or press its number.
            3. Press **and hold** a zone for its second action. Swipe across to go to the next photo without leaving the strip.
            4. The button or {=Esc} puts the zones away.

            ## Make your own
            Control-click a button and choose **Edit**, or choose **Photo > Edit Marking Buttons**. You change it on a real photo:
            @ rectangle.split.2x2 | Zones | Two to six, of any size. Drag the handle between them, or drag one zone onto another to swap them.
            @ list.number | Actions | What a tap and what holding does, also several steps in a row: pick, five stars, next photo.
            @ paintpalette | Look | Name, icon, colors, key, and where it is shown.
            @ square.and.arrow.up | Share | Export a button for another Mac.

            Up to six buttons fit. **Fast Cull**, **Client**, **Bursts** and **Stars** are ready to use.

            > If the rating button has the key R, pressing R and then L or R right after it still [rotates](zoom).

            ! editMarkingButtons
            """),
        Article("suggestions", "Suggestions", "sparkles", "Closed eyes, missed focus and the best of a burst, as a hint and never as a verdict.",
                words: "ai best sharp eyes closed blurry soft taste learn automatic", """
            While you cull, Clickstop looks at each photo and writes what it noticed on it: **Eyes closed**, **Soft**, blown highlights, or **Suggested best** of its group, with the reasons.
            It never marks a photo by itself.

            ## It learns from you
            Each time you mark one photo of a group better than another, Clickstop learns a little about your taste. After 25 groups it begins to suggest by it, but only if that finds your pick more
            often than the usual rules do. **Settings > Suggestions** shows how often it is right, and lets you start over.

            **Learn from Past Shoots** in the same place looks through photos you have already marked.

            Everything runs on this Mac. To turn the hints off, use **Culling Options** in the toolbar.

            > The hints have been tried on made-up photos and on few real ones. Look before you reject.
            """),
        Article("adjust", "Exposure, white balance and crop", "slider.horizontal.below.sun.max", "Give a photo a first look. The file stays as the camera wrote it.",
                words: "adjust edit brightness brighter darker warmer cooler temperature tint gray eyedropper neutral crop aspect ratio straighten preset look develop", """
            Three sliders stand first in the column beside every open photo. {adjust} hides them, and shows them again. Drag them, scroll over them, or click a number to type one. Double-click a name to set it back.

            @ sun.max | Exposure | Five stops either way, with a mark for each. {brighter} and {darker} change it by a third of a stop, as on the camera.
            @ thermometer.medium | Temp and tint | The color temperature of a RAW in kelvin and its tint, on the same scale as in Lightroom. They start where the camera had them. {warmer} and {cooler} change the temperature.
            @ eyedropper | White balance with a click | Click the eyedropper, and then something in the photo that should be gray.
            @ crop | Crop | {crop} shows the frame. Drag its edges, corners or inside, choose a shape below, and press {=Return}. Scrolling makes it larger or smaller, and {=Esc} leaves it as it was.
            @ circle.lefthalf.filled | Compare | {showOriginal} shows exposure and colors as the camera made them, and again as you adjusted them.

            ## The same look for more photos
            The menu at the top right of the sliders gives the look to the photo's group or to all photos. While shooting it also has **Use for New Photos**: from then on each photo arrives
            with this look, and a line below the sliders says so until you press **Stop** or start another shoot. A crop only goes to photos held the same way.

            ## What it is, and what it is not
            A RAW is developed again from what its sensor saw, so bright skies come back as far as the file has them. The look the camera gave the photo, with its picture style, stays the
            starting point. What you [export](export) is made the same way.

            A photo that is only a JPEG has no color temperature any more. There, temp and tint go from -100 to 100 from where the colors are, and white that is blown stays white.

            ## In Lightroom Classic
            Photos that go to [Lightroom Classic](lightroom) take exposure, temperature, tint and crop along, as normal settings that you can go on changing there. A change here later on sets
            these four again. Lightroom has its own idea of colors and contrast, so the photo does not look exactly the same there. Of a RAW and JPEG, only the RAW gets them.

            > The client's web page gets the photo as it was taken, without these changes.

            ! adjust crop showOriginal brighter darker warmer cooler
            """),
        Article("drawing", "Draw on a photo", "pencil.tip.crop.circle", "Circle it, point at it, and send it to the retoucher.", words: "sketch annotate markup retouch notes arrow circle pen", """
            {draw} turns drawing on. Choose a pen, an arrow or a circle, and a color. Shift keeps an arrow straight and a circle round. {=⌘Z} takes back a line, and {=Esc} ends.

            {showDrawings} shows or hides all drawings.

            Drawings are kept beside the photo, which never changes. [Copies](copies) can carry a JPEG with the drawing on it.

            ! draw showDrawings
            """),
        Article("client-preview", "Client preview", "person.and.background.dotted", "Another background behind a copy, to agree on a direction.", words: "background removal cutout replace backdrop mockup composite", """
            {clientPreview} opens the photo with its subject cut out. Put behind it:
            @ wand.and.rays | Its own background | Cleaned up or blurred.
            @ paintpalette | A color | With or without a shadow.
            @ photo | A picture | From a file.

            Save the copy or share it. It is kept under "Client Previews" in the shoot, and the photo itself stays as it is.

            > It is a rough copy to talk about, not a retouch. Look at the edges before you send it.

            ! clientPreview
            """),
    ]
}
