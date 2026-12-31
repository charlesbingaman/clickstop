<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/clickstop-white.svg">
    <img src="docs/clickstop-black.svg" width="349" alt="Clickstop">
  </picture>
</h1>

<p align="center">
  The whole photo studio on one Mac.<br>
  Camera control by cable and Wi-Fi, a remote on any phone, a second pair of eyes, and nothing ever uploaded.
</p>

<p align="center">
  <a href="https://github.com/charlesbingaman/portfolio/blob/main/case-studies/clickstop.md"><b>Read the case study</b></a> · <a href="https://charlesbingaman.github.io/clickstop/">Website</a> ·
  <a href="#run-it">Run it</a> · <a href="#what-is-tested">What is tested</a> · <a href="#code">Code</a> ·
  <a href="docs/manual.md">Manual</a> · <a href="#keys">Keys</a>
</p>

<a href="https://github.com/charlesbingaman/portfolio/blob/main/case-studies/clickstop.md"><img src="https://raw.githubusercontent.com/charlesbingaman/portfolio/main/case-studies/img/clickstop/hero.jpg" alt="Clickstop's shooting screen above a machined aluminum lens ring"></a>

**Exposure turns like a lens ring.** Scroll a value, drag it, use the arrows or type it. The live view follows each stop, with focus peaking, false color
and [five ways to measure light](#library-and-culling). Clickstop speaks the camera's own protocol [over USB](#shooting) and
[over Wi-Fi](#shooting), without the maker's software or developer kit.

**Cameras:** Canon EOS R5, R5 C and 5DS R are currently supported. Most other EOS cameras can be connected too, but [have not been tried](#cameras).

<img src="https://raw.githubusercontent.com/charlesbingaman/portfolio/main/case-studies/img/clickstop/remote.jpg" alt="The remote control on a phone and a tablet">

**Any phone or tablet is a remote.** Scan a code and it opens in the browser, with nothing to install. [Every message is encrypted](#control-from-a-phone-or-tablet), and one code lets in one device.
The client gets [a page of their own](#showing-photos-to-a-client), with hearts and notes, or a second display.

**Choosing keeps your rhythm.** The next full-size photo is ready before you reach it. [Culling](#library-and-culling) keeps up with your fingers: arrows to move, K to keep one of a burst, stars, flags and colors by key or touch. Then
the photos are in dated folders and in [Lightroom Classic](#lightroom-classic), and every copy has been read back and compared.

<img src="https://raw.githubusercontent.com/charlesbingaman/portfolio/main/case-studies/img/clickstop/cull.webp" alt="Culling with the arrow keys and star ratings">

**A second pair of eyes.** [On set](#on-set), Clickstop compares each photo with the approved one, looks for dust and hair, follows everyone in a group shot and takes spoken commands. It suggests, and never marks, moves or deletes.

## It stays in the room

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/charlesbingaman/portfolio/main/case-studies/img/clickstop/page/map-dark.svg">
    <img src="https://raw.githubusercontent.com/charlesbingaman/portfolio/main/case-studies/img/clickstop/page/map-light.svg" width="600" alt="Clickstop on the Mac, with the camera, voice, screens, phones, drive, Lightroom and Shortcuts around it, all on the studio's own network">
  </picture>
</p>

Speech, picture analysis, captions and search all run on the Mac. There is no account and no server, and the code has no call to one. In the App Store version, macOS asks Apple whether the trial runs or Clickstop Premium was bought. Phones and Wi-Fi cameras are reached over the studio's own
network, and only once you turn that on.

## Run it

Needs macOS 14 or later and either Xcode or Apple's free Command Line Tools.

    scripts/make-app.sh
    open dist/Clickstop.app

Quit other camera apps first (EOS Utility, Lightroom tethering, Photos). To try
the app without a camera, run `open dist/Clickstop.app --args --demo`, or `--demo-sony` for a simulated Sony A5100.

## What is tested

More than 830 tests run on every change, but only a real camera proves a camera app:

| How | What |
|---|---|
| **On a real EOS R5** | Control by cable and over Wi-Fi, live view that turns with vertical photos, exposure settings, tap to focus, taking and copying photos, shutter count, photos arriving in Lightroom |
| **On a real iPhone** | The remote control |
| **In Chromium, Firefox and WebKit** | The encryption of the remote and the client page |
| **Simulated camera only** | The screens that are new in 1.0, Wi-Fi with a poor connection, the meter's values, other focus control, series, movies, image quality, several cameras, reconnecting |
| **Sample photos or recordings only** | Import, culling, adjusting, export, the library, everything under On set, voice and typed commands |
| **Not yet** | The EOS R5 C, the 5DS R and [every other Canon](docs/cameras/canon.md) with a camera in hand |

## Code

65,000 lines of Swift in 19 modules, with no package dependencies. Everything but the app itself and its automation is plain logic that is tested without a screen or a camera. Good places to start:

- [CameraSession.swift](Sources/CanonPTP/CameraSession.swift): one camera, its events and its values, over any transport
- [WirelessTransport.swift](Sources/Wireless/WirelessTransport.swift): the same session over Wi-Fi, and [what happens when the link breaks](Tests/WirelessTests/WirelessTests.swift)
- [NoiseReply.swift](Sources/ClientPage/NoiseReply.swift): encryption for a browser that offers none, and [the attempts to break in](Tests/ClientPageTests/LockedPageTests.swift)
- [Picture.swift](Sources/Clickstop/Picture.swift): 45 megapixels on screen without stopping the window
- [PhotoStore.swift](Sources/Cameras/PhotoStore.swift): how a copy earns its name
- [SpotFinder.swift](Sources/Assist/SpotFinder.swift): dust and hair, found without a model

All modules:


- `Sources/PTP`: the part of the camera language that all makers share. Builds on Linux too.
- `Sources/CanonPTP`: Canon's own commands, downloads and timings. Builds on Linux too.
- `Sources/SonyPTP`: Sony's own commands, for cameras set to PC Remote. Builds on Linux too. `scripts/try-sony` tries them on a real camera without the app.
- `Sources/Wireless`: the same protocol over Wi-Fi: finding a camera, pairing, two connections. Builds on Linux too.
- `Sources/Cameras`: what the app asks of any camera, whoever made it, and series, setups and focus built on that. Builds on Linux too.
- `Sources/ClientPage`: the pages for the client's phone or tablet and for controlling the camera from one. Builds on Linux too.
- `Sources/LiveTools`: false color, peaking, the histogram's views and the other live view assistants. Builds on Linux too.
- `Sources/Shoots`: folders, file names, numbering and the Lightroom inbox. Builds on Linux too.
- `Sources/Ingest`: groups the card's photos into shoots and remembers what was copied. Builds on Linux too.
- `Sources/Assist`: compares sets, finds specks, follows groups, learns picks and understands spoken commands. Builds on Linux too.
- `Sources/Shortcuts`: every command with its keys, and what someone has changed about them. Builds on Linux too.
- `Sources/Manual`: the pages of the manual, the steps of the tour and the shortcut practice, written with commands instead
  of keys. A test fails when a command is not explained anywhere. Builds on Linux too.
- `Sources/Automation`: the actions for Apple's Shortcuts and the commands for AppleScript, as questions to the app.
- `Sources/Library`: finds shoots, reads what the camera wrote, groups bursts, searches. Builds on Linux too.
- `Sources/Looks`: works out every color from what is chosen in Settings, so that they always match. Builds on Linux too.
- `Lightroom`: the Lightroom Classic plug-in and its test.
- `Sources/CameraSimulator`: a stand-in camera for tests and the demo.
- `Sources/Clickstop`: the Mac app. It follows Apple's Human Interface Guidelines: standard toolbar,
  menus, sheets and forms, with Liquid Glass (`floatingGlass`, `floatingButton` in `Theme.swift`)
  only on controls that float over the picture.

Run the tests with `swift test`, and those that go through whole windows by keyboard with `WINDOWS=1 swift test --no-parallel --filter 'KeyWalkTests|GridStepsTests'`.

## Cameras

Currently supported: **Canon EOS R5, EOS R5 C and EOS 5DS R**. The R5 is the only Canon that Clickstop has been tried on with a real camera.

Sony cameras set to PC Remote are next, first the A5100, then the A7R II and ILX-LR1. Live view, settings and photos work
on a real A5100, except that its shooting mode, zoom and focus point can only be changed on the camera. The other two have not been tried, and [this page](docs/cameras/sony.md) says what is confirmed.

Most other EOS cameras since 2008 can be connected too, from the 5D Mark II to the R1, and so can the EOS M. Support for them is
built from what others have written down, and none has been tried with a real camera. Clickstop says so when one connects.
[This page](docs/cameras/canon.md) lists each model and what is known about it.

If no camera is found, the window lists what to check, and says whether the Mac sees the camera at all or another
app may be holding it. Help > Activity Log keeps connections, photos and problems, and copies them for a bug report.
It stays on the Mac.

Whoever opens Clickstop for the first time begins with what every photo needs: shutter speed, aperture, ISO, the file
format, the focus, and one more control that depends on what they shoot. "All Controls" in the toolbar (Option-Cmd-A)
brings everything else, and takes it away again. Each new photo is large for two seconds after a single shot, unless that is
switched off in Settings > Layout.

## Shoots and folders

Photos stay on the memory card and are copied to the Mac. Clickstop asks for a name once the camera is connected, and
each photo is filed and named as it arrives:

    ~/Pictures/Clickstop/2026.12.24 Winter still life/Pears/2026.12.24_Winter still life_0156.CR3

Files are named like the folder, with the camera's own number. A RAW and its JPEG get the
same name. If another photo in the shoot has that number, the new one gets "-2"; an existing
file is never replaced. Without a shoot, photos go to `~/Pictures/Clickstop/2026.12.24/` as
`2026.12.24_0156.CR3`. Imported photos and movies are named the same way.

Other names can be put together in Settings > Files or under More options in New Shoot, from parts that are clicked, dragged
or typed: shoot, set, date and time, camera, the camera's number or file name, ISO, shutter speed, aperture
and a counter. Folders always start with the date. While you shoot, the title bar says what the next photo
will be called.

If the camera takes RAW and JPEG, Settings > Files can leave the RAWs on the card while you shoot. Import
counts them and brings them in later under the same names.

If an earlier version made another photo folder, photos keep going there.

## Import from the card

Press Shift-Cmd-I, or use the toolbar button. Clickstop reads the camera's card over USB and
groups the photos by day and by breaks in time, so a morning and an afternoon become two
shoots. New photos are ticked. Name each shoot, or make one of the whole day, then import.
It only reads the card and never deletes from it. Copied photos are remembered in
`~/Library/Application Support/Clickstop/Copied photos.txt`, so they are not offered twice.

A memory card in a reader works too, and is much faster than the camera's cable. So does any
folder (File > Import from Folder). Every copy is read back from the disk and compared before
it gets its name. A second copy can go to another drive. If the camera or card is taken out in
the middle, the import goes on by itself when it is back. The camera cannot send a movie of
over 4 GB whole, so that needs a reader.

In that screen: Up and Down choose a shoot, Space ticks it, N names it, Left and Right
change the break, D joins or splits the day, V culls the photos, Return imports and
Esc closes. While you type a name, Return goes to the next name and Cmd-Return imports.
Cmd-Period stops an import.

A click selects a photo, Shift and Command select more, and Space or the check in the corner
leaves them out. A blue check always means that a photo will be copied. The title counts everything
that is not on the Mac yet, and the result lists what was left out and what was never selected, so
that nobody erases a card too early.

A double-click or V opens the culling view on the card, with the same keys as in the library.
Rejected photos are left out of the import, "Keep Only Picks" leaves out all others too, and
marks go to the copies, also marks given while the photos are being copied. Nothing on the
card changes. The marks are forgotten when the app quits, except those of copied photos.
Stars that you gave on the camera are shown on the photos and go to the copies too, and "Keep Only
These" leaves out everything without stars. Close-ups and suggestions need a card reader, because the cable is too slow for them.

## Library and culling

Cmd-2 opens the library: every photo in the photo folder, newest first, by day and by shoot inside
each day. A shoot that goes past midnight stays under the day it is named after. Search by name,
camera, lens or exposure (`iso>800 is:pick`, `lens:50 -camera:r6`), filter by flag, stars, color, set,
camera or lens, and save a search in the sidebar.

"Add Folder to Library" (Cmd-O) opens any folder of photos on the Mac or a drive, whatever it is called, to look
through, cull and rate. You can also drag it to the sidebar. The photos stay where they are, unless you ask for the
folder to be moved to your Clickstop folder. It then gets a name with a date like every shoot, and your marks, drawings
and captions go along. From another drive each file is copied and checked before the original goes to the Trash.
Undo brings the folder back. Otherwise the library never moves, renames or deletes a photo.

Return starts culling. The next photos are opened before you reach them, so the arrow keys show each
one at full size at once. Home and End go to the first and the last.
Photos taken in one go are grouped: Up and Down jump from group to group,
K keeps the photo on screen and rejects the rest of its group, and C puts them side by side with one
shared zoom. The zoom stays on the same spot from photo to photo. Every mark can be undone, and
rejecting only marks. A photo stays on screen when you mark it, so it can get stars and a color; turn on
Settings > Marking > Auto-advance on rating to see the next one at once.

Clickstop can point out closed eyes, missed focus, blown highlights and the best of a group. This runs
on the Mac, costs nothing, and never marks a photo by itself. It has been tried on made-up photos only,
so take it as a hint. The suggested photo comes with its reasons, and once you have judged 25 groups the
suggestions follow what you pick, if that does better than the usual rules. Settings > Suggestions shows how
often they are right.

The Mac also describes each photo, so that a search finds what is in it: `red dress, laughing, looking left`.
Captions and keywords can be corrected in the info column (I) and sent to Lightroom Classic, where a caption
that is already there stays. Copies made with "Copy Photos to Folder" carry the captions you wrote beside each RAW,
and those of the Mac if you ask for them. Captions need macOS 27 with Apple Intelligence; older versions get keywords only.

"Make Client Preview" (Option-Cmd-P) puts another background behind a copy of a photo: its own, cleaned up or
blurred, a color, or a picture. It is meant for agreeing on a direction, and is saved under "Client Previews"
in the shoot.

**The same buttons on every large picture**: the live view, a photo beside it, and each photo while you cull. Zoom,
histogram, grid lines and info come first and all assistants last, always at the top right and in this order, and a photo
stands beside them, not below them. Info over the live view (Shift-I) is what the camera is set to, with the exposure in large
type, the battery, the room on the card and the name of the next photo.

**Assistants for photos** are the live view's, for a photo you have already taken, in the library and beside
the live view. H shows the histogram (see below), and the color under the pointer in RGB, HSB
and Lab. E paints blown highlights red and J blocked shadows blue; drag the lines in the histogram to change where
they start. G lays the grid lines and the crop of the live view over the photo, and I shows what the camera
wrote: mode, metering, flash, white balance, color space, lens and serial numbers. They measure the JPEG inside a
RAW, and say so: the RAW often holds more. Nothing is measured while they are off. While shooting, the histogram and
the notes stand in place of the dials for as long as a photo is open. The cross closes them, and H or I brings them back.

**Light and color in five views**, in the live view and beside photos. Shift-H, a swipe or scrolling over the chart
goes to the next one:

- *Histogram*, of all colors and brightness together, of brightness, or of each color on its own. The scale is in stops from middle gray.
- *Waveform*: how bright it is at each place from left to right, for an even background or a falloff.
- *RGB Parade*: the same for each color. On something gray, all three reach the same height.
- *Vectorscope*: hue and saturation, with the line that skin of every tone lies near, and a zoom for quiet colors.
- *Zones*: how much of the picture is in each of eleven steps from black to white. Click a zone to mark it in the picture.

Beside them are the middle and the contrast in stops, how much of each color is blown, and where the grays lean to.
Up to four measuring points stay in place from the live view to the photos and show the difference between them in
stops. The measurement can be limited to the center, the crop or the focus point. In the live view the panel is small
until you click it, and can be dragged to another corner. The live view and the JPEG inside a RAW are what is
measured, not the RAW itself, and the live view has no flash light in it. Stops are worked out from the finished
picture, so the camera's picture style is part of them.

R then L and R then R, or Command-L and Command-R, rotate a photo on this Mac's screens, and "Open With" hands it
to another app. Rotating never changes the file, so copies of the original and the client's web page show it as it was taken.

Press D to draw on a photo with a pen, an arrow or a circle, for a retoucher or as a reminder. Drawings
are kept apart from the photo, which never changes.

Press V for exposure in stops, color temperature in kelvin and tint, and Shift-C to crop. A RAW is developed from what the
sensor saw, starting from the look the camera gave it; a photo that is only a JPEG has relative temp and tint. All of it is kept
apart from the photo, and can be given to a group, to all photos or to each new one as it arrives. Lightroom Classic gets
exposure, temperature, tint and crop as normal settings; the client's web page still shows the photo as it was taken.

**Export** (Cmd-E) sends chosen photos or the picks to AirDrop, Mail, Messages, a folder or Lightroom Classic: as smaller
JPEGs, full-size JPEGs or the original files. Each JPEG is upright as on screen, in sRGB, and has the copyright, caption and keywords in it.
A photo you adjusted or cropped goes out that way. What was chosen last time is chosen already.

"Copy Photos to Folder" (Shift-Cmd-E) copies chosen photos for a client or another program, with
their flags, stars and colors in a sidecar file beside each RAW, and a JPEG with the drawing on it for
each photo you drew on, and a finished JPEG of each photo you adjusted.

A RAW and its JPEG are one photo everywhere: both files are kept, the RAW is shown, and a mark counts
for both.

**Marking buttons** divide the chosen photo in the filmstrip into zones for touch or keys, while shooting
and while culling, and leave the large picture free. Up to six sets, each with two to six zones of any size, can be changed on a real photo: what a
tap and a long press do (several steps in a row if you like), names, icons, colors, labels and keys.
Sets can be exported and shared.

## Lightroom Classic

Choose "Set Up Lightroom Classic" in the app once, then reopen Lightroom. Library >
Plug-in Extras > Clickstop Status in Lightroom says whether it works. Each photo is then added to the open catalog
where it is, in a collection for its set. A RAW and JPEG are stacked if they share a folder.
A shoot can have a develop preset, which each photo gets once, when it is added.
Photos wait if Lightroom is closed. It works with a real catalog; the develop preset is still to be checked there.

## Shooting

- **Numbers** are dials: scroll over one, drag it, use the arrow keys, or double-click it to type a value.
  Where the camera chooses, as the shutter speed on Av, the dial follows its meter and says Auto.
  On Fv, turn a dial to lock its value, and press Delete or click Auto to give it back to the camera. Auto is
  blue while the camera chooses. Exposure compensation is always there on Fv, and is what the keys change first.
- **File format, white balance, drive, metering and focus** open as grids from the buttons below the dials.
  Everything else the camera lets the computer change is in Camera Settings (X).
- **Your own dials and buttons**: the button beside the shutter opens the choice of what is there and in which order. It
  starts with shutter, aperture, ISO and compensation. Compensation comes by itself in P, Tv, Av and Fv, and in M with
  the ISO on Auto. In M with a fixed ISO its dial says that it has no effect. The same choice is in Settings > Layout and
  in View > Customize Dials and Buttons, and a saved setup brings it back.
- **Focus** (K): tap to focus, move the lens in fine steps, and magnify by itself while it moves.
- **Series** (Q): brackets of up to 19 photos by shutter speed, aperture or ISO, focus stacks between two points set on
  the live view, intervals, a timer and Bulb. A series can start and end by the clock, also on chosen days of the week.
- **Night Mode** (Option-Cmd-N) darkens and reddens the display, for work in the dark. The Mac's own colors come back
  when Clickstop quits.
- **Grid lines** (G): the third button at the top right turns them on, and the arrow below it changes the design: thirds,
  golden ratio, spirals, diagonals, grids, safe areas, frames, or your own lines at any angle. Colors, thickness and
  opacity are yours, sets can be saved, and crops of any shape, a layout or an earlier photo can lie over the live
  view too (Option-Cmd-I).
- **Movies**: Camera > Record Movie records onto the card, and Clickstop copies the movie afterwards. Photos go first, and
  a movie over 4 GB stays on the card. Camera > Record Live View makes a movie of what the live view shows.
- **Zoom** (Z) magnifies 5 and then 10 times. Depth of field preview (/) closes the lens to the aperture of the photo.
- **Several cameras**: a second camera on USB is connected beside the first, and photos of all of them go into the
  shoot. The camera button in the toolbar and Option-Cmd-C change the one on screen. One press can fire them all,
  a moment apart. Series and bursts use the camera on screen. Movies are copied from every camera, and photos of
  a camera whose cable came out are copied when it is back.
- **Setups** (Option-1 to 9) bring back camera settings, grid lines, layout and how files are kept at once.
- **Ready for long series**: the Mac stays awake while a series, a movie or a copy runs (keep the lid open), and
  the app warns when the camera's battery or a drive is running low.
- **Vertical shooting**: hold the camera vertically and the live view is upright by itself. The filmstrip moves to the
  side opposite the controls, so the picture has the whole height of the window. R then L and R then R rotate by
  hand, for a camera over a table, and R then A stops the live view from turning with the camera.
- **Photo info**: photographer, copyright, caption and keywords go into a sidecar file beside each RAW and into
  Lightroom. Type your name once: it stays for every shoot and import until you change it, and the copyright line
  is made from it and the year, as in "© 2026 A Name". A line you type yourself stays as you typed it.
- **Barcodes**: hold a barcode or QR code into the live view to start a set with its name.
- **A second copy** of every photo can go to another drive a moment after the first is safe. If the drive is away,
  photos wait and follow. The camera button in the toolbar says whether your photos are in 2 places.
- **Wi-Fi instead of the cable**: Camera > Connect over Wi-Fi finds a Canon camera that waits for a computer, without
  Canon's software. Someone chooses OK on the camera once. Live view, settings, series and copying work as on the cable,
  only slower. Out of reach, photos stay on the card and are copied when the camera is back. If both are there, the
  cable goes first. It works with a real EOS R5; poor connections have been tried with a simulated camera.
- **A loose cable** loses nothing. Clickstop reconnects by itself, copies what was waiting, and collects the photos
  taken with the camera's own button in the meantime.

## Shortcuts and AppleScript

Apple's Shortcuts app has 17 actions for Clickstop: take a photo and pass it on, change any camera setting, start series,
shoots and sets, find and mark photos, send them to Lightroom Classic, or run any command. Settings > Automation runs a
shortcut by itself when a photo is saved or picked, a series is finished, a set or shoot starts, or a camera connects.
Shortcuts run beside the app, one after the other, so shooting never waits for them.

    tell application "Clickstop"
        set aperture to "8"
        set newPhoto to take photo
        set stars of newPhoto to 5
    end tell

macOS 26 and 27 run an app's own actions only if the app is signed with an Apple developer account. A copy from
`scripts/make-app.sh` has no such signature: its actions are listed, but only Run AppleScript works in a shortcut. AppleScript
and the shortcuts that Clickstop starts need no signature. With a certificate, build with `CLICKSTOP_SIGNATURE="Apple Development: ..."`.

Script Editor shows the whole dictionary. macOS reads the actions from `Resources/Metadata.appintents`, which
`scripts/make-actions.sh` writes with a tool that only comes with Xcode. A check on GitHub fails if it is old and prints
the command that renews it without Xcode.

## On set

The button with the binoculars watches while you work. It takes no room from the picture: when something changed, the
button gets a red number, and the photo in the filmstrip a warning with a few words below it. The panel of the button and
the column beside the open photo say the rest. Everything runs on this Mac, and nothing is marked, moved or changed for you.

- **Watch the set** compares each new photo with the approved one: a bumped camera, a light that did not fire,
  a color shift, something that moved. Your newest pick is the reference, or any photo you choose. The backslash
  key goes back and forth between the two.
- **Dust and hair**: a tour from place to place at 100%, with specks, hairs, lint, a crooked label and a smudged
  lens. Once you pick a clean photo, only what is new since then is shown, which also works on speckled enamel or
  stone. It does not find fingerprints, or a hair that lies dead straight.
- **Group shots**: follows everyone through the photos and says who has no good one yet.
- **Voice control** (Shift-Cmd-V): "Camera, f2.8, ISO 400, 1/100th of a second, and take a photo". Say several things in
  one sentence and in your own words: "a stop brighter", "raise the ISO to 800", "it's too dark". They are done in order, and
  if one cannot be done, it says which and why. "Stop" or Esc ends it, and "be quiet" keeps it silent. The panel lists what
  you can say, lets you choose the microphone, and shows how loud it is and what was heard. While it listens, the button
  moves with the sound, and the line below the name of the shoot says what was understood and done. If nothing is heard, it
  says why: no permission, a microphone that is muted or unplugged, or sound without words.
  It needs macOS 26, English commands, and your permission to use the microphone. To try it without speaking,
  `--demo --demo-voice <sound file>` plays a file into a simulated microphone once, together with what the app answers.

## Showing photos to a client

Shift-Cmd-D opens a window without controls that fills a second display. "Share on This Network" in the Client
panel opens a page for phones and tablets, with hearts and notes that arrive in the app. It is off until you turn
it on, and opens only with the code, scanned or typed, which is new each time. The panel lists who is in and can remove
them. The page is encrypted as described below, nothing is uploaded, and it cannot change or delete a photo.

## Control from a phone or tablet

Camera > Control from Phone or Tablet shows a code. Any phone or tablet on the same network that scans it gets the
controls in its browser, without an app: the live view with tap to focus, dials for shutter, aperture, ISO and
compensation, the other camera settings in lists, the shutter with a timer, movies, and the last photos with stars, pick
and reject. Tablets get a layout of their own. The camera stays connected to the Mac and photos are filed on the Mac as
always. The page is one file of about 80 KB and needs iOS 14.5, Chrome 87, Firefox 79, Samsung Internet 14 or newer.

- **One code, one device.** The QR code, or six digits typed at a short address, let in one device and are then used up.
  Ten wrong numbers turn typing off. The window lists the devices that are in and can remove each of them.
- **Encrypted.** Every question and answer, pictures included, is encrypted and authenticated with the Noise protocol
  (`Noise_IK_25519_ChaChaPoly_SHA512`), and a recorded one is refused when it is sent again. Browsers offer their own
  encryption only to pages with a certificate, which a Mac on a studio network cannot have without installing something on
  every phone, so the page brings it along.
- **What remains.** The page itself still arrives over plain HTTP. Someone who can change traffic on the network could
  replace it while a device opens it. Where that is a worry, join the Mac to the phone's hotspot.
- The page is off until you turn it on, and cannot delete a photo or change a file.

## Appearance

Settings > Appearance changes the colors of live shooting, of the large photo and of the library, together or each on
its own.

- **Auto, Light, Dark or Black.** Black turns the pixels of an OLED display off. In Auto, the dark half can be black too.
- **Background**: Graphite, Neutral, Midnight, Forest, Umber, Plum, or your own color. All panels, borders and text
  follow it, and text keeps at least the contrast that the web guidelines ask for, whatever is chosen.
- **Around the picture**: the same color as the toolbar, or white, gray, black, or your own. A right click beside the
  picture changes it too. Middle gray is one click away, for judging exposure and color.
- **Contrast**, **color** and **Liquid Glass** each have a control. The Mac's own Increase Contrast and Reduce
  Transparency count more than what is chosen here.

## Help

**The manual** is in the app, under Help > Clickstop Help (Shift-Command-?), and here as [docs/manual.md](docs/manual.md):
61 pages with search. In the app each page shows the keys as they are now, also after they have been changed.

- **Guided Tour** walks through the real screen, with a ring around the control it talks about, and goes on by itself when
  a step is done. It fits what you mostly do: products, food, portraits, groups, artwork, or importing and choosing.
  It can be started again at any time, from any chapter, in your own window or in a practice copy with a simulated camera
  and photos, which leaves nothing behind.
- **Practice Shortcuts** names a command and waits for its key. Keys that were missed come back first next time.

## Keys

These are the keys that the app comes with. Settings > Shortcuts finds them by name or by key and changes them:
click one and press the new keys, one key or two one after the other. If the keys do something else already, it
says what, and asks before it takes them away from there. Tips on buttons, the menu bar and Help > Keyboard
Shortcuts always show the keys as they are now. Those marked "always" stay the same.

- **The newest photo** opens from the live view with Tab, and Tab goes back. The key stands below the photo in the filmstrip.
- **R then L** and **R then R** rotate the live view or the open photo. R alone still marks: its zones appear at once,
  or in the live view after a third of a second, and are put back as they were when L or R follows within 0.8 seconds.
  Command-L and Command-R do the same in one press.
- **R** and **B**, then **1** to **4**, mark photos with the first or second set of zones. Everything about them can be
  changed under Photo > Edit Marking Buttons.
- **The mouse and the trackpad** have their own part of the page: whether scrolling changes a dial, in which direction
  and how fast.

<details>
<summary><b>All keys</b></summary>

<!-- keys: written by the app's own table, see Tests/ShortcutsTests -->

**Taking Photos**

| Action | Keys |
|---|---|
| Take a photo, or start and stop a series | Space |
| Take a photo without focusing | ⇧Space |
| Series: bracket, stack, interval, Bulb | Q |
| Focus before each shot | U |
| Show the next camera | ⌥⌘C |
| Stop a series, or close what is open | Esc (always) |

**Live View**

| Action | Keys |
|---|---|
| Open the newest photo, and go back to the live view | Tab |
| Open the newest photo | ⌘↓ |
| Back to the live view | ⌘↑ |
| All assistants | T |
| Zoom in, and back | Z, Space while culling |
| Focus controls | K |
| Focus nearer | , |
| Focus farther | . |
| Focus nearer in large steps | ⇧, |
| Focus farther in large steps | ⇧. |
| Histogram, and the color under the pointer | H |
| Next histogram view: waveform, parade, vectorscope, zones | ⇧H |
| Blown highlights | E |
| Blocked shadows | J |
| False color | F |
| Mono, in black and white | M |
| Focus peaking | P |
| Focus points | Y |
| Grid lines | G |
| Next grid design | ⇧G |
| Picture over the live view | O |
| Mirror | V |
| Your own lines | L |
| Depth of field preview | / |
| Rotate left | R then L, ⌘L |
| Rotate right | R then R, ⌘R |
| Rotate the live view with the camera | R then A |
| Move one of your lines, or rotate it with Shift | ←, →, ↑, ↓ (always) |
| Remove one of your lines | Delete (always) |

**Camera Settings**

| Action | Keys |
|---|---|
| Choose the shutter speed | S |
| Choose the aperture | A |
| Choose the ISO | I in the live view |
| Choose the exposure compensation | C in the live view |
| Raise the chosen value | →, ↑ |
| Lower the chosen value | ←, ↓ |
| Type the chosen value | Return |
| Set the chosen value to Auto | Delete |
| Set all values to Auto | ⌥Delete |
| White balance | W |
| Drive | D in the live view |
| All camera settings | X in the live view |
| Choose the dials and buttons | ⇧X |
| All controls, or only what every photo needs | ⌥⌘A |
| Choose the shooting mode, in the order shown | 1 to 9 |
| In an open grid of values | ←, →, ↑, ↓ (always) |

**Looking at Photos**

| Action | Keys |
|---|---|
| Cull, or open the photo large | Return, Space |
| Next photo | → |
| Previous photo | ← |
| Next group | ↓ |
| Previous group | ↑ |
| First photo | Home |
| Last photo | End |
| Next unrated photo | N |
| Compare side by side | C |
| Preview a focus stack or HDR bracket as one photo | ⇧M |
| Keep this one, reject the rest of its group | K |
| Draw on the photo | D |
| Show or hide drawings | ⇧D |
| Adjust exposure, white balance and crop | V |
| Crop the photo | ⇧C |
| Exposure and colors as the camera made them, and back | O |
| Make the photo darker | [ |
| Make the photo brighter | ] |
| Make the photo cooler | ⇧[ |
| Make the photo warmer | ⇧] |
| Close-ups of faces | F |
| Info: what the camera is set to, or wrote into the photo | I, ⇧I in the live view |
| Make a client preview | ⌥⌘P |
| Choose a photo in the library, or several with Shift | ←, →, ↑, ↓, Home, End (always) |
| Go round the photos side by side | Tab (always) |

**Flags, Stars and Colors**

| Action | Keys |
|---|---|
| Pick | P |
| Reject | X |
| Clear all marks | U |
| No stars | 0 |
| 1 to 5 stars | 1 to 5 |
| Red, yellow, green or blue label | 6 to 9 |
| Undo | ⌘Z (always) |

**Shoots and Library**

| Action | Keys |
|---|---|
| New shoot | ⌘N |
| New set | ⇧⌘N |
| Change the set | N in the live view |
| Go to Shoot | ⌘1 |
| Go to Library | ⌘2 |
| Find photos | ⌘F |
| Export: AirDrop, Mail, a folder or Lightroom Classic | ⌘E |
| Copy photos to a folder | ⇧⌘E |
| Show in the Finder | ⇧⌘R |
| Add a folder to the library | ⌘O |
| Larger photos | ⌘+ |
| Smaller photos | ⌘- |

**Importing**

| Action | Keys |
|---|---|
| Import photos | ⇧⌘I |
| Import, also while typing a name | ⌘Return |
| Stop importing | ⌘. |
| Name the shoot | N |
| Cull the photos of a shoot, and back | V |
| Join or separate the day | D |
| Cull the imported photos, also while more are copied | C |
| Choose a shoot | ↑, ↓ (always) |
| Select a shoot, or leave out the selected photos | Space (always) |
| Next or previous photo, or change the break between shoots | ←, → (always) |
| Import | Return (always) |

**On Set**

| Action | Keys |
|---|---|
| On Set: what is watched, and the microphone | ⇧⌘O |
| Photo and reference, back and forth | \ |
| Look for dust and hair now | ⌥⌘L |
| Voice control | ⇧⌘V |
| Next or previous place, while looking for dust | ←, → (always) |
| It belongs there | Delete (always) |

**Setups**

| Action | Keys |
|---|---|
| Bring back a saved setup | ⌥1 to ⌥9 |

**Windows and Display**

| Action | Keys |
|---|---|
| Type what you want: every command in one box | ⌘K |
| Inspector | ⌥⌘I |
| Sidebar | ⌃⌘S |
| Second display for the client | ⇧⌘D |
| Night Mode | ⌥⌘N |
| List of keyboard shortcuts | ? |
| Clickstop Help | ⇧⌘/ |
| Settings | ⌘, (always) |

<!-- end of keys -->

</details>

Drag the bars between panels to resize them, and double-click a bar to reset it.

---

The Barlow fonts in `Resources/Fonts` are under the SIL Open Font License.
An independent app, not affiliated with Canon or Adobe.

© 2026 Charles Bingaman. All rights reserved. The code is public to read, not to reuse.
