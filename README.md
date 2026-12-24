<!-- The repository keeps its first name, open-tether. -->
<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/detent-white.svg">
    <img src="docs/detent-black.svg" width="250" alt="Detent">
  </picture>
</h1>

<p align="center">
  A tethered camera app for Canon EOS and the Mac.<br>
  Exposure turns like a lens ring, the next photo is on screen in 5 ms, and a loose cable costs you nothing.
</p>

<p align="center">
  <a href="https://github.com/charlesbingaman/portfolio/blob/main/case-studies/detent.md"><b>Read the case study</b></a> ·
  <a href="#run-it">Run it</a> · <a href="#shooting">Shooting</a> · <a href="#library-and-culling">Culling</a> ·
  <a href="#keys">Keys</a> · <a href="#code">Code</a>
</p>

<a href="https://github.com/charlesbingaman/portfolio/blob/main/case-studies/detent.md"><img src="https://raw.githubusercontent.com/charlesbingaman/portfolio/main/case-studies/img/detent/hero.jpg" alt="Detent's shooting screen above a machined aluminum lens ring"></a>

Detent controls a camera over USB, files every photo as it lands and makes choosing them fast. The target bodies are the
EOS R5, EOS R5 C and EOS 5DS R. It uses macOS's own camera support, so it needs no Canon software or developer account.

**Status:** early. Connecting, live view, exposure settings, tap to focus and copying have been tried with
a real EOS R5. The meter's values, other focus control, series, movies and image quality have only been tried with the simulated
camera, and the EOS R5 C and 5DS R not at all.

## Run it

Needs macOS 14 or later and either Xcode or Apple's free Command Line Tools.

    scripts/make-app.sh
    open dist/Detent.app

Quit other camera apps first (EOS Utility, Lightroom tethering, Photos). To try
the app without a camera, run `open dist/Detent.app --args --demo`.

## Cameras

| Camera | State |
|---|---|
| Canon EOS R5 | Tried: connection, live view, exposure settings, tap to focus, copying, shutter count |
| Canon EOS R5 C, EOS 5DS R | Meant to work, not tried yet |
| Other Canon EOS cameras with EOS Utility support | May work, not tried |
| Other makers | Not supported |

A model that was not tried can be used all the same. Detent says so once when it connects.

If no camera is found, the window lists what to check, and says whether the Mac sees the camera at all or another
app may be holding it. Help > Activity Log keeps connections, photos and problems, and copies them for a bug report.
It stays on the Mac.

## Shoots and folders

Photos stay on the memory card and are copied to the Mac. Name a shoot and its sets, and
each photo is filed and named as it arrives:

    ~/Pictures/Detent/2026.12.24 Winter still life/Pears/2026.12.24_Winter still life_0156.CR3

Files are named like the folder, with the camera's own number. A RAW and its JPEG get the
same name. If another photo in the shoot has that number, the new one gets "-2"; an existing
file is never replaced. Without a shoot, photos go to `~/Pictures/Detent/2026.12.24/` as
`2026.12.24_0156.CR3`. Imported photos and movies are named the same way.

Other names can be put together in Settings > Files or in New Shoot, from parts that are clicked, dragged
or typed: shoot, set, date and time, camera, the camera's number or file name, ISO, shutter speed, aperture
and a counter. Folders always start with the date. While you shoot, the title bar says what the next photo
will be called.

If the camera takes RAW and JPEG, Settings > Files can leave the RAWs on the card while you shoot. Import
counts them and brings them in later under the same names.

If `~/Pictures/OpenTether` exists from an earlier version, photos keep going there.

## Import from the card

