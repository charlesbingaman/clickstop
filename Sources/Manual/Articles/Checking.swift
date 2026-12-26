extension Handbook {
    static let checking: [Article] = [
        Article("light", "Histogram and warnings", "chart.bar.xaxis", "See light and color as numbers, before the photo and after.", step: "histogram",
                words: "exposure clipping blown highlights zebra blocked shadows waveform parade vectorscope zones scope false color rgb picker measure", """
            {histogram@live} shows the histogram, over the live view and beside a photo you have taken. The second button at the top right of the picture does the same.
            Over the live view it is small. Click it for all numbers, or drag it to another corner.

            ## Five views
            {nextScope}, a swipe or scrolling over the chart goes to the next one.

            @ chart.bar.xaxis | Histogram | How much of the picture is dark, middle or bright: all colors together, brightness, or each color. The scale is in stops from middle gray.
            @ waveform | Waveform | How bright it is at each place from left to right. A flat line on the background means that it is lit evenly.
            @ rectangle.split.3x1 | RGB Parade | The same for each color. On something gray, all three reach the same height.
            @ circle.grid.cross | Vectorscope | Hue and saturation. Skin of every tone lies near the line, whatever its brightness.
            @ square.stack.3d.down.right | Zones | How much is in each of eleven steps from black to white. Click a zone to mark it in the picture.

            ## Measuring points
            Control-click a place in the picture and choose **Add Measuring Point**. Up to four stay in place, from the live view to the photos, and show the difference between them in stops.
            That is how you set the background exactly one stop above the product, or see tomorrow whether the light is the same.

            ## Warnings on the picture
            @ sun.max | {highlights@live} | Paints red what is so bright that its detail is lost.
            @ moon | {shadows@live} | Paints blue what is so dark that its detail is lost.
            @ paintpalette | {falseColor} | Gives each brightness a color of its own. Even light on a background shows as one color.
            @ circle.lefthalf.filled | {mono} | Shows the live view in black and white, to judge light without color. The photos stay in color.

            Drag the two lines in a photo's histogram to change where the warnings start, or set them in **Settings > Marking**.

            ## Color under the pointer
            While the histogram is on, point at anything in the picture to read its color. Three equal numbers are a neutral gray.

            > For a RAW, Clickstop measures the JPEG inside it, and says so. The RAW usually holds more in the highlights than the picture shows. The live view shows the light that is there now, so it knows nothing of your flash.

            ! histogram nextScope highlights shadows falseColor mono assistants
            """),
        Article("grid-lines", "Grid lines and crops", "grid", "Thirds, spirals, safe areas, a crop, or lines of your own.", step: "grid",
                words: "overlay composition rule of thirds golden ratio spiral crop aspect ratio 4:5 square level horizon guides", """
            {overlays@live} turns the lines on and off, as does the third button at the top right of the picture. The **arrow below that button** opens the designs: click one to change,
            or Shift-click to show several at once. {nextGrid@live} goes to the next design.

            ## Make them yours
            {inspector} opens the grid line inspector while you shoot.
            @ paintbrush | Look | Color, thickness, opacity and dashes for each design.
            @ square.stack | Sets | Keep one set for the catalog, one for stories and one for food, and change between them.
            @ crop | Crop | Any shape, such as 4:5 or 16:9. Outside it the picture gets darker. The photo itself is not cut.

            ## Your own lines
            {ownLines} lets you place lines. Drag a line to move it. Scroll over the picture, or hold Shift and press the arrow keys, to rotate it by a tenth of a degree.
            {=Delete} removes it, and {=Return} ends.

            ## On photos too
            The same lines and crop can lie on a photo you have taken, with the same key.

            ! overlays nextGrid ownLines inspector mirror
            """),
        Article("picture-overlay", "A picture over the live view", "square.on.square.dashed", "Match a layout, an earlier photo or last year's catalog.", step: "layover",
                words: "overlay onion skin layout template ghost opacity match previous photo pdf mockup", """
            {pictureOverlay} lays a picture over the live view.

            @ photo.on.rectangle | The last photo | That is what you see at first: move the next item to where the last one stood.
            @ doc.richtext | A layout | Drop a file on the live view, or choose one in the inspector, {inspector}. Transparent places in a PNG stay clear.
            @ photo | Any photo of the shoot | Open it and choose **Photo > Lay Over Live View**.

            Scroll over the live view to fade it. In the inspector you can move, scale, rotate and flip it, and choose how it mixes: **Difference** turns black where the two agree.

            ! pictureOverlay layOver
            """),
        Article("zoom", "Zoom, rotate and mirror", "plus.magnifyingglass", "Look closely, or look the right way round.", step: "zoom", words: "magnify enlarge 100% turn upside down flip overhead vertical portrait orientation", """
            @ plus.magnifyingglass | Live view | {zoom@live} magnifies 5 times, and again 10 times. Or pinch where you want to look. Drag to move.
            @ photo | Photos | Click a photo to see it at 100% at that place, or press {zoom@photo}. The zoom stays on the same spot from photo to photo.
            @ rotate.left | Rotate | Hold the camera vertically and the live view is upright by itself. {rotateLeft} or {rotateRight} rotates it by hand. With a photo open they rotate that photo. More in [Vertical shooting](vertical).
            @ arrow.left.and.right.righttriangle.left.righttriangle.right | Mirror | {mirror} mirrors the live view, for someone who sees themselves in it.

            Rotating and mirroring are only for your eyes. Files are never changed, so copies and the client's page show the photo as it was taken.

            ! zoom rotateLeft rotateRight mirror
            """),
        Article("vertical", "Vertical shooting", "rectangle.portrait", "Turn the camera, and the live view and the window turn with it.",
                words: "portrait orientation upright autorotate rotate tall grip level overhead 9:16 filmstrip side", """
            Hold the camera vertically and the live view is upright a moment later. The filmstrip moves to the side opposite the controls, so the picture has the whole height of the window. Turn the camera back and everything is as before.

            Focus points, grid lines, crop, histogram and the client's display turn with it. A click still focuses where you click.

            ## When the camera is not enough
            @ rotate.right | By hand | {rotateLeft} and {rotateRight} rotate the live view. That wins until you hold the camera another way.
            @ arrow.down.to.line | Over a table | Looking straight down there is no up, so the picture stays as it was. Rotate it by hand once, and it is the same the next time.
            @ lock.rotation | Always the same | {autoRotate} stops the live view from turning with the camera, and starts it again. **Rotated** in the assistants, {assistants}, has the same choice.

            A camera that does not say how it is held turns the live view with the first vertical photo that arrives.

            ## The window
            In **Settings > Layout** you choose whether the photos move aside for a vertical picture. The two layouts with a panel at each side are there too, if you like them all the time.

            While a photo is open, the window follows that photo and not the camera, also in the library and on a card. If you run through many photos, it waits until you stop.

            ! rotateLeft rotateRight autoRotate
            """),
        Article("look", "The photo you just took", "photo", "Check it at full size without leaving the set.", step: "look", words: "review playback preview newest last photo info metadata exif compare column", """
            Each new photo is large for two seconds, and then the live view is back. {switchView} or a click keeps it open, and any other key ends it. This is only so while the camera is set to single shots. In every other drive mode, during series and movies, and while you focus or line something up, the live view stays. The switch for it is in **Settings > Layout**.

            {switchView} opens the newest photo and goes back to the live view. Or click any photo in the filmstrip. {nextPhoto@photo} and {previousPhoto@photo} go through the set.

            ## Beside the photo
            It is the page that you know from [culling](culling), with the same buttons and keys. [Adjust](adjust), the histogram, the info and close-ups take the place of the dials for as long as a photo is open, in this order, and nothing lies over the picture. The cross closes them.
            {adjust}, {histogram@photo} or {photoInfo@photo} brings them back, as do the buttons beside the photo.

            **Info** is what the camera wrote: exposure, mode, metering, flash, white balance, lens and serial numbers. Over the live view, {photoInfo@live} shows what the
            camera is set to now, with the exposure in large type, its battery, the room on the card, and the name of the next photo.

            ## What you can do with it
            @ star | Mark it | {pick}, {reject} and {stars} work at once. See [Flags, stars and colors](marks).
            @ rectangle.split.2x1 | Compare | Command-click photos in the filmstrip, or press {compare}, to see them side by side.
            @ dot.viewfinder | Check the focus | {focusAreas@photo} shows where the camera focused.
            @ hand.draw | Drag it out | Drag a photo from the filmstrip into Mail, Messages or the Finder. That makes a copy.

            The arrow at the top left leads back to the live view, as {switchView} and {=Esc} do. If a new photo arrives while you look at one, yours stays on screen.

            ! switchView newestPhoto liveView photoInfo firstPhoto lastPhoto
            """),
    ]
}
