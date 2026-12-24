# OpenTether

A tethered shooting app for Canon EOS cameras on the Mac, controlled over USB.
The target bodies are the EOS R5, EOS R5 C and EOS 5DS R.
It uses macOS's own camera support, so it needs no Canon software or developer
account.

**Status:** connection test. It connects to, shoots with and copies from a real EOS R5.
The EOS R5 C and 5DS R have not been tried yet.

## Run it

Needs macOS 14 or later and either Xcode or Apple's free Command Line Tools.

    scripts/make-app.sh
    open dist/OpenTether.app

Quit other camera apps first (EOS Utility, Lightroom tethering, Photos). To try
the app without a camera, run `open dist/OpenTether.app --args --demo`.

Photos stay on the memory card and are copied to `~/Pictures/OpenTether/<date>/`.

| Key | Action |
|---|---|
| Space | Take a photo |
| S, A, I, C, W | Choose shutter speed, aperture, ISO, exposure compensation or white balance |
| 1 to 8 | Choose the shooting mode, in the order shown |
| Arrow keys | Change the chosen setting |
| Z, G, F, E, H, M, P, O, V | Zoom, grid, false color, highlights, tones, mono, peaking, last photo, mirror |
| T | Show all tools |
| Esc | Close the tools, or go back to live view |
| Cmd-Shift-C | Copy the timing report |
| Cmd-, | Settings: layout, panel sizes and shutter count |

Settings also change when you scroll over them or drag them. Drag the bars between
panels to resize them, and double-click a bar to reset it.

## Code

- `Sources/CanonPTP`: the camera protocol, downloads and timings. Builds on Linux too.
- `Sources/LiveTools`: false color, peaking and the other live view assistants. Builds on Linux too.
- `Sources/CameraSimulator`: a stand-in camera for tests and the demo.
- `Sources/OpenTether`: the Mac app.

Run the tests with `swift test`.
