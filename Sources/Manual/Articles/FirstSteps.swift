extension Handbook {
    /// The App Store build has no Sony cameras yet.
#if APPSTORE
    static let hasSony = false
#else
    static let hasSony = true
#endif

    static let firstSteps: [Article] = beforeSony + sony + afterSony

    private static let beforeSony: [Article] = [
        Article("first-shoot", "Your first shoot", "camera", "From the cable to finished picks in seven steps.", step: "name", words: "begin start getting started quick basics workflow", """
            1. **Connect the camera** with a USB cable and turn it on. The live view appears by itself. If it does not, see
            [Connect a camera](connect).
            2. **Name the shoot.** Clickstop asks for a name as soon as the camera is there. {newShoot} asks again. Every photo is filed and named from this.
            3. **Set the exposure.** Point at a dial and scroll, drag it, or press its key and then the arrow keys.
            4. **Focus.** Click the place in the live view that should be sharp.
            5. **Take the photo** with {takePhoto}, the round button, or the camera's own shutter button. It is large for two seconds, and stays in the filmstrip.
            6. **Look and mark.** {switchView} opens the newest photo, and {pick} marks it as a pick. {switchView} goes back.
            7. **Start the next set** with {changeSet} whenever the product, dish or look changes.

            When you are done, {library} opens the library. {openLarge@grid} starts choosing there, and {export} sends the
            picks to AirDrop, Mail, a folder or [Lightroom Classic](lightroom).

            > Photos stay on the memory card as well. Clickstop copies them and never deletes one from the card.
            """),
        Article("connect", "Connect a camera", "cable.connector", "One USB cable, and no software or account from the camera's maker.", words: "usb cable tether plug r5 r5c 5ds r5 c wifi adapter hub\(hasSony ? " sony alpha pc remote" : "")", """
            Clickstop connects by itself as soon as it finds a camera, and again after the cable was out. If nothing happens, go through these:

            @ power | Wake the camera | Turn it on and press the shutter button halfway. On an R5 C, turn the switch to PHOTO.
            @ cable.connector | Use a cable that carries data | Some USB-C cables only charge. The one that came with the camera works.
            @ sdcard | Allow the removable volume | When macOS asks whether Clickstop may use files on a removable volume, choose Allow. It means the card in the camera, and without it no app can control the camera. To change the answer, open **System Settings > Privacy & Security > Files & Folders** and turn on Removable Volumes under Clickstop.
            @ laptopcomputer | Plug it into the Mac itself | Leave out hubs, docks and adapters. If the Mac asks whether to allow the accessory, choose Allow.
            @ wifi.slash | Turn off Wi-Fi on the camera | While it is on, some EOS cameras ignore the cable.
            @ gearshape | Check the camera's USB setting | On a Canon, if its Set-up menu has "Choose USB connection app", choose "Photo Import/Remote Control".\(hasSony ? " On a Sony, USB Connection has to be [PC Remote](sony)." : "")
            @ xmark.app | Quit other camera apps | Only one app at a time can control the camera: EOS Utility, Lightroom's tethering, Capture One, Imaging Edge and Photos each hold on to it.

            ## Which cameras
            Clickstop has been tried with three real Canon cameras so far: the EOS R5, the R5 C and the 5DS R. Support for the others below is built from what is known about them, and nobody has tried them with Clickstop yet.

            @ checkmark.circle | Tried | EOS R5, R5 C and 5DS R.
            @ questionmark.circle | Mirrorless, not tried yet | EOS R1, R3, R5 Mark II, R6 Mark III, R6 Mark II, R6, R7, R8 Mark II, R8, R10, R50 V, R50, R100, R and RP.
            @ questionmark.circle | With a mirror, not tried yet | EOS-1D X Mark III, 1D X Mark II, 1D X, 1D Mark IV, 5DS, 5D Mark IV, 5D Mark III, 5D Mark II, 6D Mark II, 6D, 7D Mark II, 7D, 90D, 80D, 77D, 70D, 60D, 50D, 850D, 800D, 760D, 750D, 700D, 650D, 600D, 550D, 500D, 250D, 200D, 100D, 2000D, 1300D, 1200D, 1100D and 4000D.
            @ camera | EOS M, not tried yet | EOS M6 Mark II, M50 Mark II, M50, M200, M100, M10, M6, M5, M3 and M2. They always focus before a photo, and cannot take long exposures from the Mac.
            @ clock | Older cameras, not tried yet | EOS 40D, 450D and 1000D. They take one photo at a time, and always focus first.
            @ xmark.circle | Cannot be controlled | The first EOS M. Its photos can still be imported from the card.

            Rebel and Kiss cameras are listed by their other name. The Rebel T7i, for example, is the 800D, and the Rebel SL3 is the 250D.

            With a camera that has not been tried, Clickstop says so once when it connects, and always in the panel behind the camera's name. Take a few test photos before a real shoot.

            Some cameras with a mode dial let Clickstop choose the shooting mode. After that, their dial does nothing until you quit Clickstop or unplug the camera.

            \(hasSony ? "[Sony cameras](sony) are next. The A5100 has been tried: live view, settings and photos work. Other models have only been tried with a simulated camera.\n\n" : "")\
            ## A fast cable
            Click the camera's name in the toolbar to see how it is connected. **USB 3** copies photos several times as fast as USB 2, and the difference is
            often only the cable. The same panel shows the battery, the room on the card and on your drives, and whether photos are in two places.

            Is a cable in the way? [Connect over Wi-Fi](wireless) instead.
            """),
    ]

    private static let afterSony: [Article] = [
        Article("wireless", "Connect over Wi-Fi", "wifi", "Shoot without a cable, when it would be in the way.", words: "wifi wireless wlan network pair pairing eos utility cable free ip address smartphone", """
            Open **Camera > Connect over Wi-Fi** and follow its steps on the camera. The names below are those of an EOS R5.
            1. Unplug the USB cable. While it is in, the camera cannot be controlled over Wi-Fi.
            2. In the camera's menu, open the wireless features. Under Wi-Fi settings, choose **Enable**.
            3. Open **Wi-Fi/Bluetooth connection**, then **Remote control (EOS Utility)**, then **Add a device to connect to**.
            4. Choose **Switch network** and pick the Wi-Fi that this Mac uses. Without a studio Wi-Fi, join the network whose name and password the camera shows from the Mac's Wi-Fi menu. The Mac may then have no internet.
            5. Choose OK until the camera waits for pairing. It appears in the window: click **Connect**, and choose OK on the camera when it asks.

            The camera asks only the first time. Later, choose the saved connection under **Wi-Fi/Bluetooth connection**, and Clickstop connects by itself.
            The first time, macOS asks whether Clickstop may find devices on your network. Choose **Allow**.

            ## What is different from the cable
            @ tortoise | Speed | Photos take longer to arrive, and the live view is less smooth. **Settings > Files** can copy only the JPEG while the RAW stays on the card. A 5 GHz network and a short distance help most.
            @ figure.walk | Out of reach | Go on shooting. Photos stay on the card, and Clickstop connects again by itself and copies them when the camera is back.
            @ cable.connector | Back to the cable | Plug it in. If the camera is still on Wi-Fi, end that connection on the camera, and Clickstop goes on over the cable.

            ## The camera does not appear
            @ iphone.slash | The wrong kind of connection | **Connect to smartphone** is for Canon's phone app. Clickstop needs **Remote control (EOS Utility)**.
            @ lock | Permission | In **System Settings > Privacy & Security > Local Network**, turn Clickstop on. If it is on already, turn it off and on.
            @ network.slash | The network | Guest networks often keep devices from finding each other. Type the camera's IP address into the window, or use the camera's own network.
            @ xmark.app | Canon's EOS Utility | Quit it. Only one app at a time can control the camera.

            ! wireless
            """),
        Article("screen", "The shooting screen", "macwindow", "What is where, and what each part is for.", step: "place", words: "window toolbar layout interface buttons overview parts", """
            @ photo | Live view | The picture from the camera. Click to focus, pinch or press {zoom@live} to magnify.
            @ dial.medium | Dials | Shutter speed, aperture, ISO and exposure compensation. While a photo is open, its histogram and notes stand here.
            @ square.grid.2x2 | Buttons below the dials | File format, white balance, drive, metering and focus. Each opens a grid of values.
            @ button.programmable | Shutter button | Takes the photo, or starts and stops a [series](series).
            @ film | Filmstrip | The photos of this set, the newest first. An orange triangle says that [something changed on the set](set-watch). The two buttons beside it are for [marking](marking-buttons).

            ## Few controls, or all of them
            If Clickstop is new to you, it begins with what every photo needs: shutter speed, aperture, ISO, the file format, the focus, and one more for what you shoot.
            **All Controls** in the toolbar, or {allControls}, brings the rest, and takes it away again. Nothing that you arranged is lost.

            ## The buttons on every large picture
            They stand at the top right of the live view, of an open photo, and of each photo while you cull, always in this order.
            @ plus.magnifyingglass | Zoom | Closer, and back to the whole picture. {zoom@live} does the same.
            @ chart.bar.fill | Histogram | [Light and color](light) as numbers. {histogram@live} shows or hides it.
            @ grid | Grid lines | {overlays@live} shows or hides them. The arrow below the button changes the [design](grid-lines).
            @ info.circle | Info | What the camera is set to, or what it wrote into a photo. {photoInfo@live} over the live view, {photoInfo@photo} on photos.
            @ slider.horizontal.3 | All assistants | Everything that helps to judge the picture, with its keys. {assistants@live} opens it.

            Between info and the last button are those that only this picture has: [false color and mono](light) on the live view, drawing, adjusting and close-ups on photos.

            ## The toolbar
            @ folder | Shoot and sets | Start the next set or a new shoot. {changeSet} opens it.
            @ rectangle.2.swap | Shoot and Library | {shoot} and {library} change between the two places of the app.
            @ square.and.arrow.down | Import | Photos that are already on a card. See [Import](import).
            @ camera.aperture | Camera settings | Everything the camera lets the Mac change. {cameraSettings@live} opens it.
            @ square.stack | Series | Brackets, focus stacks and intervals. {series} opens it.
            @ eye | On Set | The set watch, dust, groups and voice control. {onSet} opens it.
            @ person.2 | Client | A second display, and a page for the client's phone.
            @ bookmark | Setups | Everything as you had it, with one key.

            Choose **View > Customize Toolbar** to add, remove and arrange buttons. Drag the bars between panels to resize them, and double-click a bar to
            go back. Six arrangements of the panels are in [Settings > Layout](layout).
            """),
        Article("trial", "The free trial and Premium", "star", "Everything for 14 days. After that, a free version, or one payment and no subscription.", words: "premium label star upgrade basic buy purchase price cost unlock license full version app store restore refund expired ended subscription", """
            Clickstop from the App Store begins with a free trial of 14 days. It has all of Clickstop Premium in it. When your camera is connected, click **Start Free Trial**
            and confirm it in the App Store's window. It costs nothing, and it ends by itself.

            ## When the trial ends
            Clickstop goes on for free, with less in it. What then needs Premium has a small label that says so, or a star. Click it to read more.

            @ camera | What is free | The live view, focus, every setting of the camera, and the shutter.
            @ photo.on.rectangle.angled | Your photos | Every photo from the trial stays in the library. Stars and flags, adjusting, export and Lightroom go on working with them.
            @ sdcard | New photos | They stay on the camera's card. Clickstop shows each one for a moment and does not save it on the Mac. Without a card in the camera there is no photo.
            @ star | What needs Premium | Saving and importing photos, shoots and sets, series, movies, assistants on the live view, On Set, voice control, client screen, phone remote, setups and scripts.

            > A shoot is never cut off. If the trial ends while a camera is connected, everything goes on until you disconnect it or quit Clickstop.

            ## Get Clickstop Premium
            Choose **Clickstop > Get Clickstop Premium** at any time, also during the trial. It is one payment to Apple, for good, and not a subscription.
            It counts on every Mac that uses your Apple Account.

            @ arrow.clockwise | On another Mac | Clickstop finds the purchase by itself. If not, click **Restore Purchase** in the same window.
            @ wifi.slash | Without internet | You need it once, to start the trial or to buy. After that Clickstop works without it.
            @ arrow.uturn.backward | Money back | Apple decides about that, at **reportaproblem.apple.com**.
            """),
        Article("learn", "Learn at your own pace", "graduationcap", "A tour that you can start again at any time, and practice for your fingers.",
                words: "tutorial walkthrough onboarding refresher training teach", """
            @ figure.walk | Guided tour | A small card walks beside your work, points at the real control, and moves on when you have done it. The first chapter takes about three minutes. Leave whenever you like: it goes on where you stopped.
            @ camera.badge.ellipsis | Practice camera | The tour can run in a second window with a simulated camera and sample photos. Your own photos, marks, settings and camera are not touched.
            @ keyboard | Practice the shortcuts | Clickstop says what to do, and you press the key. Nothing happens to your photos. Keys that you miss come back sooner.
            @ hand.point.up.left | Tips | Rest the pointer on any button to read what it does and which key does the same.

            The tour and the practice follow the kind of work you do most, which you choose at the first start or on the first page of this window. You can change it at any time.

            ! manual tour practiceKeys help

            > All of them show **your** keys. If you change a shortcut in Settings, the manual, the tour and the practice change with it.
            """),
    ]

#if APPSTORE
    private static let sony: [Article] = []
#else
    private static let sony: [Article] = [
        Article("sony", "Shoot with a Sony", "camera.badge.ellipsis", "One setting on the camera, and what is different from a Canon.", words: "alpha a5100 a6000 a7r ii ilx-lr1 ilce pc remote mass storage mtp arw usb connection", """
            > Sony support is new. Live view, settings and photos work on a real A5100. Bulb, series, movies and all other models have only been tried with a simulated camera.

            ## Set it to PC Remote
            1. On the camera, press **MENU** and open the Setup menu, the one with the toolbox.
            2. Choose **USB Connection**, then **PC Remote**. On newer cameras it stands under **USB** or **Network**.
            3. Unplug the cable and plug it in again. The camera changes over only then.

            In its other settings, **Auto**, **Mass Storage** and **MTP**, the camera is a disk for the Mac and cannot be controlled. That is the one to use for [Import](import).

            ## Where the photos are
            > Older cameras such as the A5100 and A7R II write **nothing to the memory card** while they are on PC Remote. Each photo goes to the Mac, and only there. Clickstop fetches it at once, and says so on the shooting screen.

            @ externaldrive | Two places | Turn on the second copy in **Settings > Files**, because there is none on the card.
            @ cable.connector | If the cable comes out | Photos that have arrived stay in the app until they are saved. One that was still in the camera is lost.
            @ sdcard | Newer cameras | From about 2020 on they write to the card as well, and Clickstop asks them to do both.

            ## What is different
            @ dial.medium | Dials | An older camera turns its values one step after the other, so a long way takes a moment.
            @ scope | Without focusing | A Sony focuses with every half press. For a photo without focusing, Clickstop sets it to manual focus for a moment and back again.
            @ viewfinder | Place to focus | Only newer cameras can be told where to focus. On the others, set the focus area on the camera.
            @ dial.low | Mode, zoom and focus point | An A5100 lets nobody change these over the cable. Set the shooting mode in its menu, zoom at the lens, and choose the focus area on the camera.
            @ video.slash | No live view | An A5100 set to movies refuses to start it. Choose a photo mode on the camera, such as Auto or M.
            @ photo.on.rectangle | RAW files | They end in ARW, and are filed, shown, rated and handed on like Canon's.
            """),
    ]
#endif
}
