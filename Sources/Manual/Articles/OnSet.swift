extension Handbook {
    static let onSet: [Article] = [
        Article("set-watch", "Watch the set", "eye", "Find out about a bumped camera or a dead flash after one photo, not after fifty.", step: "watch",
                words: "watchdog compare reference consistency light camera moved flash misfire continuity props", """
            Turn it on in **On Set**, {onSet}. Then take a photo that everyone agrees on and mark it with {pick}. It becomes the reference of this set, and each new photo is compared with it.

            When something is different, the photo gets an orange triangle in the filmstrip, with a few words in place of its name, and the On Set button a red number:

            @ camera.metering.center.weighted | Camera | "Camera moved 2% of the frame to the left", with how far it turned or came closer.
            @ lightbulb | Light | "Left side is 1.2 stops darker. A light may not have fired."
            @ thermometer.medium | Color | Warmer or cooler, greener or more magenta.
            @ cube | Props | What moved, came or went. People are left out.

            ## See it
            Click the On Set button. Under **Newest Photo** it says what was found, and **Open Photo** or **Show Where** leads there. Beside the open photo, the same stands at the foot of the column. {flipReference} goes back and forth between the photo and its reference, so that you see at once what moved.
            If the change was on purpose, click **Use as Reference**, and the next photos are compared with the new one.

            In On Set you choose how you are told, silent, with a sound, or aloud, how small a change is mentioned, and which photo is the reference.

            ! onSet watchSet useReference flipReference
            """),
        Article("dust", "Dust and hair", "sparkle.magnifyingglass", "Clean it on the table, not in Photoshop.", step: "dust", words: "speck lint scratch fingerprint clean retouch flaws spots", """
            {findFlaws} looks for dust in the newest photo, or in the one that is open. Turn on **Look for dust and hair in new photos** in On Set to have each new photo checked.

            1. **On Set**, {onSet}, says how many places there are. The photo also gets an orange triangle in the filmstrip if a place is new since your clean photo.
            2. **Go Through Them** shows the first place at 100%, with a ring around it.
            3. {=Right} goes to the next, {=Left} to the one before, and {=Esc} ends. The buttons for it are in the column beside the photo.
            4. **Ignore This Spot**, or {=Delete}, takes a place off the list for this set, if it belongs there.

            It finds specks, hairs and lint, a label that is not straight, and a lens that may be smudged. It does **not** find fingerprints, or a hair that lies
            dead straight.

            > On enamel, stone or wood, everything looks like dust. Pick one clean photo, and from then on only what is new is shown.

            ! findFlaws
            """),
        Article("group-shots", "Group shots", "person.3", "Who still needs a good photo?", step: "follow", words: "blink eyes closed team family faces everyone", """
            Turn on **Follow everyone in group shots** in On Set, {onSet}. Clickstop follows each face through the photos of a group. As long as there is none in which everyone looks good, with open eyes and toward the camera, the best one so far has an orange triangle, and On Set says how many people are missing.

            **Compare Faces of the Group** opens a table with everyone in every photo. The best of each person has an outline, and faces with closed eyes are dimmed.
            Click a face to open its photo.

            It helps to choose two or three photos to put together later. Clickstop does not put them together itself.

            > It has been tried with made-up faces and not yet on many real groups. Treat it as a second pair of eyes.
            """),
        Article("voice", "Voice control", "waveform", "For when your hands are full of plates.", step: "voice", words: "microphone speech speak commands hands-free siri talk natural language several settings at once stop quiet silent", """
            {voice} turns it on and off. While it is on, the On Set button shows a microphone with bars that move with the sound, and below the name of the shoot stands what was heard and done. Begin with "Camera", so that talk on the set does not set anything off.

            Talk as you would to an assistant, and say as much at once as you like: "Camera, f2.8, ISO 400, one hundredth of a second, and take a photo." Clickstop does it in the order in which you said it, and takes the photo once the camera has the new values.
            If a part cannot be done, such as a shutter speed that the camera chooses itself in Av, it says which and why, and does the rest.

            @ camera | Shooting | "Take a photo." "Take three photos." "Focus." "Start recording." "Next set." "Next set called blue cups."
            @ sun.max | Light | "Two stops down." "A bit brighter." "It's too dark." "Open up a third of a stop." "Wide open." "Raise the ISO to 800." "Faster shutter." "Half a second." "ISO auto." "Aperture priority."
            @ thermometer.medium | Color | "5600 kelvin." "A bit warmer." "White balance daylight."
            @ star | Marks | "Mark that one." "Reject." "Four stars." "Red." "Clear marks." "Undo."
            @ photo | Photos | "Next photo." "Previous photo." "Latest." "Zoom." "Compare." "Live view."
            @ eye | Set | "Use as reference." "Check for dust."
            @ microphone.slash | End | "Stop." "Be quiet." "Stop listening."

            For five seconds after a command, the next one needs no name. "Undo that" takes back the last sentence that changed the camera, or the last mark.

            ## Stop, and quiet
            "Stop" or {=Esc} ends what Clickstop is saying or doing, also a series. "Be quiet" turns its sounds and its voice off from then on. {voice} turns the microphone off at once.
            In On Set you can choose another name to listen for, go without a name, and choose whether it answers with a sound, a voice, or not at all. It answers once for each sentence, and does not listen to its own voice.

            ## If it does not hear you
            On Set shows how loud the microphone is, what was heard last, and lets you choose another microphone. Below the name of the shoot it says what is wrong: no permission, a microphone that is muted or unplugged, or sound without words.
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

            If a device cannot scan the code, open the address beside it in the browser and enter the number.

            The page is open only while sharing is on, and only for someone with the code, which is new each time. The panel lists who is in: **Remove** takes someone out and makes a new code for the next one.
            Everything the page shows and sends is encrypted, nothing goes to the internet, and the page cannot change or delete a photo.

            ! clientDisplay shareWithClient
            """),
        Article("phone", "Control from Phone or Tablet", "av.remote", "Stand beside the subject and shoot from any phone or tablet.", words: "remote control iphone ipad android samsung pixel wireless browser qr code number password security encrypted trigger self portrait assistant", """
            **Camera > Control from Phone or Tablet** opens a small window. Turn the switch on and point the device's camera at the code: the controls open in its browser. No app is needed, only the same network as this Mac. The camera
            stays connected to the Mac, by cable or over [Wi-Fi](wireless). Any iPhone, iPad, or Android phone or tablet with a browser from 2021 or later will do, and so will another computer.

            If a device cannot scan the code, open the address beside it in the browser and enter the six digits.
            @ viewfinder | Live view | Tap the picture to focus there. The frame turns green when it is sharp.
            @ dial.low | Dials | Choose shutter, aperture, ISO or compensation, then drag the dial. A tablet shows all four at once. **Auto** gives a value back to the camera.
            @ camera.circle | Shutter | One photo, or the series that is set up on the Mac. **Timer** waits 2, 5 or 10 seconds, so that you can step into the picture.
            @ slider.horizontal.3 | More | White balance, file format, drive and the other settings, a movie, or a photo without focusing.
            @ star | Photos | Tap a small picture to see the last photos large, give stars, pick or reject. The marks are the same as on the Mac.

            Photos are copied to this Mac and filed as always. The Mac stays awake while the switch is on and a camera is connected.

            ## Who can use it
            @ qrcode | One code, one device | A code is used up as soon as it has let a device in. A photo of your screen or a forwarded link opens nothing afterwards. **Connect Another Device** makes the next code.
            @ list.bullet | Who is in | The window lists every device. **Remove** takes one out at once. Turning the switch off takes everyone out.
            @ number | Wrong numbers | After ten wrong numbers only scanning works, until you make a new code.
            @ lock | Encrypted | Others on the network cannot read the live view, the photos or the commands, and cannot send any of their own.

            From a phone nobody can delete a photo or change a file, and the client's page has its own code that never reaches the camera.

            ## On a network you do not trust
            The browser still says "Not Secure" beside the address, because it knows only the certificates of websites. What that leaves open: someone who controls the network itself could replace the page while a
            device opens it. In a hotel or at a trade show, turn on **Personal Hotspot** on the phone and join it with the Mac, and nobody else is on the network.

            ! phoneRemote
            """),
        Article("night", "Night Mode", "moon", "A display that does not blind you or light the set.", words: "dark red astronomy night concert dim screen brightness", """
            {nightMode} darkens and reddens the whole display, for stars, fireworks or a dark set. Choose how dark and how red in the panel of its button, which waits in
            **View > Customize Toolbar**.

            The colors on screen are wrong while it is on, so do not judge photos by them. The Mac's own colors come back when you turn it off or quit.

            ! nightMode
            """),
    ]
}
