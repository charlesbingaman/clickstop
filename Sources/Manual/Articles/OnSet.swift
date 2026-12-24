extension Handbook {
    static let onSet: [Article] = [
        Article("set-watch", "Watch the set", "eye", "Find out about a bumped camera or a dead flash after one photo, not after fifty.", step: "watch",
                words: "watchdog compare reference consistency light camera moved flash misfire continuity props", """
            Turn it on in **On Set**, {onSet}. Then take a photo that everyone agrees on and mark it with {pick}. It becomes the reference of this set, and each new photo is compared with it.

            The line under the picture says what is different:
            @ camera.metering.center.weighted | Camera | "Camera moved 2% of the frame to the left", with how far it turned or came closer.
            @ lightbulb | Light | "Left side is 1.2 stops darker. A light may not have fired."
            @ thermometer.medium | Color | Warmer or cooler, greener or more magenta.
            @ cube | Props | What moved, came or went. People are left out.

            ## See it
            Click the line to see the place in the photo. {flipReference} goes back and forth between the photo and its reference, so that you see at once what moved.
            If the change was on purpose, click **Use as Reference**, and the next photos are compared with the new one.

            In On Set you choose how you are told, silent, with a sound, or aloud, how small a change is mentioned, and which photo is the reference.

            ! onSet watchSet useReference flipReference
            """),
        Article("dust", "Dust and hair", "sparkle.magnifyingglass", "Clean it on the table, not in Photoshop.", step: "dust", words: "speck lint scratch fingerprint clean retouch flaws spots", """
            {findFlaws} looks for dust in the newest photo, or in the one that is open. Turn on **Look for dust and hair in new photos** in On Set to have each new photo checked.

            1. The line under the picture says how many places there are. Click it.
            2. Clickstop shows the first place at 100%, with a ring around it.
            3. {=Right} goes to the next, {=Left} to the one before, and {=Esc} ends.
            4. {=Delete} takes a place off the list for this set, if it belongs there.

            It finds specks, hairs and lint, a label that is not straight, and a lens that may be smudged. It does **not** find fingerprints, or a hair that lies
            dead straight.

            > On enamel, stone or wood, everything looks like dust. Pick one clean photo, and from then on only what is new is shown.

            ! findFlaws
            """),
        Article("group-shots", "Group shots", "person.3", "Who still needs a good photo?", step: "follow", words: "blink eyes closed team family faces everyone", """
            Turn on **Follow everyone in group shots** in On Set, {onSet}. Clickstop follows each face through the photos of a group and says under the picture who has no good one yet, because
            of closed eyes or a look away.

            **Compare Faces of the Group** opens a table with everyone in every photo. The best of each person has an outline, and faces with closed eyes are dimmed.
            Click a face to open its photo.

            It helps to choose two or three photos to put together later. Clickstop does not put them together itself.

            > It has been tried with made-up faces and not yet on many real groups. Treat it as a second pair of eyes.
            """),
        Article("voice", "Voice control", "waveform", "For when your hands are full of plates.", step: "voice", words: "microphone speech speak commands hands-free siri talk", """
            {voice} turns it on and off. The microphone in the line under the picture shows that it listens, and what it heard. Begin with "Camera", so that talk on the set does not set anything off.

            @ camera | Shooting | "Camera, shoot." "Focus." "Next set." "Next set called blue cups."
            @ sun.max | Light | "Two stops down." "A third of a stop up." "Brighter." "f 5.6." "ISO 400." "Shutter 1/250." "5600 kelvin."
            @ star | Marks | "Mark that one." "Reject." "Four stars." "Red." "Clear marks." "Undo."
            @ photo | Photos | "Next photo." "Previous photo." "Latest." "Zoom." "Compare." "Live view."
            @ eye | Set | "Use as reference." "Check for dust."
            @ microphone.slash | End | "Stop listening."

            You can say several at once: "Camera, next set, two stops down, mark that one."

            In On Set you can choose another name to listen for, go without a name, and choose whether it answers with a sound, a voice, or not at all.

            ## If it does not hear you
            On Set shows how loud the microphone is, what was heard last, and lets you choose another microphone. The line under the picture says what is wrong: no permission, a microphone that is muted or unplugged, or sound without words.
            Wireless headphones take a second to turn their microphone on, and play music in call quality meanwhile.

            It needs macOS 26, understands English, and asks once for the microphone. Sound is worked out on this Mac and not kept.

            ! voice
            """),
        Article("client", "Show it to the client", "person.2", "On a second display, or on the phone in their hand.", step: "client", words: "second screen monitor tv ipad iphone share hearts notes remote review", """
            Open the **Client** button in the toolbar.

            ## A second display
            {clientDisplay} opens a window without any controls. If a second display is connected, it fills that one. Choose whether it shows the newest photo or the live view, and whether the file name, the crop
            and the grid lines are on it.

            ## Phones and tablets
            Turn on **Share on this network**. Clickstop shows a code: point the phone's camera at it, and the photos of this shoot open in the browser. No app is needed.
            @ heart | Hearts | A heart on the phone can become a pick, five stars or a purple label here.
            @ text.bubble | Notes | Notes stand under the photo in Clickstop, at the place that was tapped.

            The page is open only while sharing is on, and only for someone with the link, which is new each time. It is not encrypted, so use a network you trust.
            Nothing goes to the internet, and the page cannot change or delete a photo.

            ! clientDisplay shareWithClient
            """),
        Article("night", "Night Mode", "moon", "A display that does not blind you or light the set.", words: "dark red astronomy night concert dim screen brightness", """
            {nightMode} darkens and reddens the whole display, for stars, fireworks or a dark set. Choose how dark and how red in the panel of its button, which waits in
            **View > Customize Toolbar**.

            The colors on screen are wrong while it is on, so do not judge photos by them. The Mac's own colors come back when you turn it off or quit.

            ! nightMode
            """),
    ]
}
