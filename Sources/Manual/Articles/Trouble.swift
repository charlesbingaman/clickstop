extension Handbook {
    static let trouble: [Article] = [
        Article("trouble-camera", "The camera does not connect", "cable.connector.slash", "Nearly always it is the cable, Wi-Fi, or another app.", words: "not found busy no live view black problem error reconnect disconnected drops", """
            Clickstop looks for the camera all the time and says what to check. If the Mac does not see it at all, go through [Connect a camera](connect).

            ## "Isn't Responding"
            The Mac sees the camera, but Clickstop cannot get through.
            1. Quit the apps named on the screen. EOS Utility also has a helper in the menu bar.
            2. Turn the camera off, wait a few seconds, and turn it on.
            3. Click **Try Again**.

            ## It drops out in the middle
            @ cable.connector | The plug | Most cameras have a small clamp for the cable. Use it, or tape the cable to the tripod.
            @ point.3.connected.trianglepath.dotted | The hub | Plug the cable into the Mac itself.
            @ battery.25percent | The battery | An almost empty battery ends the connection first. The toolbar shows it early.
            @ wifi.exclamationmark | The Wi-Fi | Over [Wi-Fi](wireless), bring the camera and the Mac closer together, and use a 5 GHz network.

            Photos taken in the meantime are not lost. They are fetched when the camera is back.

            ## The live view is black
            Take the lens cap off, turn the lens until it clicks, and check that the camera is not showing a menu. Then turn the camera off and on.
            """),
        Article("trouble-shutter", "It does not take the photo", "exclamationmark.triangle", "Find out what the camera is waiting for.", words: "shutter fail busy focus error release cannot shoot nothing happens", """
            @ scope | It cannot focus | In dim light or on a plain surface the camera finds nothing to hold on to. Press {takeWithoutFocus}, click **Take It Without Focusing**, or turn focusing off with {focusBeforeShot}.
            @ sdcard | The card | It may be full, locked or missing. The camera button in the toolbar shows how many photos fit.
            @ camera.metering.none | It is busy | After a long burst the camera writes to the card first. Wait a few seconds.
            @ timer | A series is set | The shutter button says so. Open the series with {series} and choose **Reset to One Photo**.
            @ keyboard | The key does nothing | {takePhoto} does not work while you type in a field. Press {=Esc} first.

            If one of the camera's settings is dimmed, the shooting mode does not allow it, or a real switch on the camera or lens decides.
            """),
        Article("trouble-copying", "Photos arrive slowly or not at all", "tortoise", "Speed is a question of the cable, and room a question of the drive.", words: "slow transfer usb 2 speed missing photos not appearing drive full waiting", """
            @ cable.connector | Look at the cable | Click the camera button in the toolbar. If it says USB 2, a USB 3 cable and port are several times as fast.
            @ wifi | Over Wi-Fi | It is always slower than a good cable. The same panel shows how fast the last photos came.
            @ photo | Copy less | **Settings > Files** can copy only the JPEG while you shoot. The RAWs stay on the card, and [Import](import) brings them in later.
            @ internaldrive | Make room | Clickstop warns before a drive is full. Photos stay on the card until there is room.
            @ externaldrive.badge.questionmark | Find the second drive | If the drive for second copies is away, photos wait for it, and shooting goes on.

            ## A photo is missing
            Press {importPhotos}. Whatever is on the card and not on the Mac is chosen there already.
            """),
        Article("trouble-lightroom", "Lightroom gets no photos", "photo.badge.exclamationmark", "Settings > Lightroom says what it is waiting for.", words: "plugin plug-in not working collection waiting classic", """
            @ power | Just set up? | Quit Lightroom Classic and open it again once.
            @ switch.2 | Turned off? | In Lightroom Classic, choose **File > Plug-in Manager**, select Clickstop and click **Enable**.
            @ questionmark.circle | No answer? | In Lightroom Classic, choose **Library > Plug-in Extras > Clickstop Status**. That starts it.
            @ hourglass | Waiting? | Lightroom does not add photos while one of its own windows asks something. Close it.

            Photos that could not be added are safe in their folder, and **Try Again** sends them once more. See [Lightroom Classic](lightroom) for how it works.
            """),
        Article("report", "Report a problem", "ladybug", "What to send so that it can be found.", words: "bug feedback support log crash contact", """
            1. Choose **Help > Activity Log**. It lists connections, photos and problems with their time.
            2. Copy it, and add what you did and what you expected.
            3. If it is about speed, choose **Camera > Copy Timing Report** too.

            Both stay on this Mac until you send them. They hold file names, but no photos.

            To see whether it is the camera or the app, try the same with the practice camera of the [guided tour](learn).

            ! activityLog
            """),
    ]
}
