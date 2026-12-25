# Sony cameras on PC Remote

What Clickstop knows about controlling Sony cameras over USB, and how well it is known. The facts come from reading
[libgphoto2](https://github.com/gphoto/libgphoto2) (no code taken over) and from real cameras. Three words are used:

- **Confirmed**: seen on the real camera named.
- **Reported**: written down by others who tried it. Built and tested with the simulated camera.
- **Assumed**: our own conclusion, to be tried.

`scripts/try-sony/build.sh && .build/try-sony <folder> look settings photos` tries a real camera without the app, puts every
setting back, and writes down every command with its answer. It never lists, writes or erases a memory card.

## The cameras

| | A5100 (ILCE-5100) | A7R II (ILCE-7RM2) | ILX-LR1 |
|---|---|---|---|
| Vendor and product on PC Remote | 0x054C 0x0957, confirmed | 0x0A6B, reported | 0x0E90, reported |
| Protocol | 0x00C8, by steps, confirmed | by steps, reported | 0x012C, by values, assumed from its age |
| Connecting, list of settings | Confirmed, 36 settings | Not tried | Not tried |
| Live view | 30 pictures a second in M, confirmed. Refused in Movie mode, see below | Not tried. Sony's own app has it. | Not tried |
| Shutter speed, aperture, ISO, compensation | Turned in steps | Turned in steps | Set directly |
| Photos on the memory card too | No, assumed: it has no setting for it. RAW and JPEG arrive on the computer, confirmed | No, assumed | Yes, reported for its generation |
| Place to focus from the computer | No, confirmed: it lists no such control | Not known | Yes, reported |
| Moving the lens | No, confirmed: it lists no such control | Not known | Yes, reported |
| Firmware tried | 3.0 | | |
| Shooting mode from the computer | No, confirmed | Not known | Yes, reported for its generation |
| Zooming a power zoom lens | No, confirmed | Not known | Yes, reported: control 0xD2DD |
| Movies | Lists the button, not tried | Not known | Reported |

In its other USB settings a camera is something else on the cable: an A5100 on Mass Storage is a disk with product 0x07CC
(confirmed), and 0x08E7 on MTP (reported).

## Connecting

1. `0x9201` with 1, then with 2. Each answers with eight bytes.
2. `0x9202` with 0x012C asks for the newer protocol. The answer begins with the one the camera speaks, then lists the codes of
   its settings and of its controls. The A5100 takes half a second for it (confirmed).
3. `0x9201` with 3.
4. `0x9209` gives everything at once: every setting with its value and what else it can be. 1031 bytes and about 30 ms on the
   A5100 (confirmed).

Right after connecting, the A5100 can list everything with zeros for shutter speed, aperture, ISO and battery (confirmed).
The app asks again until there is an ISO.

## When it refuses

**An OK proves nothing on an A5100.** It answers 0x2001 even to controls that it does not have (confirmed). Only a changed value or
picture counts.

A Sony answers most refusals with a code. The A5100 can also refuse by stalling the cable (confirmed, from the log of macOS).
macOS then hands over an empty answer, and the command after it is lost on its way too. `SonySession` takes this as a
refusal, asks for the device info until there is an answer again, and repeats only what never got to the camera or does no harm
twice: never a step of a dial, and never the fetching of a photo.

## Live view

`0x1008` and then `0x1009` for the handle 0xFFFFC002. The real A5100 stalled at `0x1008`, twice, while it was in Movie mode with an
empty battery (confirmed). The likely reason is the mode: Sony's Imaging Edge Webcam shows live view of the A5100 over this very
connection, and its [instructions](https://support.d-imaging.sony.co.jp/app/webcam/en/instruction) ask to set this camera to Auto
first and to turn to movies only once there is a picture. On 2026-12-25 it was refused twice more, with a full battery, and after that the
camera answered nothing at all until it was plugged in again (confirmed; its mode was not written down). Later the same day it was in M,
nothing stalled, and a photo arrived (confirmed). So the app does not ask an A5100 for live view while it is in Movie mode, unless
there was a picture before. Another body is asked there once. Sony's Imaging Edge
Remote controls the A5100 without live view, and shows it for the A7R II
([list](https://support.d-imaging.sony.co.jp/app/imagingedge/en/devices/index.php)). 0xD221 was 0 the first time and 2 the
second; 2 probably means that live view is on (assumed).

ImageCaptureCore on macOS 27 opens the camera and passes these commands on (confirmed). When the camera drops off and comes back,
macOS can announce it again without ever having taken the first one away (confirmed). The app lets go of an older camera in the
same USB place.

## Turning the dials of an A5100

Measured on 2026-12-25, one try each. A change shows in the settings 0.7 to 0.9 s after the command, for every setting. Of five
steps, this many arrived:

| | Shutter speed | Aperture | ISO |
|---|---|---|---|
| Five in one command | 2 | 3 | 2 |
| Single steps without a pause | 4 | 3 | 1 |
| Single steps, 50 ms apart | 4 | 4 | 2 |
| Single steps, 120 ms apart | 5 | 5 | 3 |
| Single steps, 250 ms apart | 5 | 5 | 5 |

So the app sends single steps 250 ms apart, counts them itself, and looks at the end whether all arrived. A way of more than eight
steps begins with one command for all of them.

## What an A5100 does not allow over USB

Tried on 2026-12-25 with the E PZ 18-105mm F4 G OSS, without any effect (confirmed): 0xD2DD with 1 and -1 as one byte, as two bytes
and through 0x9205; the shooting mode 0x500E through 0x9205 and 0x9207, which the camera marks as only shown; 0xD22C and 0xD2DC for
the focus point.

Over its own Wi-Fi the camera has another remote control, which Sony's phone app uses. By
[Sony's list](https://support.d-imaging.sony.co.jp/www/cscs/pmm/page2.php?area=jp&lang=en&mdl=ILCE-5100&abil=32100) it can change the
exposure mode and zoom. Shutter speed, aperture, ISO, white balance, touch focus and the size of the photo that is sent need the app
Smart Remote Control on the camera, which Sony stopped offering in August 2025. Clickstop does not use it.

## After a photo

0x5004 (file format) and 0xD211 (aspect ratio) are closed for about 2.5 s after each photo (confirmed), so the app waits. Center
metering is set with 0x8002 and reported as 2 (confirmed). Manual Reverse (0x8007) is listed and not taken (confirmed). The numbers in
the file names jump, for example from 0769 to 1025 (confirmed).

## Never sent

Three controls erase or format a memory card: 0xD2CA, 0xD2E2 and 0xD61C. They are not in `SonyControl`, a test fails if they
ever are, and the simulated camera notices them. Asking an older camera for its list of files, or for a photo while none is
waiting, can hang it (reported), so neither is ever done.

## Settings of the A5100

As the real camera listed them, in its own order. Nothing here is guessed except the names.

The whole answer is in the simulated camera (`SimulatedSony.realA5100`). It lists values that the camera's menus do not have, such
as ISO 25 and 102400. The real camera did not change to 25 (confirmed), so the app offers 100 to 25600.

| Code | Setting | Can be |
|---|---|---|
| 0x5004 | RAW and JPEG | 0x01, 0x02, 0x03, 0x10, 0x13, 0x20, 0x23. The last two are not explained and not offered. |
| 0x5005 | White balance | 12 values, Kelvin and Custom among them |
| 0x5007 | Aperture | Turned in steps, no list |
| 0x500A | Focus mode | 7 values |
| 0x500B | Metering | Multi, Center, Spot |
| 0x500E | Shooting mode | 21 values. Only shown, set on the camera. |
| 0x5010 | Compensation | -5 to +5 in thirds, turned in steps |
| 0x5013 | Drive | 29 values with brackets and timers |
| 0xD201 | Dynamic range | Off, Auto, 1 to 5 |
| 0xD203 | Size of the JPEG | Large, Medium, Small. In the first moments it lists 23 other values. |
| 0xD20D | Shutter speed | Turned in steps, no list |
| 0xD20F | Kelvin | 2500 to 9900 by 100 |
| 0xD211 | Aspect ratio | 3:2, 16:9 |
| 0xD213 | How focusing went | Shown |
| 0xD215 | Photos waiting | Shown |
| 0xD218 | Battery | -1 to 100 |
| 0xD21D | Recording a movie | Shown |
| 0xD21E | ISO | Auto, 100 to 25600, turned in steps |
| 0xD221 | Live view | 0, 1 or 2 |
| 0xD2C1, 0xD2C2 | Shutter button halfway and fully | |
| 0xD2C7 | Shutter for Bulb | |
| 0xD2C8 | Movie button | |

Not understood yet: 0xD200, 0xD20E, 0xD210, 0xD212, 0xD214 (focal length on others, not here: it stayed the same), 0xD217, 0xD219, 0xD21B, 0xD21C, 0xD21F,
0xD2C3 and 0xD2C5.