Press Shift-Cmd-I, or use the toolbar button. Detent reads the camera's card over USB and
groups the photos by day and by breaks in time, so a morning and an afternoon become two
shoots. New photos are ticked. Name each shoot, or make one of the whole day, then import.
It only reads the card and never deletes from it. Copied photos are remembered in
`~/Library/Application Support/Detent/Copied photos.txt`, so they are not offered twice.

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
each day, plus any folder or drive you add. A shoot that goes past midnight stays under the day it is
named after. It reads photos where they are and never moves, renames or deletes one. Search by name,
camera, lens or exposure (`iso>800 is:pick`, `lens:50 -camera:r6`), filter by flag, stars, color, set,
camera or lens, and save a search in the sidebar.

Return starts culling. The next photos are opened before you reach them, so the arrow keys show each
one at full size at once. Home and End go to the first and the last.
Photos taken in one go are grouped: Up and Down jump from group to group,
K keeps the photo on screen and rejects the rest of its group, and C puts them side by side with one
shared zoom. The zoom stays on the same spot from photo to photo. Every mark can be undone, and
rejecting only marks. A photo stays on screen when you mark it, so it can get stars and a color; turn on
Settings > Marking > Auto-advance on rating to see the next one at once.

Detent can point out closed eyes, missed focus, blown highlights and the best of a group. This runs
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

**Assistants for photos** are the live view's, for a photo you have already taken, in the library and beside
the live view. H shows the histogram (see below), and the color under the pointer in RGB, HSB
and Lab. E paints blown highlights red and J blocked shadows blue; drag the lines in the histogram to change where
they start. Shift-G lays the grid lines and the crop of the live view over the photo, and I shows what the camera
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

Command-L and Command-R turn a photo on this Mac's screens, and "Open With" hands it to another app. Turning never
changes the file, so copies and the client's web page show it as it was taken.

Press D to draw on a photo with a pen, an arrow or a circle, for a retoucher or as a reminder. Drawings
are kept apart from the photo, which never changes.

"Copy Photos to Folder" (Shift-Cmd-E) copies chosen photos for a client or another program, with
their flags, stars and colors in a sidecar file beside each RAW, and a JPEG with the drawing on it for
each photo you drew on.

A RAW and its JPEG are one photo everywhere: both files are kept, the RAW is shown, and a mark counts
for both.

**Marking buttons** divide the chosen photo in the filmstrip into zones for touch or keys, while shooting
and while culling, and leave the large picture free. Up to six sets, each with two to six zones of any size, can be changed on a real photo: what a
tap and a long press do (several steps in a row if you like), names, icons, colors, labels and keys.
Sets can be exported and shared.

## Lightroom Classic

Choose "Set Up Lightroom Classic" in the app once, then reopen Lightroom. Library >
Plug-in Extras > Detent Status in Lightroom says whether it works. Each photo is then added to the open catalog
where it is, in a collection for its set. A RAW and JPEG are stacked if they share a folder.
A shoot can have a develop preset, which each photo gets once, when it is added.
Photos wait if Lightroom is closed. This has not been tried with a real catalog yet.

## Shooting

- **Numbers** are dials: scroll over one, drag it, use the arrow keys, or double-click it to type a value.
  Where the camera chooses, as the shutter speed on Av, the dial follows its meter and says Auto.
  On Fv, turn a dial to lock its value, and press Delete or click Auto to give it back to the camera. Auto is
  blue while the camera chooses. Exposure compensation is always there on Fv, and is what the keys change first.
- **File format, white balance, drive, metering and focus** open as grids from the buttons below the dials.
  Everything else the camera lets the computer change is in Camera Settings (X).
- **Focus** (K): tap to focus, move the lens in fine steps, and magnify by itself while it moves.
- **Series** (Q): brackets of up to 19 photos by shutter speed, aperture or ISO, focus stacks between two points set on
  the live view, intervals, a timer and Bulb. A series can start and end by the clock, also on chosen days of the week.
- **Night Mode** (Option-Cmd-N) darkens and reddens the display, for work in the dark. The Mac's own colors come back
  when Detent quits.
