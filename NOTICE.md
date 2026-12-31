Canon does not publish its USB camera protocol. The operation codes, record
layouts and exposure value codes used here were learned by reading
[libgphoto2](https://github.com/gphoto/libgphoto2) (LGPL-2.1-or-later). No
libgphoto2 code is included or linked. Thank you to its contributors. What other models than the EOS R5 can do, and what
some call themselves, was learned from the reports of real cameras that its users have published there, and the names of
models in other parts of the world from [ExifTool](https://exiftool.org). How the sensors of further models see colors
was read from the values listed in [LibRaw](https://github.com/LibRaw/LibRaw), without its code.

Sony's USB protocol for cameras set to PC Remote is not published either. Its operation codes, property codes and values were
learned from libgphoto2 in the same way, and then checked on real cameras. [docs/cameras/sony.md](docs/cameras/sony.md)
says which facts were confirmed. No libgphoto2 code and none of Sony's software is included or linked.

How Canon bodies report their shutter count was learned from the documentation of
[canon-shutter-wpd](https://github.com/mkov-dev/canon-shutter-wpd) and
[Open Shutter Count](https://github.com/DigitalN/Open-Shutter-Count) (GPL-3.0-or-later),
and where the EOS R5 stores it in photos from [ExifTool](https://exiftool.org), as well as
where Canon photos keep their white balance, picture style, exposure mode and firmware.
How they report being held vertically was learned from [groundglass](https://github.com/akhater/groundglass), whose author
measured it on an EOS R6 Mark III. No code from these projects is included.

How Canon cameras are found, paired and led over Wi-Fi was learned from the documentation of
libgphoto2 (LGPL-2.1-or-later), from groundglass, from
[Julian Schroden's articles](https://julianschroden.com) on PTP/IP,
[canon_custom_connect](https://github.com/huynguyen305/canon_custom_connect) and
canon-eos-utility-linux (GPL). No code from these projects is included.

The pages for phones and tablets contain [TweetNaCl.js](https://github.com/dchest/tweetnacl-js) 1.0.3 by its contributors,
unchanged and in the public domain, for the keys that browsers do not offer to pages on a local network. How the browser
and the Mac greet each other follows the [Noise Protocol Framework](https://noiseprotocol.org) by Trevor Perrin, which is
in the public domain, and is tested against the values published by the cacophony project.

This project is not affiliated with or endorsed by Canon or Sony.
