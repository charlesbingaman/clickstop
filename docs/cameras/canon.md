# Canon EOS cameras

What Clickstop knows about controlling each model over USB, and how well it is known. The facts come from reading
[libgphoto2](https://github.com/gphoto/libgphoto2) (no code taken over), from what its users recorded with their own cameras, and
from one real EOS R5. No file or fact comes from Canon's developer kit.

- **Tried**: used with Clickstop and a real camera. These are the **EOS R5**, the **R5 C** and the **5DS R**.
- **Commands seen**: someone recorded what a real camera of this model offers, and the commands that Clickstop needs are in that list.
  Clickstop itself has not been tried with it.
- **Seen elsewhere**: libgphoto2 names it as a camera it controls, or has a record without the list of commands. Not tried with Clickstop.
- **Assumed**: nothing written down was found. It should work like the models of its time.

The list in the code is `Sources/Cameras/CameraModel.swift`. Only a shoot with the real camera may turn a model into a tried one.

## The models

| Model | Also called | How well it is known |
|---|---|---|
| EOS R5 |  | **Tried** |
| EOS R1 |  | Seen elsewhere |
| EOS R3 |  | Seen elsewhere |
| EOS R5 Mark II | EOS R5m2 | Seen elsewhere |
| EOS R5 C | EOS R5C | **Tried** |
| EOS R6 Mark III | EOS R6m3 | Seen elsewhere |
| EOS R6 Mark II | EOS R6m2 | Commands seen |
| EOS R6 |  | Commands seen |
| EOS R7 |  | Commands seen |
| EOS R8 Mark II | EOS R8m2 | Assumed |
| EOS R8 |  | Seen elsewhere |
| EOS R10 |  | Commands seen |
| EOS R50 V |  | Seen elsewhere |
| EOS R50 |  | Commands seen |
| EOS R100 |  | Commands seen |
| EOS R | EOS Ra | Commands seen |
| EOS RP |  | Seen elsewhere |
| EOS-1D X Mark III |  | Seen elsewhere |
| EOS-1D X Mark II |  | Seen elsewhere |
| EOS-1D X | EOS-1D C | Seen elsewhere |
| EOS-1D Mark IV |  | Seen elsewhere |
| EOS 5DS R |  | **Tried** |
| EOS 5DS |  | Seen elsewhere |
| EOS 5D Mark IV |  | Seen elsewhere |
| EOS 5D Mark III |  | Commands seen |
| EOS 5D Mark II |  | Commands seen |
| EOS 6D Mark II |  | Seen elsewhere |
| EOS 6D |  | Commands seen |
| EOS 7D Mark II |  | Commands seen |
| EOS 7D |  | Commands seen |
| EOS 90D |  | Commands seen |
| EOS 80D |  | Seen elsewhere |
| EOS 70D |  | Commands seen |
| EOS 60D | EOS 60Da | Commands seen |
| EOS 50D |  | Commands seen |
| EOS 77D | EOS 9000D | Commands seen |
| EOS 850D | EOS Rebel T8i, EOS Kiss X10i | Seen elsewhere |
| EOS 800D | EOS Rebel T7i, EOS Kiss X9i | Seen elsewhere |
| EOS 760D | EOS Rebel T6s, EOS 8000D | Seen elsewhere |
| EOS 750D | EOS Rebel T6i, EOS Kiss X8i | Seen elsewhere |
| EOS 700D | EOS Rebel T5i, EOS Kiss X7i | Commands seen |
| EOS 650D | EOS Rebel T4i, EOS Kiss X6i | Commands seen |
| EOS 600D | EOS Rebel T3i, EOS Kiss X5 | Commands seen |
| EOS 550D | EOS Rebel T2i, EOS Kiss X4 | Seen elsewhere |
| EOS 500D | EOS Rebel T1i, EOS Kiss X3 | Seen elsewhere |
| EOS 250D | EOS Rebel SL3, EOS 200D II, EOS Kiss X10 | Seen elsewhere |
| EOS 200D | EOS Rebel SL2, EOS Kiss X9 | Commands seen |
| EOS 100D | EOS Rebel SL1, EOS Kiss X7 | Commands seen |
| EOS 2000D | EOS Rebel T7, EOS 1500D, EOS Kiss X90 | Commands seen |
| EOS 1300D | EOS Rebel T6, EOS Kiss X80 | Commands seen |
| EOS 1200D | EOS Rebel T5, EOS Kiss X70, EOS Hi | Commands seen |
| EOS 1100D | EOS Rebel T3, EOS Kiss X50 | Seen elsewhere |
| EOS 4000D | EOS Rebel T100, EOS 3000D | Seen elsewhere |
| EOS M6 Mark II | EOS M6m2 | Commands seen |
| EOS M50 Mark II | EOS M50m2, EOS Kiss M2 | Commands seen |
| EOS M50 | EOS Kiss M | Commands seen |
| EOS M200 |  | Seen elsewhere |
| EOS M100 |  | Commands seen |
| EOS M10 |  | Commands seen |
| EOS M6 |  | Commands seen |
| EOS M5 |  | Commands seen |
| EOS M3 |  | Commands seen |
| EOS M2 |  | Seen elsewhere |
| EOS 40D |  | Commands seen, only for single photos |
| EOS 450D | EOS Rebel XSi, EOS Digital Rebel XSi, EOS Kiss X2, EOS Kiss Digital X2 | Commands seen, only for single photos |
| EOS 1000D | EOS Rebel XS, EOS Digital Rebel XS, EOS Kiss F, EOS Kiss Digital F | Commands seen, only for single photos |
| EOS M |  | Cannot be controlled: its recorded list has no command for taking a photo |

Left out on purpose: PowerShots and Cinema EOS cameras, which are led in other ways, and EOS cameras from before the 40D, which
have none of these commands. A Canon that is not in the list can still be connected, and Clickstop says that it has not been tried.

## What differs

| | How | How well it is known |
|---|---|---|
| Settings | Every camera says which values it takes, and only those are shown. A value whose meaning nobody has written down is left out. | Works so on the EOS R5 |
| Shooting mode | The EOS R5 has no dial and takes a new mode directly. A camera with a dial must list `0x9088` and its modes under `0xD138`. Clickstop then sends `0x9088` with 1, sets the mode, and gives the dial back with 0 when it disconnects. | Reported for the R50 and R6 Mark II, assumed for others |
| EOS M | Control starts with mode 0x15 instead of 1, except on the M6 Mark II. Live view needs the camera's output set to 8, except on the M6 Mark II and M50 Mark II. | Reported |
| Photos with an EOS M | The shutter button is pressed all the way with `0x9128` 3, so it always focuses first. If it cannot focus, there is no photo and no error. | Reported |
| Bulb with an EOS M | Offered only when the camera lists `0x9125`. | Assumed |
| EOS 40D, 450D, 1000D | A photo is one command, `0x910F`. Its answer 1 means that the camera could not focus. | Reported |
| Size of the picture | Focus places are counted in pixels of the largest photo, so Clickstop needs the sensor's size. It is taken from Canon's specifications. | Works so on the EOS R5 |
| Color temperature | Each model sees colors differently. The values are those that LibRaw lists. The EOS R8 Mark II is not in there and uses the values of the EOS R5. | Assumed |

## Trying a model

1. Set an ordinary shooting mode such as M, put a card in, connect the cable, open Clickstop.
2. Look at live view, and touch a place to focus.
3. Change shutter speed, aperture, ISO and white balance, and compare them with the camera's screen.
4. Take a RAW, a JPEG and a RAW+JPEG photo, then a short series.
5. With a mode dial: choose a mode in Clickstop, quit it, and check that the dial works again.
6. Unplug the cable during live view and plug it in again.

Help > Activity Log keeps what happened. Copy it into an issue with the name of the camera and its firmware.
