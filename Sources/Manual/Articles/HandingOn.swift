extension Handbook {
    static let handingOn: [Article] = [
        Article("lightroom", "Lightroom Classic", "photo.stack", "Photos appear in the open catalog as you shoot, in place and without a second copy.", step: "lightroom",
                words: "adobe catalog plug-in plugin collection preset develop send sync", """
            ## Once
            1. Click the camera button in the toolbar, or open **Settings > Lightroom**, and choose **Set Up Lightroom Classic**.
            2. Quit Lightroom Classic and open it again.
            3. In Lightroom, **Library > Plug-in Extras > Clickstop Status** says whether it works.

            ## While you shoot
            Turn on **Send photos as I shoot** in New Shoot. Each photo is then added to the open catalog where it is, in a collection for its set. A RAW and JPEG in the same
            folder are stacked. If Lightroom is closed, the photos wait and follow when it opens.

            @ slider.horizontal.3 | A look from the start | Choose a develop preset for the shoot. Each photo gets it once, when it is added.
            @ star | Marks | Flags, stars and colors go along, and later changes to them too.

            ## Afterward
            Choose photos in the library, or pick them while culling, then click **Send Picks**, or choose **Photo > Send to Lightroom Classic**.

            > Clickstop sends to Lightroom Classic. The cloud-based Lightroom has no way in for other apps. Add the folder there by hand.

            ! sendToLightroom sendDescription
            """),
        Article("copies", "Copy photos to a folder", "doc.on.doc", "For a client, a retoucher or another program, with all your marks.", step: "copies", words: "export deliver send xmp sidecar jpeg drive share finder open with photoshop", """
            Choose photos in the library, or pick them while culling, and press {copyToFolder}. If nothing is picked, the open photo is copied. The options are in the window where you choose the folder:

            @ doc | Files | RAW and JPEG, or only one of the two.
            @ star | Marks | Flags, stars, colors and captions in an XMP file beside each RAW, for Adobe's and other programs.
            @ pencil.tip.crop.circle | Drawings | A JPEG with the drawing on it, for each photo you drew on.
            @ folder | Folders | Each shoot in a folder of its own, if you like.

            ## Without copying
            Drag photos out of the library or the filmstrip into another app, or choose **Photo > Open With**. {showInFinder} shows the files.

            ! copyToFolder showInFinder
            """),
    ]
}