- **Grid lines** (G): the button at the top right turns them on, and the arrow below it changes the design: thirds,
  golden ratio, spirals, diagonals, grids, safe areas, frames, or your own lines at any angle. Colors, thickness and
  opacity are yours, sets can be saved, and crops of any shape, a layout or an earlier photo can lie over the live
  view too (Option-Cmd-I).
- **Movies**: Camera > Record Movie records onto the card, and Detent copies the movie afterwards. Photos go first, and
  a movie over 4 GB stays on the card. Camera > Record Live View makes a movie of what the live view shows.
- **Zoom** (Z) magnifies 5 and then 10 times. Depth of field preview (/) closes the lens to the aperture of the photo.
- **Several cameras**: a second camera on USB is connected beside the first, and photos of all of them go into the
  shoot. The camera button in the toolbar and Option-Cmd-C change the one on screen. One press can fire them all,
  a moment apart. Series, bursts and movies use the camera on screen.
- **Setups** (Option-1 to 9) bring back camera settings, grid lines, layout and how files are kept at once.
- **Ready for long series**: the Mac stays awake while a series, a movie or a copy runs (keep the lid open), and
  the app warns when the camera's battery or a drive is running low.
- **Turned live view** (Command-L, Command-R): for a camera that is upright or hangs over a table.
- **Photo info**: photographer, copyright, caption and keywords go into a sidecar file beside each RAW and into
  Lightroom. Type your name once: it stays for every shoot and import until you change it, and the copyright line
  is made from it and the year, as in "© 2026 A Name". A line you type yourself stays as you typed it.
- **Barcodes**: hold a barcode or QR code into the live view to start a set with its name.
- **A second copy** of every photo can go to another drive a moment after the first is safe. If the drive is away,
  photos wait and follow. The camera button in the toolbar says whether your photos are in 2 places.
- **A loose cable** loses nothing. Detent reconnects by itself, copies what was waiting, and collects the photos
  taken with the camera's own button in the meantime.

## On set

The eye button watches while you work. What it finds stands in one line under the picture, never on it.
Everything runs on this Mac, and nothing is marked, moved or changed for you.

- **Watch the set** compares each new photo with the approved one: a bumped camera, a light that did not fire,
  a color shift, something that moved. Your newest pick is the reference, or any photo you choose. The backslash
  key goes back and forth between the two.
- **Dust and hair**: a tour from place to place at 100%, with specks, hairs, lint, a crooked label and a smudged
  lens. Once you pick a clean photo, only what is new since then is shown, which also works on speckled enamel or
  stone. It does not find fingerprints, or a hair that lies dead straight.
- **Group shots**: follows everyone through the photos and says who has no good one yet.
- **Voice control** (Shift-Cmd-V): "Camera, next set, two stops down, mark that one". The panel lists what
  you can say. It needs macOS 26, English commands, and your permission to use the microphone.

## Showing photos to a client

Shift-Cmd-D opens a window without controls that fills a second display. "Share on This Network" in the Client
panel opens a page for phones and tablets, with hearts and notes that arrive in the app. It is off until you turn
it on. The page is reached only with the link, which has a new random code each time. It uses plain HTTP, so use
it on a network you trust. Nothing is uploaded, and the page cannot change or delete a photo.

## Keys

