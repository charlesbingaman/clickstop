/// How people ask for what the manual says. Each line has a page, a passage on it if one answers best, and some questions in everyday words.
/// They are never shown. `Answers` compares what someone asks with them, and shows the passage.
///
/// To add one: write it as someone would who does not know the app's own words. Small words, forms of a word and most synonyms take care of themselves.
enum Questions {
    static let all = """
        first-shoot: how do i start; quick start; how does this app work; first steps for a beginner

        connect: camera not detected; camera not recognized; camera not found; mac does not see the camera; how do i connect my camera; hook the camera up to the laptop; how do i tether; do i need canon software; do i need a driver
        connect/Use a cable that carries data: which cable do i need; which cable is the right one; what usb cable; is my cable ok; does any usb-c cable work
        connect/Allow the removable volume: why does it ask for permission; removable volume; files and folders permission; what does allow access mean
        connect/Plug it into the Mac itself: can i use a usb hub; does a dock work; can i use an adapter
        connect/Check the camera’s USB setting: which usb setting on the camera; choose usb connection app; camera menu setting for the computer
        connect/Quit other camera apps: can i use eos utility at the same time; another app is using the camera; capture one is open too
        connect/Which cameras: which cameras are supported; does it work with my camera; does it work with canon r6; is my camera compatible; does it support nikon or fuji; other brands
        connect/A fast cable: is my cable fast enough; usb 3 or usb 2; how do i see the connection; how do i see the battery; how full is the card; how many photos are left on the card; how many photos still fit

        sony: does it work with a sony; how do i connect a sony; sony alpha setup; a7 a6000 support
        sony/Set it to PC Remote: which usb mode on a sony; pc remote setting; sony is seen as a disk
        sony/Where the photos are: sony photos are not on the card; does the sony save to the card

        wireless: how do i shoot without a cable; tether over wifi; connect by wifi; wireless shooting; pair the camera with the mac; get rid of the cable
        wireless/Speed: live view is laggy; live view stutters over wifi; wifi is slow; choppy picture; live view delay
        wireless/Out of reach: how far away can i be with wifi; walk away with the camera; wifi range
        wireless/The wrong kind of connection: camera does not appear in the wifi window; pairing does not work; connect to smartphone or eos utility
        wireless/Permission: local network permission; pairing with the mac fails
        wireless/The network: camera not found over wifi; which network do i need; shoot on location without wifi; does it need the internet

        trial: how long is the free trial; is there a free trial; how many days are left; is it free; how much does it cost; is it a subscription; what is the price
        trial/When the trial ends: what happens after the trial; do i lose my photos when the trial ends; my trial has expired; does the trial stop in the middle of a shoot; what is free; can i use clickstop for free; why is there a star on the button; why are my new photos not saved; where are my photos in the free version; what does the premium label mean
        trial/Get Clickstop Premium: how do i buy clickstop; how do i get premium; what is clickstop premium; how do i unlock the full version; get a license
        trial/On another Mac: restore my purchase; use my license on a second mac; i already paid

        screen: what do the buttons do; explain the screen; what is on the screen; what is this button
        screen/Few controls, or all of them: where did my buttons go; too many buttons; fewer controls; simple view; show all controls; go back to the simple screen; something is hidden; where are the other settings
        screen/The toolbar: add a button to the toolbar; change the toolbar; remove a toolbar button

        learn: is there a tutorial; show me how the app works; learn the app; teach me; is there a tour
        learn/Practice camera: practice without a camera; try the app without a camera; demo mode; pretend camera; simulated camera
        learn/Practice the shortcuts: learn the shortcuts; practice the keys; memorize the keys

        products: how do i shoot products; tips for product photos; catalog photos
        products/Glass and metal: how do i shoot glass; reflections on metal
        food: how do i shoot food; tips for food photos; overhead table shot
        portraits: how do i shoot portraits; tips for portraits; shoot people
        portraits/Closed eyes: someone closed their eyes in a portrait
        groups: how do i shoot a team; tips for group photos
        artwork: how do i photograph paintings; reproduce artwork; photograph documents
        artwork/Square to the camera: keep the painting straight; camera square to the wall
        artwork/Even light: is the light even across the picture

        dials: how do i change the aperture; how do i change the iso; how do i change the shutter speed; how do i set the exposure; turn a dial; change a value
        dials/Type: type an exact value; enter a number for the shutter speed
        dials/On and off: choose which dials are shown; hide a dial; add a dial for the color temperature
        dials/Dials that come by themselves: exposure compensation is gray; a dial appeared by itself; compensation does nothing; kelvin dial disappeared
        dials/Dials that come by themselves#2: scrolling changes the dials by accident; dial changes when i scroll

        modes/M: what is manual mode; keep the same exposure for every photo; same exposure for every frame; stop the exposure from changing; which mode for flash
        modes/Av and Tv: what is aperture priority; what is shutter priority; what does av mean; what does tv mean; why does a dial move by itself; why can't i change the shutter speed; why can't i change the aperture
        modes/Fv: what does fv mean; flexible priority
        modes/What the camera chooses: what will the camera choose on auto; auto exposure value; auto iso
        modes/May be too dark or too bright: warning that the photo may be too dark
        modes/Fv in practice: how do i lock a value; how do i set a value back to auto

        camera-settings/File format: shoot raw; shoot jpeg only; shoot raw and jpeg together; change the image quality; what is craw; smaller files from the camera
        camera-settings/RAW and JPEG are one photo: why do i see only one photo of raw and jpeg; where is the jpeg; only copy the jpegs
        camera-settings/Drive: burst mode; continuous shooting; high speed; self timer on the camera; change the drive mode
        camera-settings/Metering: spot metering; how does the camera measure light
        camera-settings/Focus mode and area: eye detection; face tracking; servo or one shot; change the focus area; follow a moving subject
        camera-settings/The buttons below the dials#2: picture style; silent shutter; electronic shutter; all camera menu settings; a setting is dimmed

        color: set the white balance with a gray card; white balance from something gray; colors are wrong in the live view; everything is too yellow; picture has a color cast; set the kelvin; use the color picker for white balance

        take: how do i take a photo; how do i fire the shutter; shutter key; trigger the camera from the keyboard; shoot from the computer
        take/Bursts: how do i shoot a burst; hold for several photos; shoot fast action
        take/If you focus by hand: stop it from focusing before each photo; turn autofocus off; keep the focus where it is; focus lock
        take/What happens to the photo: what happens after i take a photo; where does a photo go after the shot

        focus: how do i focus; tap to focus; click to focus; where does it focus
        focus/In steps: focus manually from the computer; move the lens from the mac; fine focus; focus in tiny steps; change focus without touching the camera
        focus/Magnify: zoom in to check the focus; is it sharp; magnify the live view to focus; pictures are blurry
        focus/Peaking: what is peaking; colored lines on sharp edges; change the peaking color
        focus/Focus points: show the focus point; where did it focus
        focus/Depth of field: preview the depth of field; how much is in focus; see how blurry the background will be

        series/Bracket: shoot hdr; exposure bracketing; several exposures of the same picture; take a dark and a bright version
        series/Focus stack: everything sharp from front to back; focus stacking; focus bracketing
        series/Bulb: exposure longer than 30 seconds; long exposure; five minute exposure; bulb mode; light trails; shoot stars
        series/Repeat: take a photo every ten seconds; timelapse; interval timer; take photos automatically; take a picture every minute
        series/Schedule: start shooting at a certain time; shoot tomorrow morning; schedule photos
        series/Brackets, stacks and intervals#2: stop the timelapse; end a series; cancel the stack; self timer; countdown before the photo
        series/A focus stack, step by step: how do i set up a focus stack; set the start and end of the stack
        series/A focus stack, step by step#2: does it merge the focus stack; blend the stack; combine hdr photos; stack in helicon; stack folder

        movies: record a video; how do i film; shoot a clip; my movie is not on the mac; where is my video; movie too large
        movies/Movies#2: record the screen; record the live view; behind the scenes clip

        cameras: use two cameras; connect a second camera; multiple cameras at once
        cameras/All at once: fire all cameras together; trigger both cameras
        cameras/Change the picture: switch to the other camera

        setups: save my settings; save my camera settings for next time; load a preset; store my setup; bring back my settings; remember this look of the screen

        light: show the histogram; how do i read the histogram; is my exposure right; check the exposure
        light/Waveform: what is the waveform; use the waveform
        light/RGB Parade: what is the parade
        light/Vectorscope: check skin tones; are the skin tones right; what is the vectorscope
        light/Zones: zone system
        light/Measuring points: measure the light at a point; light ratio between subject and background; how many stops brighter is the background; match yesterday's light
        light/highlights: red areas on the picture; why is part of the picture red; overexposed; blown out; highlights too bright; zebra; clipping warning
        light/shadows: blue areas on the picture; why is part of the picture blue; underexposed; too dark parts; shadows too dark
        light/falseColor: what is false color; strange colors in the live view; rainbow colors
        light/mono: black and white live view; why is the live view black and white; no color in the live view
        light/Warnings on the picture: change when the warnings start; turn off the red and blue areas
        light/Color under the pointer: read the color of a pixel; rgb values

        grid-lines: show the grid; turn off the grid; hide the lines; rule of thirds; golden ratio; composition lines; lines on the picture
        grid-lines/Look: change the color of the grid; thicker lines
        grid-lines/Crop: show a crop while shooting; frame for instagram; mask for 4:5; shoot for a square format; safe area
        grid-lines/Your own lines: add my own guide lines; draw a line to align something; rotate a line; is it level

        picture-overlay: lay a picture over the live view; ghost image; onion skin; overlay the layout; match last year's photo; put my design on top of the picture
        picture-overlay/A picture over the live view#2: fade the overlay; make the overlay transparent; move the overlay

        zoom/Live view: zoom in on the live view; enlarge the live view
        zoom/Photos: zoom in on a photo; see a photo at 100%
        zoom/Rotate: picture is upside down; image is sideways; rotate a photo; turn the picture; straighten the view; photo is the wrong way round
        zoom/Mirror: mirror the live view; flip the picture; selfie view

        vertical: shoot vertical; shoot in portrait orientation; turn the camera on its side
        vertical/The window: why did the filmstrip move; filmstrip jumps to the side; panels move when i open a vertical photo
        vertical/Always the same: stop the live view from rotating; turn off automatic rotation

        look: photo disappears after two seconds; stop showing each new photo large; keep the new photo on screen; how long is a new photo shown
        look/The photo you just took#2: see the photo i just took; go back to the live view; return to live view; how do i leave the photo
        look/Beside the photo#2: see the camera settings of a photo; exif; metadata; which lens was used; info about a photo
        look/Compare: compare two photos; see photos side by side
        look/Drag it out: drag a photo to another app

        set-watch: camera got bumped; something moved on the set; watch the set; keep every photo consistent; what is the reference photo; set a reference
        set-watch/Watch the set#2: what does the orange triangle mean; warning triangle on a photo; red number on a button
        set-watch/Light: flash did not fire; a light went out; light changed between photos; light stand moved
        set-watch/See it: see what changed on the set; compare my photo with the reference; what is different from the reference

        dust: find dust; dirt on the product; hair in the picture; check for spots; clean product photo; fingerprints
        group-shots: somebody blinked; everyone with open eyes; who has closed eyes in the group; find the photo where everyone looks good
        group-shots/Group shots#3: swap a face; head swap; combine faces from two photos

        voice: talk to the app; speak commands; control it with my voice; hands are dirty; use airpods; use a microphone; hands free
        voice/Shooting: list of voice commands
        voice/Stop, and quiet: stop listening; mute the app; turn off the sounds; make it quiet; turn the voice off
        voice/If it does not hear you: it does not hear me; voice control does not work; wrong microphone
        voice/If it does not hear you#2: is my voice recorded; does it send my voice to the internet; which languages does it understand; does voice control need the internet

        client/A second display: show photos on a tv; use a second monitor; external display; projector; show the client the live view
        client/Phones and tablets: share photos with the client; client sees photos on their phone; clients look at the photos on an ipad; several people look at the photos
        client/Hearts: client picks favorites; let the customer choose; likes from the client
        client/Notes: client leaves comments; notes on a photo from the client
        client/Phones and tablets#3: who can see my photos; is sharing private; stop sharing; can the client delete photos; are photos uploaded to the internet

        phone: use my phone as a remote; control the camera from my iphone; remote control from android; stand away from the computer; trigger from across the room; self portrait; shoot from a tablet; is there a mobile app
        phone/One code, one device: what is the code for; the code does not work; connect another phone
        phone/Who is in: remove a phone; disconnect a phone; who is connected
        phone/Encrypted: is the phone connection secure; can someone else control my camera; is it encrypted
        phone/On a network you do not trust: browser says not secure; use it on hotel wifi

        night: shooting at night; screen too bright in the dark; dim the screen; red screen; protect my night vision

        marks: rate a photo; give stars; flag a photo; color label; what is a pick; mark a favorite; keeper
        marks/reject: reject a photo; get rid of bad photos; delete a photo; remove a photo; does reject delete the photo; throw away a photo
        marks/clearMarks: undo a rating; get back a rejected photo; remove the stars; unreject; take back a mark
        marks/One mark, or several: go to the next photo after rating; auto advance; photo does not advance after rating
        marks/Where marks go: where are ratings saved; are my ratings in the file

        culling: choose the best photos; cull a shoot; go through photos quickly; select photos; sort out hundreds of photos; pick the winners
        culling/From photo to photo: next photo; go to the next picture
        culling/Keep one: keep the best of a burst; choose the best shot of a burst; reject the rest of the group
        culling/Compare: compare photos while culling
        culling/Faces: see faces up close; faces large
        culling/What is left: next photo without a rating; skip to the next unrated photo

        marking-buttons: buttons on the filmstrip; r and b buttons; rate by touch
        marking-buttons/Make your own: make my own button; button for five stars; change the rating buttons

        suggestions: which photo is best; what does soft mean on a photo; the mac says eyes closed; does the ai choose for me; does ai delete photos
        suggestions/It learns from you: does it learn my taste; the suggestions are bad; suggestions are wrong; train the suggestions
        suggestions/It learns from you#3: turn off the suggestions; hide the hints; does the ai run in the cloud; are my photos used for ai

        adjust: edit a photo; adjust a photo; change the colors of a photo; basic editing; fix a photo
        adjust/Exposure: make a photo brighter; make a photo lighter; brighten a dark picture; darken a photo; photo is too dark; photo is too bright
        adjust/Temp and tint: make a photo warmer; warm up a photo; photo is too orange; photo is too blue; photo has a green cast; change the color temperature of a photo
        adjust/White balance with a click: fix the white balance of a photo; use the eyedropper; gray card in a photo
        adjust/Crop: crop a photo; cut a photo to a square; trim the edges; change the aspect ratio of a photo
        adjust/Compare: see the photo before my edits; undo my edits; reset the adjustments; revert to the original; go back to how the camera made it
        adjust/The same look for more photos: copy an edit to other photos; same edit for all photos; apply the settings to the whole shoot; make all photos look the same; use a look for every new photo
        adjust/What it is, and what it is not: does editing change the original; is my raw file changed; are edits permanent; recover a blown sky
        adjust/In Lightroom Classic: do my edits go to lightroom; edits look different in lightroom

        drawing: draw on a photo; add an arrow; circle something; sketch on a photo; mark something for the retoucher; annotate
        client-preview: remove the background; change the background; swap the backdrop; cut out the product; put it on white

        shoots: how are photos organized; where are my photos saved; which folder are my photos in; where are the files on my drive; where are the raw files on my hard drive; folder structure; difference between a shoot and a set; where do the pictures go
        shoots/New shoot: start a new shoot; new job; continue an old shoot; next client
        shoots/Next set: next product; start a new set; go back to an earlier set; change the set
        shoots/From a barcode: scan a barcode; scan a qr code to name the set; scan the product code

        names: rename files; change the file name; file naming; put the date in the file name; add the client name to the file name; own numbering; what will the file be called
        names/File and folder names#4: does it overwrite files; two files with the same name

        photo-info/Copyright: set my copyright; copyright notice
        photo-info/Photographer: put my name in the photos; photographer credit; author name in the metadata
        photo-info/Caption and keywords: add keywords; add a caption; tag photos; description for each photo
        photo-info/Photographer, captions and keywords#2: where is the metadata saved; xmp files; is the info in the jpeg

        library: see all my photos; find older photos; browse photos; photos of an earlier shoot; thumbnails larger
        library/Filter: show only photos with five stars; show only the picks; hide rejected photos; show photos of one set
        library/Sort: sort the photos; oldest first; newest first; change the order

        folders: open a folder of old photos; add my existing photos; look at photos on an external drive; use my own folder
        folders/Add a folder#2: remove a folder from the list; take a folder out of the sidebar
        folders/Moving it to your other shoots: move a folder; change where a folder is stored

        search: find a photo; search for a photo; look for something in the pictures; find a photo of a dog; find pictures by what is in them
        search/date:2026.12, date>=2026.12.21: photos from last week; photos from a certain day; find photos by date
        search/camera:r5 lens:50 type:raw: photos taken with one lens; find by camera
        search/Search and filter#3: save a search; smart album

        descriptions: write captions automatically; automatic keywords; describe my photos; does it use apple intelligence

        import: copy photos from the card; import photos; use a card reader; import from an sd card; bring in photos i already took; import from a folder
        import/Only reads: does importing delete the card; does it erase the card; is my card changed
        import/Checked: how do i know the copy is good; are copies verified
        import/Interrupted: i pulled the card out during import; import stopped in the middle
        import-cull: choose photos before importing; import only some photos; look at the photos on the card; import only the good ones
        import-cull/Stars from the camera: use the rating from the camera; stars i gave on the camera

        safety: are my photos safe; can i lose photos; backup; what if the computer crashes
        safety/On the card: does it delete photos from the card; do photos stay on the card; are the raws still on the card
        safety/On a second drive: make a backup while shooting; save to two places; copy to an external drive; second copy
        safety/Cable out, or out of reach: the cable fell out; cable came loose during the shoot; lost the connection, are photos lost
        safety/What is left to you: when can i format the card; is it safe to format the card; are my ratings backed up

        export: export photos; send photos to someone; save a jpeg; deliver the photos; export for the web
        export/AirDrop, Mail, Messages: airdrop a photo; email a photo; text a photo; send photos to my phone; send by whatsapp
        export/Smaller JPEG: make smaller jpegs; resize photos; how large are exported photos; for instagram or a website; reduce the file size
        export/Full-size JPEG: export in full resolution; print a photo; best quality jpeg; convert raw to jpeg
        export/The format: is my copyright in the export; does the export have my crop; is the location in the photo

        lightroom: get photos into lightroom; set up lightroom; install the lightroom plugin
        lightroom/While you shoot: send photos to lightroom while i shoot; automatic import into lightroom; live transfer to lightroom
        lightroom/A look from the start: apply a preset in lightroom; develop preset for each photo
        lightroom/Afterward#2: lightroom cc; cloud version of lightroom; lightroom on the ipad

        copies: give the files to a retoucher; copy the raw files; hand over the originals; copy photos to a usb stick
        copies/Without copying: open a photo in photoshop; open with another program; show the file in the finder; where is the file of this photo

        automation: control the app from another app; use apple shortcuts; siri
        automation/Run a shortcut by itself: run a script when a photo arrives; automate after each shot; when a series is finished
        automation/AppleScript: write a script; example of an applescript

        shortcuts/Change the shortcuts#4: change a keyboard shortcut; use another key; remap a key; reset the shortcuts
        shortcuts: see all keyboard shortcuts; list of keys; which key does something; what is the shortcut for
        shortcuts/Keys that stay: this key can not be used; key is already taken

        command-box: what is the bar at the top; how does the command bar work; type a command; commands
        command-box/Ask a question: can i ask a question; ask the manual; is there a chat bot; search the help
        command-box/When not all of it can be done: it did only part of my command; what does leaves out mean; why did it not take the photo i typed
        pointer: use the touchscreen; gestures; use the trackpad
        pointer/Mouse, trackpad and touch#2: scroll in the other direction; scrolling is too sensitive; turn off scrolling on dials
        pointer/Swipe: swipe to the next photo

        layout/Layout: move the panels; controls on the left; filmstrip on the side; photos on the left; change the layout
        layout/Sizes: make the live view larger; resize the filmstrip; make the controls smaller; bigger picture on screen
        layout/Buttons: choose which buttons are shown; add a button for the drive mode

        appearance/Appearance: dark mode; light mode; dark theme; make the app dark; make the app black
        appearance/Around the picture: change the color around the picture; gray background around the photo
        appearance: change the colors of the app

        trouble-camera/“Isn’t Responding”: camera is not responding; app is stuck connecting; camera frozen; camera is busy when connecting
        trouble-camera/It drops out in the middle: keeps losing the connection; camera disconnects; connection drops
        trouble-camera/The battery: battery is almost empty; what if the battery dies
        trouble-camera/The live view is black: live view is black; screen is black; no picture from the camera; nothing on the screen; live view does not work

        trouble-shutter: it does not take a photo; shutter does nothing; camera will not shoot; can not take a picture
        trouble-shutter/It cannot focus: it can not focus; focus hunts; no photo because it does not focus
        trouble-shutter/The card: card is full; no card in the camera; how many photos fit on the card
        trouble-shutter/It is busy: camera says busy; wait after a burst
        trouble-shutter/The key does nothing: space bar does nothing; keys do not work; nothing happens when i press a key

        trouble-copying: photos arrive slowly; transfer is slow; photos take long to appear; speed up the transfer; make the transfer faster
        trouble-copying/Copy less: copy only the jpegs; keep the raws on the card
        trouble-copying/Make room: hard drive is full; disk is full; no space left
        trouble-copying/A photo is missing: a photo is missing; photos did not arrive; photo is not in the filmstrip; get a missing photo

        trouble-lightroom: photos do not appear in lightroom; lightroom gets nothing; lightroom does not work
        trouble-lightroom/Turned off?: plugin is disabled; plugin is turned off
        trouble-lightroom/Waiting?: lightroom is waiting

        report: report a bug; app crashed; contact support; give feedback; suggest a feature; where are the logs; activity log
        """
}
