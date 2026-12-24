# Detent

<!-- The repository keeps its first name, open-tether. -->

A tethered shooting app for Canon EOS cameras on the Mac, controlled over USB.
The target bodies are the EOS R5, EOS R5 C and EOS 5DS R.
It uses macOS's own camera support, so it needs no Canon software or developer
account.

**Status:** early. It connects to, shoots with and copies from a real EOS R5.
The EOS R5 C and 5DS R have not been tried yet.

## Run it

Needs macOS 14 or later and either Xcode or Apple's free Command Line Tools.

    scripts/make-app.sh
    open dist/Detent.app

Quit other camera apps first (EOS Utility, Lightroom tethering, Photos). To try
the app without a camera, run `open dist/Detent.app --args --demo`.

## Shoots and folders

Photos stay on the memory card and are copied to the Mac. Name a shoot and its sets, and
each photo is filed and numbered as it arrives:

    ~/Pictures/Detent/2026.12.24 Winter still life/Pears/Winter-still-life_Pears_0001.CR3

A RAW and its JPEG get the same number. An existing file is never replaced. Without a
shoot, photos go to `~/Pictures/Detent/<date>/` under the camera's own names.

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
change the break, D joins or splits the day, V shows the photos large, Return imports and
Esc closes. While you type a name, Return goes to the next name and Cmd-Return imports.
Cmd-Period stops an import.

## Lightroom Classic

Choose "Set Up Lightroom Classic" in the app once, then reopen Lightroom. If the plug-in is
off, turn it on in File > Plug-in Manager. Each photo is then added to the open catalog
where it is, in a collection for its set. A RAW and JPEG are stacked if they share a folder.
Photos wait if Lightroom is closed. This has not been tried with a real catalog yet.

## Keys

| Key | Action |
|---|---|
| Space | Take a photo |
| Shift-Space | Take a photo without focusing first |
| U | Autofocus before each photo, on or off |
| L | Place your own guide lines: drag a line or its handles, scroll to turn it, arrows to nudge, Shift-arrows to turn, Delete to remove |
| S, A, I, C, W | Choose shutter speed, aperture, ISO, exposure compensation or white balance |
| R, B | Mark photos with the first or second set of four buttons |
| 1 to 4 while marking | Press one of the four buttons. Their keys, names and actions can be changed in Settings |
| Arrow keys while looking at a photo | Next or previous photo |
| 1 to 8 | Choose the shooting mode, in the order shown |
| Arrow keys | Change the chosen setting |
| Z, G, F, E, H, M, P, O, V | Zoom, grid, false color, highlights, tones, mono, peaking, last photo, mirror |
| N | Change the set |
| Cmd-N | Start a new shoot |
| T | Show all assistants |
| Esc | Close the assistants, or go back to live view |
| Cmd-Shift-I | Import photos from the card |
| Cmd-Shift-N | Start a new set |
| Cmd-Shift-R | Show the photos in the Finder |
| Cmd-Shift-C | Copy the timing report |
| Cmd-, | Settings: layout, panel sizes and shutter count |

Every command is in the menu bar too, and Help > Keyboard Shortcuts lists the keys. Settings also change when you scroll over them or drag them. Drag the bars between
panels to resize them, and double-click a bar to reset it.

## Code

- `Sources/CanonPTP`: the camera protocol, downloads and timings. Builds on Linux too.
- `Sources/LiveTools`: false color, peaking and the other live view assistants. Builds on Linux too.
- `Sources/Shoots`: folders, file names, numbering and the Lightroom inbox. Builds on Linux too.
- `Sources/Ingest`: groups the card's photos into shoots and remembers what was copied. Builds on Linux too.
- `Lightroom`: the Lightroom Classic plug-in and its test.
- `Sources/CameraSimulator`: a stand-in camera for tests and the demo.
- `Sources/Detent`: the Mac app. It follows Apple's Human Interface Guidelines: standard toolbar,
  menus, sheets and forms, with Liquid Glass (`floatingGlass`, `floatingButton` in `Theme.swift`)
  only on controls that float over the picture.

Run the tests with `swift test`.

The Barlow fonts in `Resources/Fonts` are under the SIL Open Font License.
An independent app, not affiliated with Canon or Adobe.