| Key | Action |
|---|---|
| Space | Take a photo, or start or stop a series. Hold it for a burst in a continuous drive mode |
| Shift-Space | Take a photo without focusing first |
| S, A, I, C | Choose shutter speed, aperture, ISO or exposure compensation |
| Delete, Option-Delete | Set the chosen value to Auto, or all of them, where the camera allows it, as on Fv |
| W, D | Open white balance or drive |
| Arrow keys, Return | Change the chosen setting, or type its value |
| 1 to 8 | Choose the shooting mode, in the order shown |
| K; comma and period | Focus controls; focus nearer and farther, with Shift in large steps |
| Q, X, T | Series, camera settings, all assistants |
| Z, G, O, V, Y, U | Zoom, grid lines, picture overlay, mirror, focus areas, focusing before each shot |
| F, E, J, H, M, P | False color, highlights, shadows, tones, mono, peaking |
| L | Place your own lines: drag a line or its handles, scroll to turn it, arrows to nudge, Shift-arrows to turn, Delete to remove |
| Shift-H | Next view of the histogram: waveform, RGB parade, vectorscope, zones |
| R, B, then 1 to 4 | Mark photos with the first or second set of zones. Everything about them can be changed under Photo > Edit Marking Buttons |
| Cmd-1, Cmd-2 | Shoot, or library |
| N, Cmd-N, Shift-Cmd-N | Change the set, new shoot, new set |
| Option-1 to 9 | Bring back a setup |
| Shift-Cmd-I, Shift-Cmd-R | Import photos from the card, show the photos in the Finder |
| Shift-Cmd-D, Option-Cmd-I | Client display, inspector |
| Shift-Cmd-O, Shift-Cmd-V | What is watched on set, voice control |
| Option-Cmd-L, then Left, Right, Delete | Look for dust and hair, go from place to place, take one off the list |
| Backslash | The new photo and the reference, back and forth |
| Esc | Close what is open, or go back to live view |

While a photo is on screen, in the library or beside the live view:

| Key | Action |
|---|---|
| Arrow keys | Next or previous photo; in the library, Up and Down go to the next group |
| P, X, U | Pick, reject, clear all marks |
| 1 to 5, 0; 6 to 9 | Stars; color label |
| K | Keep this photo, reject the rest of its group |
| Z, or Space in the library | Zoom in on the face or focus point, and back |
| C, Tab | Compare side by side, go round them |
| D, Shift-D | Draw on the photo, with Shift held for straight arrows and round circles; show or hide drawings |
| H, E, J, Y, I | Histogram with the color under the pointer, blown highlights, blocked shadows, focus points, photo info |
| Shift-H | Next view of the histogram, as in the live view |
| Shift-G | The live view's grid lines on the photo (beside the live view G does the same) |
| Cmd-L, Cmd-R | Turn the photo on screen; the file stays as it is |
| N, F, G (library) | Next unrated photo, close-ups of faces, back to all photos |
| Cmd-Z | Undo |

Every command is in the menu bar too, and Help > Keyboard Shortcuts lists the keys. Settings also change when you scroll over them or drag them. Drag the bars between
panels to resize them, and double-click a bar to reset it.

## Code

- `Sources/CanonPTP`: the camera protocol, downloads and timings. Builds on Linux too.
- `Sources/Cameras`: what the app asks of any camera, whoever made it, and series, setups and focus built on that. Builds on Linux too.
- `Sources/ClientPage`: the page for the client's phone or tablet. Builds on Linux too.
- `Sources/LiveTools`: false color, peaking, the histogram's views and the other live view assistants. Builds on Linux too.
- `Sources/Shoots`: folders, file names, numbering and the Lightroom inbox. Builds on Linux too.
- `Sources/Ingest`: groups the card's photos into shoots and remembers what was copied. Builds on Linux too.
- `Sources/Assist`: compares sets, finds specks, follows groups, learns picks and understands spoken commands. Builds on Linux too.
- `Sources/Library`: finds shoots, reads what the camera wrote, groups bursts, searches. Builds on Linux too.
- `Lightroom`: the Lightroom Classic plug-in and its test.
- `Sources/CameraSimulator`: a stand-in camera for tests and the demo.
- `Sources/Detent`: the Mac app. It follows Apple's Human Interface Guidelines: standard toolbar,
  menus, sheets and forms, with Liquid Glass (`floatingGlass`, `floatingButton` in `Theme.swift`)
  only on controls that float over the picture.

Run the tests with `swift test`.

The Barlow fonts in `Resources/Fonts` are under the SIL Open Font License.
An independent app, not affiliated with Canon or Adobe.

© 2026 Charles Bingaman. All rights reserved. The code is public to read, not to reuse.
