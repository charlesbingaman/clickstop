# Clickstop manual

The same pages are in the app, under Help > Clickstop Help. There they show the keys that you have chosen; here they show the ones the app comes with.

- **First Steps**: [Your first shoot](#first-shoot), [Connect a camera](#connect), [Shoot with a Sony](#sony), [Connect over Wi-Fi](#wireless), [The shooting screen](#screen), [The free trial and Premium](#trial), [Learn at your own pace](#learn)
- **Your Kind of Work**: [Products](#products), [Food](#food), [Portraits](#portraits), [Groups and teams](#groups), [Artwork and documents](#artwork), [Import and choose](#importing)
- **Shooting**: [Dials](#dials), [Shooting modes and Auto](#modes), [File format and camera settings](#camera-settings), [White balance](#color), [Taking photos](#take), [Focus](#focus), [Brackets, stacks and intervals](#series), [Movies](#movies), [Several cameras](#cameras), [Setups](#setups)
- **Checking the Picture**: [Histogram and warnings](#light), [Grid lines and crops](#grid-lines), [A picture over the live view](#picture-overlay), [Zoom, rotate and mirror](#zoom), [Vertical shooting](#vertical), [The photo you just took](#look)
- **On Set**: [Watch the set](#set-watch), [Dust and hair](#dust), [Group shots](#group-shots), [Voice control](#voice), [Show it to the client](#client), [Control from Phone or Tablet](#phone), [Night Mode](#night)
- **Choosing Photos**: [Flags, stars and colors](#marks), [Culling](#culling), [Marking buttons](#marking-buttons), [Suggestions](#suggestions), [Exposure, white balance and crop](#adjust), [Draw on a photo](#drawing), [Client preview](#client-preview)
- **Library and Files**: [Shoots and sets](#shoots), [File and folder names](#names), [Photographer, captions and keywords](#photo-info), [The library](#library), [Add a folder](#folders), [Search and filter](#search), [Captions by the Mac](#descriptions), [Import](#import), [Choose before you import](#import-cull), [Where your photos are safe](#safety)
- **Handing Photos On**: [Export](#export), [Lightroom Classic](#lightroom), [Copy photos to a folder](#copies), [Shortcuts and AppleScript](#automation)
- **Making It Yours**: [Change the shortcuts](#shortcuts), [Type what you want](#command-box), [Mouse, trackpad and touch](#pointer), [Arrange the screen](#layout), [Colors of the app](#appearance)
- **If Something Is Wrong**: [The camera does not connect](#trouble-camera), [It does not take the photo](#trouble-shutter), [Photos arrive slowly or not at all](#trouble-copying), [Lightroom gets no photos](#trouble-lightroom), [Report a problem](#report)

## First Steps

<a id="first-shoot"></a>
### Your first shoot

From the cable to finished picks in seven steps.

1. **Connect the camera** with a USB cable and turn it on. The live view appears by itself. If it does not, see [Connect a camera](#connect).
2. **Name the shoot.** Clickstop asks for a name as soon as the camera is there. `⌘N` asks again. Every photo is filed and named from this.
3. **Set the exposure.** Point at a dial and scroll, drag it, or press its key and then the arrow keys.
4. **Focus.** Click the place in the live view that should be sharp.
5. **Take the photo** with `Space`, the round button, or the camera’s own shutter button. It is large for two seconds, and stays in the filmstrip.
6. **Look and mark.** `Tab` opens the newest photo, and `P` marks it as a pick. `Tab` goes back.
7. **Start the next set** with `N` whenever the product, dish or look changes.

When you are done, `⌘2` opens the library. `Return` starts choosing there, and `⌘E` sends the picks to AirDrop, Mail, a folder or [Lightroom Classic](#lightroom).

> Photos stay on the memory card as well. Clickstop copies them and never deletes one from the card.

<a id="connect"></a>
### Connect a camera

One USB cable, and no software or account from the camera’s maker.

Clickstop connects by itself as soon as it finds a camera, and again after the cable was out. If nothing happens, go through these:

- **Wake the camera**: Turn it on and press the shutter button halfway. On an R5 C, turn the switch to PHOTO.
- **Use a cable that carries data**: Some USB-C cables only charge. The one that came with the camera works.
- **Allow the removable volume**: When macOS asks whether Clickstop may use files on a removable volume, choose Allow. It means the card in the camera, and without it no app can control the camera. To change the answer, open **System Settings > Privacy & Security > Files & Folders** and turn on Removable Volumes under Clickstop.
- **Plug it into the Mac itself**: Leave out hubs, docks and adapters. If the Mac asks whether to allow the accessory, choose Allow.
- **Turn off Wi-Fi on the camera**: While it is on, some EOS cameras ignore the cable.
- **Check the camera’s USB setting**: On a Canon, if its Set-up menu has “Choose USB connection app”, choose “Photo Import/Remote Control”. On a Sony, USB Connection has to be [PC Remote](#sony).
- **Quit other camera apps**: Only one app at a time can control the camera: EOS Utility, Lightroom’s tethering, Capture One, Imaging Edge and Photos each hold on to it.

#### Which cameras

Clickstop has been tried with three real Canon cameras so far: the EOS R5, the R5 C and the 5DS R. Support for the others below is built from what is known about them, and nobody has tried them with Clickstop yet.

- **Tried**: EOS R5, R5 C and 5DS R.
- **Mirrorless, not tried yet**: EOS R1, R3, R5 Mark II, R6 Mark III, R6 Mark II, R6, R7, R8 Mark II, R8, R10, R50 V, R50, R100, R and RP.
- **With a mirror, not tried yet**: EOS-1D X Mark III, 1D X Mark II, 1D X, 1D Mark IV, 5DS, 5D Mark IV, 5D Mark III, 5D Mark II, 6D Mark II, 6D, 7D Mark II, 7D, 90D, 80D, 77D, 70D, 60D, 50D, 850D, 800D, 760D, 750D, 700D, 650D, 600D, 550D, 500D, 250D, 200D, 100D, 2000D, 1300D, 1200D, 1100D and 4000D.
- **EOS M, not tried yet**: EOS M6 Mark II, M50 Mark II, M50, M200, M100, M10, M6, M5, M3 and M2. They always focus before a photo, and cannot take long exposures from the Mac.
- **Older cameras, not tried yet**: EOS 40D, 450D and 1000D. They take one photo at a time, and always focus first.
- **Cannot be controlled**: The first EOS M. Its photos can still be imported from the card.

Rebel and Kiss cameras are listed by their other name. The Rebel T7i, for example, is the 800D, and the Rebel SL3 is the 250D.

With a camera that has not been tried, Clickstop says so once when it connects, and always in the panel behind the camera’s name. Take a few test photos before a real shoot.

Some cameras with a mode dial let Clickstop choose the shooting mode. After that, their dial does nothing until you quit Clickstop or unplug the camera.

[Sony cameras](#sony) are next. The A5100 has been tried: live view, settings and photos work. Other models have only been tried with a simulated camera.

#### A fast cable

Click the camera’s name in the toolbar to see how it is connected. **USB 3** copies photos several times as fast as USB 2, and the difference is often only the cable. The same panel shows the battery, the room on the card and on your drives, and whether photos are in two places.

Is a cable in the way? [Connect over Wi-Fi](#wireless) instead.

<a id="sony"></a>
### Shoot with a Sony

One setting on the camera, and what is different from a Canon.

> Sony support is new. Live view, settings and photos work on a real A5100. Bulb, series, movies and all other models have only been tried with a simulated camera.

#### Set it to PC Remote

1. On the camera, press **MENU** and open the Setup menu, the one with the toolbox.
2. Choose **USB Connection**, then **PC Remote**. On newer cameras it stands under **USB** or **Network**.
3. Unplug the cable and plug it in again. The camera changes over only then.

In its other settings, **Auto**, **Mass Storage** and **MTP**, the camera is a disk for the Mac and cannot be controlled. That is the one to use for [Import](#import).

#### Where the photos are

> Older cameras such as the A5100 and A7R II write **nothing to the memory card** while they are on PC Remote. Each photo goes to the Mac, and only there. Clickstop fetches it at once, and says so on the shooting screen.

- **Two places**: Turn on the second copy in **Settings > Files**, because there is none on the card.
- **If the cable comes out**: Photos that have arrived stay in the app until they are saved. One that was still in the camera is lost.
- **Newer cameras**: From about 2020 on they write to the card as well, and Clickstop asks them to do both.

#### What is different

- **Dials**: An older camera turns its values one step after the other, so a long way takes a moment.
- **Without focusing**: A Sony focuses with every half press. For a photo without focusing, Clickstop sets it to manual focus for a moment and back again.
- **Place to focus**: Only newer cameras can be told where to focus. On the others, set the focus area on the camera.
- **Mode, zoom and focus point**: An A5100 lets nobody change these over the cable. Set the shooting mode in its menu, zoom at the lens, and choose the focus area on the camera.
- **No live view**: An A5100 set to movies refuses to start it. Choose a photo mode on the camera, such as Auto or M.
- **RAW files**: They end in ARW, and are filed, shown, rated and handed on like Canon’s.

<a id="wireless"></a>
### Connect over Wi-Fi

Shoot without a cable, when it would be in the way.

Open **Camera > Connect over Wi-Fi** and follow its steps on the camera. The names below are those of an EOS R5.

1. Unplug the USB cable. While it is in, the camera cannot be controlled over Wi-Fi.
2. In the camera’s menu, open the wireless features. Under Wi-Fi settings, choose **Enable**.
3. Open **Wi-Fi/Bluetooth connection**, then **Remote control (EOS Utility)**, then **Add a device to connect to**.
4. Choose **Switch network** and pick the Wi-Fi that this Mac uses. Without a studio Wi-Fi, join the network whose name and password the camera shows from the Mac’s Wi-Fi menu. The Mac may then have no internet.
5. Choose OK until the camera waits for pairing. It appears in the window: click **Connect**, and choose OK on the camera when it asks.

The camera asks only the first time. Later, choose the saved connection under **Wi-Fi/Bluetooth connection**, and Clickstop connects by itself. The first time, macOS asks whether Clickstop may find devices on your network. Choose **Allow**.

#### What is different from the cable

- **Speed**: Photos take longer to arrive, and the live view is less smooth. **Settings > Files** can copy only the JPEG while the RAW stays on the card. A 5 GHz network and a short distance help most.
- **Out of reach**: Go on shooting. Photos stay on the card, and Clickstop connects again by itself and copies them when the camera is back.
- **Back to the cable**: Plug it in. If the camera is still on Wi-Fi, end that connection on the camera, and Clickstop goes on over the cable.

#### The camera does not appear

- **The wrong kind of connection**: **Connect to smartphone** is for Canon’s phone app. Clickstop needs **Remote control (EOS Utility)**.
- **Permission**: In **System Settings > Privacy & Security > Local Network**, turn Clickstop on. If it is on already, turn it off and on.
- **The network**: Guest networks often keep devices from finding each other. Type the camera’s IP address into the window, or use the camera’s own network.
- **Canon’s EOS Utility**: Quit it. Only one app at a time can control the camera.

| Action | Keys |
|---|---|
| Connect a camera over Wi-Fi | none at first |

<a id="screen"></a>
### The shooting screen

What is where, and what each part is for.

- **Live view**: The picture from the camera. Click to focus, pinch or press `Z` to magnify.
- **Dials**: Shutter speed, aperture, ISO and exposure compensation. While a photo is open, its histogram and notes stand here.
- **Buttons below the dials**: File format, white balance, drive, metering and focus. Each opens a grid of values.
- **Shutter button**: Takes the photo, or starts and stops a [series](#series).
- **Filmstrip**: The photos of this set, the newest first. An orange triangle says that [something changed on the set](#set-watch). The two buttons beside it are for [marking](#marking-buttons).

#### Few controls, or all of them

If Clickstop is new to you, it begins with what every photo needs: shutter speed, aperture, ISO, the file format, the focus, and one more for what you shoot. **All Controls** in the toolbar, or `⌥⌘A`, brings the rest, and takes it away again. Nothing that you arranged is lost.

#### The buttons on every large picture

They stand at the top right of the live view, of an open photo, and of each photo while you cull, always in this order.

- **Zoom**: Closer, and back to the whole picture. `Z` does the same.
- **Histogram**: [Light and color](#light) as numbers. `H` shows or hides it.
- **Grid lines**: `G` shows or hides them. The arrow below the button changes the [design](#grid-lines).
- **Info**: What the camera is set to, or what it wrote into a photo. `⇧I` over the live view, `I` on photos.
- **All assistants**: Everything that helps to judge the picture, with its keys. `T` opens it.

Between info and the last button are those that only this picture has: [false color and mono](#light) on the live view, drawing, adjusting and close-ups on photos.

#### The toolbar

- **Shoot and sets**: Start the next set or a new shoot. `N` opens it.
- **Shoot and Library**: `⌘1` and `⌘2` change between the two places of the app.
- **Import**: Photos that are already on a card. See [Import](#import).
- **Camera settings**: Everything the camera lets the Mac change. `X` opens it.
- **Series**: Brackets, focus stacks and intervals. `Q` opens it.
- **On Set**: The set watch, dust, groups and voice control. `⇧⌘O` opens it.
- **Client**: A second display, and a page for the client’s phone.
- **Setups**: Everything as you had it, with one key.

Choose **View > Customize Toolbar** to add, remove and arrange buttons. Drag the bars between panels to resize them, and double-click a bar to go back. Six arrangements of the panels are in [Settings > Layout](#layout).

<a id="trial"></a>
### The free trial and Premium

Everything for 14 days. After that, a free version, or one payment and no subscription.

Clickstop from the App Store begins with a free trial of 14 days. It has all of Clickstop Premium in it. When your camera is connected, click **Start Free Trial** and confirm it in the App Store’s window. It costs nothing, and it ends by itself.

#### When the trial ends

Clickstop goes on for free, with less in it. What then needs Premium has a small label that says so, or a star. Click it to read more.

- **What is free**: The live view, focus, every setting of the camera, and the shutter.
- **Your photos**: Every photo from the trial stays in the library. Stars and flags, adjusting, export and Lightroom go on working with them.
- **New photos**: They stay on the camera’s card. Clickstop shows each one for a moment and does not save it on the Mac. Without a card in the camera there is no photo.
- **What needs Premium**: Saving and importing photos, shoots and sets, series, movies, assistants on the live view, On Set, voice control, client screen, phone remote, setups and scripts.

> A shoot is never cut off. If the trial ends while a camera is connected, everything goes on until you disconnect it or quit Clickstop.

#### Get Clickstop Premium

Choose **Clickstop > Get Clickstop Premium** at any time, also during the trial. It is one payment to Apple, for good, and not a subscription. It counts on every Mac that uses your Apple Account.

- **On another Mac**: Clickstop finds the purchase by itself. If not, click **Restore Purchase** in the same window.
- **Without internet**: You need it once, to start the trial or to buy. After that Clickstop works without it.
- **Money back**: Apple decides about that, at **reportaproblem.apple.com**.

<a id="learn"></a>
### Learn at your own pace

A tour that you can start again at any time, and practice for your fingers.

- **Guided tour**: A small card walks beside your work, points at the real control, and moves on when you have done it. The first chapter takes about three minutes. Leave whenever you like: it goes on where you stopped.
- **Practice camera**: The tour can run in a second window with a simulated camera and sample photos. Your own photos, marks, settings and camera are not touched.
- **Practice the shortcuts**: Clickstop says what to do, and you press the key. Nothing happens to your photos. Keys that you miss come back sooner.
- **Tips**: Rest the pointer on any button to read what it does and which key does the same.

The tour and the practice follow the kind of work you do most, which you choose at the first start or on the first page of this window. You can change it at any time.

| Action | Keys |
|---|---|
| Clickstop Help | ⇧⌘/ |
| Guided tour | none at first |
| Practice the shortcuts | none at first |
| List of keyboard shortcuts | ? |

> All of them show **your** keys. If you change a shortcut in Settings, the manual, the tour and the practice change with it.

## Your Kind of Work

<a id="products"></a>
### Products

The same light on every item, sharp from front to back, and no dust you find out about later.

#### Before the first photo

1. Name the shoot with `⌘N`, and use a **set per product**. If the items carry barcodes, turn on [names from barcodes](#shoots) and hold the code into the live view.
2. Set the exposure by hand on **M**, and white balance on Kelvin or [from something gray](#color).
3. Turn on a grid or a crop with `G`, so that every item sits in the same place. A layout from the client can [lie over the live view](#picture-overlay).
4. Save all of it as a [setup](#setups). Tomorrow one key brings it back.

#### For each item

- **Focus**: Click the front edge, or open the focus controls with `K` and move the lens in small steps.
- **Sharp from front to back**: Set the near and the far end on the live view, and Clickstop turns the way between them into a [focus stack](#series).
- **Glass and metal**: `E` paints what is blown in red before you take the photo.
- **Next item**: `N`, type the name, Return.

#### What to leave to the Mac

- **The set watch**: Turn on [Watch the set](#set-watch). It says when the camera was bumped, a light did not fire or a prop moved.
- **Dust and hair**: [Look for dust](#dust) goes from speck to speck at 100% while the item is still on the table.

#### Keys worth learning first

| Action | Keys |
|---|---|
| Take a photo, or start and stop a series | Space |
| Change the set | N |
| Open the newest photo, and go back to the live view | Tab |
| Zoom in, and back | Z, Space |
| Focus controls | K |
| Series: bracket, stack, interval, Bulb | Q |
| Blown highlights | E |
| Grid lines | G |
| Photo and reference, back and forth | \ |

<a id="food"></a>
### Food

An overhead camera, a dish that will not wait, and light that has to stay warm without tipping over.

#### Before the dish arrives

1. **Camera above the table?** `R then L` and `R then R` rotate the live view until it is the way you stand, and it [stays like that](#vertical). The photos are not changed.
2. Set light and exposure with a stand-in plate, and take the white balance [from something gray](#color).
3. Lay the **layout or the last photo** over the live view with `O`. Scroll over the picture to fade it, and move plates until they fit.
4. Drinks, steam or a pour? Set **Drive** to continuous and hold `Space` for a burst.

#### When it is on the table

- **Focus where the fork goes**: Click that place in the live view. `Z` shows it at 5 and 10 times.
- **Warm, not orange**: The warmth is right if a white plate reads almost gray under the pointer with the [histogram](#light) on. Red is the first color to blow, so look at the red curve.
- **Work fast**: `Tab` opens the newest photo, `P` marks it, `Tab` goes back. No need to touch the mouse.
- **Hands full**: Say “Camera, shoot” with [voice control](#voice).

#### What to leave to the Mac

Pick the first photo that everyone likes. From then on, [Watch the set](#set-watch) compares each new photo with it and tells you when a glass moved or the light changed.

#### Keys worth learning first

| Action | Keys |
|---|---|
| Take a photo, or start and stop a series | Space |
| Open the newest photo, and go back to the live view | Tab |
| Rotate left | R then L, ⌘L |
| Picture over the live view | O |
| Zoom in, and back | Z, Space |
| Pick | P |
| Change the set | N |
| Blown highlights | E |
| White balance | W |

<a id="portraits"></a>
### Portraits

Stay with the person, and let the Mac look after eyes and focus.

#### Before the person sits down

1. Set **Focus mode** to Servo and **Focus area** to Face and Tracking with the buttons below the dials.
2. `Y` shows where the camera focuses.
3. Set **Drive** to continuous. Now `Space` takes one photo when you tap it, and a burst while you hold it.
4. Put the live view or the newest photo on a [second display](#client) with `⇧⌘D`, if the client is in the room.

#### While you shoot

- **Closed eyes**: In the library, Clickstop writes “Eyes closed” and “Soft” on photos, and suggests the best of a burst. It never marks one by itself.
- **Close-ups**: An open photo has its faces beside it, large. `F` shows or hides them.
- **Away from the Mac**: “Camera, shoot.” “Two stops down.” “Mark that one.” See [Voice control](#voice).
- **Mark now, choose later**: `P` and `1` to `5` work the moment a photo arrives.

#### Choosing afterward

Photos taken in one go are a group. `↓` goes from group to group, `C` puts the photos of a group side by side, and `K` keeps the one on screen and rejects the rest of its group. See [Culling](#culling).

#### Keys worth learning first

| Action | Keys |
|---|---|
| Take a photo, or start and stop a series | Space |
| Open the newest photo, and go back to the live view | Tab |
| Pick | P |
| Reject | X |
| Compare side by side | C |
| Keep this one, reject the rest of its group | K |
| Close-ups of faces | F |
| Second display for the client | ⇧⌘D |
| Voice control | ⇧⌘V |

<a id="groups"></a>
### Groups and teams

Know that everyone has a good photo before anyone leaves.

#### Before the group stands

1. Take a test photo and check the edges with `Z`. The outer faces need as much depth of field as the middle: close the aperture and look with `/`.
2. Set **Drive** to continuous, and hold `Space` for short bursts.
3. Open **On Set** with `⇧⌘O` and turn on [Follow everyone in group shots](#group-shots).

#### While they stand

An orange triangle in the filmstrip means that there is no photo yet in which everyone looks good. `⇧⌘O` says more. Go on until the triangle is gone.

#### Choosing afterward

- **Faces beside each other**: **Compare Faces of the Group** shows everyone in every photo, with the best of each person outlined.
- **Side by side**: `C` puts the photos of a group next to each other, with one zoom for all.
- **Keep one**: `K` keeps the photo on screen and rejects the rest of its group. `⌘Z` takes it back.

#### Keys worth learning first

| Action | Keys |
|---|---|
| Take a photo, or start and stop a series | Space |
| Open the newest photo, and go back to the live view | Tab |
| On Set: what is watched, and the microphone | ⇧⌘O |
| Focus points | Y |
| Compare side by side | C |
| Keep this one, reject the rest of its group | K |
| Next group | ↓ |

<a id="artwork"></a>
### Artwork and documents

Square to the camera, even light, and neutral color.

#### Square to the camera

1. `L` places your own lines on the live view. Drag one to each edge of the work, and scroll over the picture to rotate the chosen line a little.
2. Move the camera until edges and lines agree. `Z` shows the corners large.
3. Lines stay with the set of grid lines, so the next work of the same size is ready at once.

#### Light and color

- **Even light**: With the histogram on, move the pointer over the four corners and compare the numbers. They should be the same.
- **Neutral color**: Take the [white balance](#color) from a gray card in the live view, then leave it alone.
- **Gray around the picture**: Settings > Appearance puts middle gray around the live view, so that your eye is not misled.

#### Many works in a row

- **Names from the label**: Turn on [names from barcodes](#shoots), hold the label into the live view, and the next photos carry its name.
- **Nothing moves**: `⇧Space` takes the photo without focusing again. `U` turns focusing off for all of them.

#### Keys worth learning first

| Action | Keys |
|---|---|
| Take a photo, or start and stop a series | Space |
| Change the set | N |
| Your own lines | L |
| Grid lines | G |
| Zoom in, and back | Z, Space |
| Focus controls | K |
| Histogram, and the color under the pointer | H |
| Take a photo without focusing | ⇧Space |

<a id="importing"></a>
### Import and choose

From a full card to named shoots with a few good photos.

#### Bring them in

1. Put the card into a reader, or connect the camera, and press `⇧⌘I`.
2. Clickstop has already split the card into shoots by day and by breaks in time. `N` names one, `D` makes one of the whole day.
3. `⌘Return` copies them. Each copy is read back and compared before it counts.

You do not have to wait: `C` starts choosing while the rest arrives. Or press `V` to choose on the card first, and copy only what you keep.

#### Choose

1. `Return` opens the first photo large.
2. `P` and `X` mark it, and `→` goes on.
3. In a burst, `K` keeps this one and rejects the others.
4. `N` jumps to what is still open.

> Turn on **Settings > Marking > Auto-advance on rating** if one mark per photo is enough. Then the next photo comes by itself.

#### Hand them on

`⌘E` sends the picks to AirDrop, Mail, a folder or [Lightroom Classic](#lightroom). See [Export](#export).

#### Keys worth learning first

| Action | Keys |
|---|---|
| Import photos | ⇧⌘I |
| Cull the photos of a shoot, and back | V |
| Import, also while typing a name | ⌘Return |
| Cull, or open the photo large | Return, Space |
| Next photo | → |
| Pick | P |
| Reject | X |
| Keep this one, reject the rest of its group | K |
| Next unrated photo | N |
| Find photos | ⌘F |

## Shooting

<a id="dials"></a>
### Dials

Shutter speed, aperture, ISO and compensation turn like the ring of a lens.

There are five ways to change a value, and they all do the same:

- **Scroll**: Point at a dial and scroll. No click is needed.
- **Drag**: Pull the ring sideways with the mouse or a finger.
- **Click a value**: The ring turns to it.
- **Keys**: `S`, `A`, `I` and `C` choose a dial. `→` and `←` turn it.
- **Type**: Double-click the dial, or press `Return`, then type the value: 250, 2.8 or 400.

The ring turns and the blue dot stays. The dot marks where to read.

#### Your own dials and buttons

`⇧X`, or the round button beside the shutter button, opens the choice. So does a right click on any dial or button.

- **On and off**: A check mark shows a dial or a button. Fewer dials are larger.
- **Order**: Drag a line up or down.
- **Reset**: Brings back shutter speed, aperture, ISO and compensation, and the six buttons the app comes with.

The same choice is in **Settings > Layout**, and a [setup](#setups) keeps it with everything else.

#### Dials that come by themselves

**Compensation** is there whenever the camera chooses a value, also when you have switched it off: on P, Tv, Av and Fv, and on M with the ISO on Auto. On M with a fixed ISO it has no effect, so it turns gray and says so. The **color temperature** comes while the white balance is on Kelvin.

| Action | Keys |
|---|---|
| Choose the shutter speed | S |
| Choose the aperture | A |
| Choose the ISO | I |
| Choose the exposure compensation | C |
| Choose the color temperature | none at first |
| Raise the chosen value | →, ↑ |
| Lower the chosen value | ←, ↓ |
| Type the chosen value | Return |
| Choose the dials and buttons | ⇧X |

> If a dial changes when you only wanted to scroll past, turn scrolling off or slow it down in [Settings > Shortcuts](#pointer).

<a id="modes"></a>
### Shooting modes and Auto

Who decides about the exposure: you, the camera, or both.

The modes stand in the middle of the toolbar. `1` to `9` choose them in that order. On a camera with a real mode dial, such as the EOS 5DS R, the dial on the camera decides, and Clickstop shows which one is on.

- **M**: You set all three. The best choice for flash and for sets that have to match.
- **Av and Tv**: You set the aperture or the shutter speed, and the camera the rest. Its dial has a blue **Auto** and turns by itself. You can’t turn it, but compensation, ISO and light move it.
- **Fv**: Each value by itself is yours or the camera’s. The most flexible mode, and all of it is in reach here.

#### What the camera chooses

A dial on Auto shows what the camera would take now. After a change, Clickstop wakes the camera’s meter with a short half press, without focusing or taking a photo. If only the light has changed, point at the dial to measure again.

- **At the end**: **Widest**, **slowest** or another such word says that the camera can go no further with this value.
- **May be too dark or too bright**: Everything on Auto is at its end. Change a value you have set yourself, or the light.
- **Last 800**: Some cameras do not say which ISO they will choose. The dial then shows the ISO of the last photo.

#### Fv in practice

1. Everything begins on Auto. The dials show what the camera would take right now.
2. **Turn a dial to lock its value.** The other values go on following the light.
3. **Give it back.** `Delete`, or a click on Auto, lets the camera choose the value again. `⌥Delete` gives back all of them.
4. Exposure compensation is always there on Fv. It makes the camera’s own choices brighter or darker.

Example for food by a window: lock f/4 and 1/200, leave ISO on Auto, and correct the look with compensation as clouds pass.

<a id="camera-settings"></a>
### File format and camera settings

RAW, cRAW, JPEG and its size, and everything else the camera lets the Mac change.

#### The buttons below the dials

Click a button to open its values as a grid, or press its key. The arrow keys move in the grid, and `Return` closes it.

- **File format**: RAW, cRAW or none, and beside it the size of the JPEG. In the open grid, Up and Down change the RAW, Left and Right the JPEG.
- **White balance**: Presets, Kelvin, or [from something gray](#color).
- **Drive**: One photo at a time, continuous, or the camera’s own timer. With continuous, holding `Space` takes a burst.
- **Metering**: What the camera looks at when it chooses the exposure.
- **Focus mode and area**: One Shot holds the focus. Servo follows. Face and Tracking finds people by itself.

`X` opens the list with everything, also picture style, aspect ratio and shutter type. What is dimmed there cannot be changed now, often because of the shooting mode.

#### RAW and JPEG are one photo

If the camera takes both, both files are kept. You see one photo, the RAW, and a mark counts for both. To save time on a slow cable, **Settings > Files** can leave the RAWs on the card while you shoot. [Import](#import) brings them in later under the same names.

#### Give them keys

These have no key at first, apart from white balance and drive. Set the ones you need in [Settings > Shortcuts](#shortcuts).

| Action | Keys |
|---|---|
| RAW, JPEG and size | none at first |
| White balance | W |
| Drive | D |
| Metering | none at first |
| Focus mode | none at first |
| Focus area | none at first |
| Picture style | none at first |
| Aspect ratio | none at first |
| Shutter type | none at first |
| All camera settings | X |

<a id="color"></a>
### White balance

Neutral color from one click on something gray.

1. Open the white balance with `W` and choose **From something gray**.
2. Click a gray card, or anything gray or white, in the live view. A white that is blown does not work.
3. The white balance goes to Kelvin with the color temperature that makes this spot neutral, and a dial for it appears.

From then on, turn the Kelvin dial to make the picture warmer or cooler on purpose.

> A camera changes only the color temperature this way, not the tint between green and magenta. With LED or fluorescent light, correct the rest in the RAW.

| Action | Keys |
|---|---|
| White balance | W |
| White balance from something gray in the live view | none at first |
| Choose the color temperature | none at first |

<a id="take"></a>
### Taking photos

One key, one button, or the camera in your hand.

- **`Space`**: Focuses and takes the photo.
- **`⇧Space`**: Takes it at once and leaves the focus where it is.
- **The round button**: The same with the mouse or a finger. During a series it stops the series.
- **The camera’s own button**: Works as always. The photo arrives just the same.

#### Bursts

Set **Drive** to continuous. A short press takes one photo, and holding `Space` or the round button goes on until you let go.

#### If you focus by hand

`U` turns focusing before each photo off and on. Turn it off for anything on a tripod that does not move: it is faster, and the focus cannot jump. If the camera finds nothing to focus on, Clickstop offers to take the photo without focusing.

#### What happens to the photo

It stays on the card, is copied to the shoot’s folder, gets its name, and appears in the filmstrip. If you have [a second drive](#safety), it goes there a moment later. If the cable comes out, photos taken with the camera’s own button are collected when it is back.

| Action | Keys |
|---|---|
| Take a photo, or start and stop a series | Space |
| Take a photo without focusing | ⇧Space |
| Focus before each shot | U |

<a id="focus"></a>
### Focus

Click where it should be sharp, or move the lens in steps finer than a finger can.

#### Click

Click the place in the live view. The frame is white while the camera focuses, green when it is sharp, and a broken line if it found nothing to hold on to.

#### In steps

`K` opens the focus bar below the picture.

1. Choose **small, medium or large** steps.
2. Drag the ring, scroll over the picture, or press `,` and `.`. `⇧,` and `⇧.` take large steps.
3. The picture is magnified by itself while the lens moves, and goes back a moment later. The switch for that is in the bar.

> The switch on the lens has to stand on **AF**, or the camera cannot move it.

#### See what is sharp

- **Magnify**: `Z` shows 5 times, then 10 times. Drag to look around.
- **Peaking**: `P` draws a colored line along sharp edges. Color and strength are in the grid line inspector, `⌥⌘I`.
- **Focus points**: `Y` shows where the camera focuses, as in its own viewfinder.
- **Depth of field**: `/` closes the lens to the aperture of the photo, so that you see how much is sharp.

| Action | Keys |
|---|---|
| Focus controls | K |
| Focus nearer | , |
| Focus farther | . |
| Focus nearer in large steps | ⇧, |
| Focus farther in large steps | ⇧. |
| Focus peaking | P |
| Depth of field preview | / |
| Zoom in, and back | Z, Space |

<a id="series"></a>
### Brackets, stacks and intervals

One press, many photos, and the camera as it was before when they are done.

`Q` opens the panel. What you choose stands on the shutter button until you choose **Reset to One Photo**.

- **Bracket**: 3 to 19 photos with different shutter speeds, apertures or ISO values. **Automatic** takes the shutter speed on M and the compensation where the camera sets the exposure.
- **Focus stack**: Photos from near to far, for a product that has to be sharp all the way.
- **Bulb**: Exposures as long as you like. Clickstop sets the camera to B and back. A camera with B on a mode dial needs the dial there first.
- **Repeat**: A timelapse, or any of these again: every few seconds or minutes, a number of times or until you stop it.
- **Schedule**: Starts and ends by the clock, also on chosen days of the week. Leave the Mac open and on power.

`Space` starts the series, and `Space` or `Esc` stops it. The Mac stays awake while it runs. The panel says beforehand how long it takes and whether it fits on the card.

#### A focus stack, step by step

1. Set the exposure on M, and put the camera on a tripod.
2. `K` opens the focus bar. Choose small steps for close work.
3. Move the lens until the **nearest** part is sharp, and click **Set Stack Start**.
4. Move it until the **farthest** part is sharp, and click **Set End**. The lens goes back to the start by itself.
5. `Space` takes the stack.

Turn on **Each stack in its own folder** if a stacking program picks them up from there. Clickstop previews the result, but the final picture is made there.

#### Is anything missing?

Open a photo of the series and press `⇧M`. Clickstop lays the photos on each other and shows the sharp picture of a stack, or the light and dark parts of a bracket, at 2,560 pixels. It works for any photos: choose them in the library, or put them side by side.

- **Gaps in focus**: The card beside the picture says whether it gets soft between two photos, and about how many it takes.
- **Lost light**: It says how much is white, or black, in every photo of a bracket.
- **Where**: The map shows which photo is sharp where, or where light is lost.
- **For the client**: **Save JPEG** puts a copy into the folder Client Previews. Your photos stay as they are.

Flags, stars and colors go to all photos of the series while the preview is open.

> If the last photo is not sharp at the far end, take a few photos more in the panel. Lenses do not return to exactly the same place.

<a id="movies"></a>
### Movies

Recorded on the card, and copied to the Mac afterward.

Choose **Camera > Record Movie**. Clickstop copies the movie when it has ended. Photos go first, so you can go on shooting. A movie of over 4 GB cannot be sent whole over the cable: it stays on the card, and a card reader brings it in. **Copy Movies to This Mac** in the same menu turns the copying off.

**Camera > Record Live View** makes a small movie of what the live view shows, for a client or for behind the scenes. It works while you take photos.

| Action | Keys |
|---|---|
| Record a movie | none at first |
| Record the live view | none at first |

<a id="cameras"></a>
### Several cameras

One from the front, one from above, all into the same shoot.

Connect a second camera by USB. It joins the first one, and photos of both go into the shoot.

- **Change the picture**: `⌥⌘C` shows the next camera. Live view and dials are for the one on screen.
- **All at once**: Turn on **Take photos with all cameras** in the camera panel of the toolbar. One press fires them all, a moment apart.
- **Tell them apart**: Add the camera to the [file names](#names).

Series, bursts and the Record Movie command use the camera on screen. Movies you start on another camera itself are copied too.

If a cable comes out, that camera’s waiting photos are copied as soon as it is back.

| Action | Keys |
|---|---|
| Show the next camera | ⌥⌘C |
| Take photos with all cameras | none at first |

<a id="setups"></a>
### Setups

Bring back a whole way of working with one key.

Set the camera and the screen as you like them. Then choose **Setups > Save Current Setup** in the toolbar and give it a name. `⌥1` to `⌥9` bring back the first nine.

A setup keeps five things, and you can leave out any of them in **Settings > Setups**:

- **Camera settings**: Exposure, file format, white balance, drive and focus.
- **Grid lines and assistants**: What lies over the picture, the crop and the warnings.
- **Layout and dials**: Where the panels stand, and which dials there are.
- **Series**: What one press does.
- **Files and photo info**: Names, RAW folders, Lightroom, captions and keywords.

Their order in Settings decides which key each has. **Update to Current** saves a setup anew with how everything is now.

| Action | Keys |
|---|---|
| Save the current setup | none at first |
| Setup 1 | ⌥1 |
| Setup 2 | ⌥2 |
| Setup 3 | ⌥3 |
| Setup 4 | ⌥4 |
| Setup 5 | ⌥5 |
| Setup 6 | ⌥6 |
| Setup 7 | ⌥7 |
| Setup 8 | ⌥8 |
| Setup 9 | ⌥9 |

## Checking the Picture

<a id="light"></a>
### Histogram and warnings

See light and color as numbers, before the photo and after.

`H` shows the histogram, over the live view and beside a photo you have taken. The second button at the top right of the picture does the same. Over the live view it is small. Click it for all numbers, or drag it to another corner.

#### Five views

`⇧H`, a swipe or scrolling over the chart goes to the next one.

- **Histogram**: How much of the picture is dark, middle or bright: all colors together, brightness, or each color. The scale is in stops from middle gray.
- **Waveform**: How bright it is at each place from left to right. A flat line on the background means that it is lit evenly.
- **RGB Parade**: The same for each color. On something gray, all three reach the same height.
- **Vectorscope**: Hue and saturation. Skin of every tone lies near the line, whatever its brightness.
- **Zones**: How much is in each of eleven steps from black to white. Click a zone to mark it in the picture.

#### Measuring points

Control-click a place in the picture and choose **Add Measuring Point**. Up to four stay in place, from the live view to the photos, and show the difference between them in stops. That is how you set the background exactly one stop above the product, or see tomorrow whether the light is the same.

#### Warnings on the picture

- **`E`**: Paints red what is so bright that its detail is lost.
- **`J`**: Paints blue what is so dark that its detail is lost.
- **`F`**: Gives each brightness a color of its own. Even light on a background shows as one color.
- **`M`**: Shows the live view in black and white, to judge light without color. The photos stay in color.

Drag the two lines in a photo’s histogram to change where the warnings start, or set them in **Settings > Marking**.

#### Color under the pointer

While the histogram is on, point at anything in the picture to read its color. Three equal numbers are a neutral gray.

> For a RAW, Clickstop measures the JPEG inside it, and says so. The RAW usually holds more in the highlights than the picture shows. The live view shows the light that is there now, so it knows nothing of your flash.

| Action | Keys |
|---|---|
| Histogram, and the color under the pointer | H |
| Next histogram view: waveform, parade, vectorscope, zones | ⇧H |
| Blown highlights | E |
| Blocked shadows | J |
| False color | F |
| Mono, in black and white | M |
| All assistants | T |

<a id="grid-lines"></a>
### Grid lines and crops

Thirds, spirals, safe areas, a crop, or lines of your own.

`G` turns the lines on and off, as does the third button at the top right of the picture. The **arrow below that button** opens the designs: click one to change, or Shift-click to show several at once. `⇧G` goes to the next design.

#### Make them yours

`⌥⌘I` opens the grid line inspector while you shoot.

- **Look**: Color, thickness, opacity and dashes for each design.
- **Sets**: Keep one set for the catalog, one for stories and one for food, and change between them.
- **Crop**: Any shape, such as 4:5 or 16:9. Outside it the picture gets darker. The photo itself is not cut.

#### Your own lines

`L` lets you place lines. Drag a line to move it. Scroll over the picture, or hold Shift and press the arrow keys, to rotate it by a tenth of a degree. `Delete` removes it, and `Return` ends.

#### On photos too

The same lines and crop can lie on a photo you have taken, with the same key.

| Action | Keys |
|---|---|
| Grid lines | G |
| Next grid design | ⇧G |
| Your own lines | L |
| Inspector | ⌥⌘I |
| Mirror | V |

<a id="picture-overlay"></a>
### A picture over the live view

Match a layout, an earlier photo or last year’s catalog.

`O` lays a picture over the live view.

- **The last photo**: That is what you see at first: move the next item to where the last one stood.
- **A layout**: Drop a file on the live view, or choose one in the inspector, `⌥⌘I`. Transparent places in a PNG stay clear.
- **Any photo of the shoot**: Open it and choose **Photo > Lay Over Live View**.

Scroll over the live view to fade it. In the inspector you can move, scale, rotate and flip it, and choose how it mixes: **Difference** turns black where the two agree.

| Action | Keys |
|---|---|
| Picture over the live view | O |
| Lay the photo over the live view | none at first |

<a id="zoom"></a>
### Zoom, rotate and mirror

Look closely, or look the right way round.

- **Live view**: `Z` magnifies 5 times, and again 10 times. Or pinch where you want to look. Drag to move.
- **Photos**: Click a photo to see it at 100% at that place, or press `Z`. The zoom stays on the same spot from photo to photo.
- **Rotate**: Hold the camera vertically and the live view is upright by itself. `R then L` or `R then R` rotates it by hand. With a photo open they rotate that photo. More in [Vertical shooting](#vertical).
- **Mirror**: `V` mirrors the live view, for someone who sees themselves in it.

Rotating and mirroring are only for your eyes. Files are never changed, so copies and the client’s page show the photo as it was taken.

| Action | Keys |
|---|---|
| Zoom in, and back | Z, Space |
| Rotate left | R then L, ⌘L |
| Rotate right | R then R, ⌘R |
| Mirror | V |

<a id="vertical"></a>
### Vertical shooting

Turn the camera, and the live view and the window turn with it.

Hold the camera vertically and the live view is upright a moment later. The filmstrip moves to the side opposite the controls, so the picture has the whole height of the window. Turn the camera back and everything is as before.

Focus points, grid lines, crop, histogram and the client’s display turn with it. A click still focuses where you click.

#### When the camera is not enough

- **By hand**: `R then L` and `R then R` rotate the live view. That wins until you hold the camera another way.
- **Over a table**: Looking straight down there is no up, so the picture stays as it was. Rotate it by hand once, and it is the same the next time.
- **Always the same**: `R then A` stops the live view from turning with the camera, and starts it again. **Rotated** in the assistants, `T`, has the same choice.

A camera that does not say how it is held turns the live view with the first vertical photo that arrives.

#### The window

In **Settings > Layout** you choose whether the photos move aside for a vertical picture. The two layouts with a panel at each side are there too, if you like them all the time.

While a photo is open, the window follows that photo and not the camera, also in the library and on a card. If you run through many photos, it waits until you stop.

| Action | Keys |
|---|---|
| Rotate left | R then L, ⌘L |
| Rotate right | R then R, ⌘R |
| Rotate the live view with the camera | R then A |

<a id="look"></a>
### The photo you just took

Check it at full size without leaving the set.

Each new photo is large for two seconds, and then the live view is back. `Tab` or a click keeps it open, and any other key ends it. This is only so while the camera is set to single shots. In every other drive mode, during series and movies, and while you focus or line something up, the live view stays. The switch for it is in **Settings > Layout**.

`Tab` opens the newest photo and goes back to the live view. Or click any photo in the filmstrip. `→` and `←` go through the set.

#### Beside the photo

It is the page that you know from [culling](#culling), with the same buttons and keys. [Adjust](#adjust), the histogram, the info and close-ups take the place of the dials for as long as a photo is open, in this order, and nothing lies over the picture. The cross closes them. `V`, `H` or `I` brings them back, as do the buttons beside the photo.

**Info** is what the camera wrote: exposure, mode, metering, flash, white balance, lens and serial numbers. Over the live view, `⇧I` shows what the camera is set to now, with the exposure in large type, its battery, the room on the card, and the name of the next photo.

#### What you can do with it

- **Mark it**: `P`, `X` and `1` to `5` work at once. See [Flags, stars and colors](#marks).
- **Compare**: Command-click photos in the filmstrip, or press `C`, to see them side by side.
- **Check the focus**: `Y` shows where the camera focused.
- **Drag it out**: Drag a photo from the filmstrip into Mail, Messages or the Finder. That makes a copy.

The arrow at the top left leads back to the live view, as `Tab` and `Esc` do. If a new photo arrives while you look at one, yours stays on screen.

| Action | Keys |
|---|---|
| Open the newest photo, and go back to the live view | Tab |
| Open the newest photo | ⌘↓ |
| Back to the live view | ⌘↑ |
| Info: what the camera is set to, or wrote into the photo | I, ⇧I |
| First photo | Home |
| Last photo | End |

## On Set

<a id="set-watch"></a>
### Watch the set

Find out about a bumped camera or a dead flash after one photo, not after fifty.

Turn it on in **On Set**, `⇧⌘O`. Then take a photo that everyone agrees on and mark it with `P`. It becomes the reference of this set, and each new photo is compared with it.

When something is different, the photo gets an orange triangle in the filmstrip, with a few words in place of its name, and the On Set button a red number:

- **Camera**: “Camera moved 2% of the frame to the left”, with how far it turned or came closer.
- **Light**: “Left side is 1.2 stops darker. A light may not have fired.”
- **Color**: Warmer or cooler, greener or more magenta.
- **Props**: What moved, came or went. People are left out.

#### See it

Click the On Set button. Under **Newest Photo** it says what was found, and **Open Photo** or **Show Where** leads there. Beside the open photo, the same stands at the foot of the column. `\` goes back and forth between the photo and its reference, so that you see at once what moved. If the change was on purpose, click **Use as Reference**, and the next photos are compared with the new one.

In On Set you choose how you are told, silent, with a sound, or aloud, how small a change is mentioned, and which photo is the reference.

| Action | Keys |
|---|---|
| On Set: what is watched, and the microphone | ⇧⌘O |
| Watch the set | none at first |
| Use the photo as reference | none at first |
| Photo and reference, back and forth | \ |

<a id="dust"></a>
### Dust and hair

Clean it on the table, not in Photoshop.

`⌥⌘L` looks for dust in the newest photo, or in the one that is open. Turn on **Look for dust and hair in new photos** in On Set to have each new photo checked.

1. **On Set**, `⇧⌘O`, says how many places there are. The photo also gets an orange triangle in the filmstrip if a place is new since your clean photo.
2. **Go Through Them** shows the first place at 100%, with a ring around it.
3. `→` goes to the next, `←` to the one before, and `Esc` ends. The buttons for it are in the column beside the photo.
4. **Ignore This Spot**, or `Delete`, takes a place off the list for this set, if it belongs there.

It finds specks, hairs and lint, a label that is not straight, and a lens that may be smudged. It does **not** find fingerprints, or a hair that lies dead straight.

> On enamel, stone or wood, everything looks like dust. Pick one clean photo, and from then on only what is new is shown.

| Action | Keys |
|---|---|
| Look for dust and hair now | ⌥⌘L |

<a id="group-shots"></a>
### Group shots

Who still needs a good photo?

Turn on **Follow everyone in group shots** in On Set, `⇧⌘O`. Clickstop follows each face through the photos of a group. As long as there is none in which everyone looks good, with open eyes and toward the camera, the best one so far has an orange triangle, and On Set says how many people are missing.

**Compare Faces of the Group** opens a table with everyone in every photo. The best of each person has an outline, and faces with closed eyes are dimmed. Click a face to open its photo.

It helps to choose two or three photos to put together later. Clickstop does not put them together itself.

> It has been tried with made-up faces and not yet on many real groups. Treat it as a second pair of eyes.

<a id="voice"></a>
### Voice control

For when your hands are full of plates.

`⇧⌘V` turns it on and off. While it is on, the On Set button shows a microphone with bars that move with the sound, and below the name of the shoot stands what was heard and done. Begin with “Camera”, so that talk on the set does not set anything off.

Talk as you would to an assistant, and say as much at once as you like: “Camera, f2.8, ISO 400, one hundredth of a second, and take a photo.” Clickstop does it in the order in which you said it, and takes the photo once the camera has the new values. If a part cannot be done, such as a shutter speed that the camera chooses itself in Av, it says which and why, and does the rest.

- **Shooting**: “Take a photo.” “Take three photos.” “Focus.” “Start recording.” “Next set.” “Next set called blue cups.”
- **Light**: “Two stops down.” “A bit brighter.” “It’s too dark.” “Open up a third of a stop.” “Wide open.” “Raise the ISO to 800.” “Faster shutter.” “Half a second.” “ISO auto.” “Aperture priority.”
- **Color**: “5600 kelvin.” “A bit warmer.” “White balance daylight.”
- **Marks**: “Mark that one.” “Reject.” “Four stars.” “Red.” “Clear marks.” “Undo.”
- **Photos**: “Next photo.” “Previous photo.” “Latest.” “Zoom.” “Compare.” “Live view.”
- **Set**: “Use as reference.” “Check for dust.”
- **End**: “Stop.” “Be quiet.” “Stop listening.”

For five seconds after a command, the next one needs no name. “Undo that” takes back the last sentence that changed the camera, or the last mark.

#### Stop, and quiet

“Stop” or `Esc` ends what Clickstop is saying or doing, also a series. “Be quiet” turns its sounds and its voice off from then on. `⇧⌘V` turns the microphone off at once. In On Set you can choose another name to listen for, go without a name, and choose whether it answers with a sound, a voice, or not at all. It answers once for each sentence, and does not listen to its own voice.

#### If it does not hear you

On Set shows how loud the microphone is, what was heard last, and lets you choose another microphone. Below the name of the shoot it says what is wrong: no permission, a microphone that is muted or unplugged, or sound without words. Wireless headphones take a second to turn their microphone on, and play music in call quality meanwhile.

It needs macOS 26, understands English, and asks once for the microphone. Sound is worked out on this Mac and not kept.

| Action | Keys |
|---|---|
| Voice control | ⇧⌘V |

<a id="client"></a>
### Show it to the client

On a second display, or on the phone in their hand.

Open the **Client** button in the toolbar.

#### A second display

`⇧⌘D` opens a window without any controls. If a second display is connected, it fills that one. Choose whether it shows the newest photo or the live view, and whether the file name, the crop and the grid lines are on it.

#### Phones and tablets

Turn on **Share on this network**. Clickstop shows a code: point the phone’s camera at it, and the photos of this shoot open in the browser. No app is needed.

- **Hearts**: A heart on the phone can become a pick, five stars or a purple label here.
- **Notes**: Notes stand under the photo in Clickstop, at the place that was tapped.

If a device cannot scan the code, open the address beside it in the browser and enter the number.

The page is open only while sharing is on, and only for someone with the code, which is new each time. The panel lists who is in: **Remove** takes someone out and makes a new code for the next one. Everything the page shows and sends is encrypted, nothing goes to the internet, and the page cannot change or delete a photo.

| Action | Keys |
|---|---|
| Second display for the client | ⇧⌘D |
| Share with the client | none at first |

<a id="phone"></a>
### Control from Phone or Tablet

Stand beside the subject and shoot from any phone or tablet.

**Camera > Control from Phone or Tablet** opens a small window. Turn the switch on and point the device’s camera at the code: the controls open in its browser. No app is needed, only the same network as this Mac. The camera stays connected to the Mac, by cable or over [Wi-Fi](#wireless). Any iPhone, iPad, or Android phone or tablet with a browser from 2021 or later will do, and so will another computer.

If a device cannot scan the code, open the address beside it in the browser and enter the six digits.

- **Live view**: Tap the picture to focus there. The frame turns green when it is sharp.
- **Dials**: Choose shutter, aperture, ISO or compensation, then drag the dial. A tablet shows all four at once. **Auto** gives a value back to the camera.
- **Shutter**: One photo, or the series that is set up on the Mac. **Timer** waits 2, 5 or 10 seconds, so that you can step into the picture.
- **More**: White balance, file format, drive and the other settings, a movie, or a photo without focusing.
- **Photos**: Tap a small picture to see the last photos large, give stars, pick or reject. The marks are the same as on the Mac.

Photos are copied to this Mac and filed as always. The Mac stays awake while the switch is on and a camera is connected.

#### Who can use it

- **One code, one device**: A code is used up as soon as it has let a device in. A photo of your screen or a forwarded link opens nothing afterwards. **Connect Another Device** makes the next code.
- **Who is in**: The window lists every device. **Remove** takes one out at once. Turning the switch off takes everyone out.
- **Wrong numbers**: After ten wrong numbers only scanning works, until you make a new code.
- **Encrypted**: Others on the network cannot read the live view, the photos or the commands, and cannot send any of their own.

From a phone nobody can delete a photo or change a file, and the client’s page has its own code that never reaches the camera.

#### On a network you do not trust

The browser still says “Not Secure” beside the address, because it knows only the certificates of websites. What that leaves open: someone who controls the network itself could replace the page while a device opens it. In a hotel or at a trade show, turn on **Personal Hotspot** on the phone and join it with the Mac, and nobody else is on the network.

| Action | Keys |
|---|---|
| Control from Phone or Tablet | none at first |

<a id="night"></a>
### Night Mode

A display that does not blind you or light the set.

`⌥⌘N` darkens and reddens the whole display, for stars, fireworks or a dark set. Choose how dark and how red in the panel of its button, which waits in **View > Customize Toolbar**.

The colors on screen are wrong while it is on, so do not judge photos by them. The Mac’s own colors come back when you turn it off or quit.

| Action | Keys |
|---|---|
| Night Mode | ⌥⌘N |

## Choosing Photos

<a id="marks"></a>
### Flags, stars and colors

Say what you think of a photo with one key, anywhere in the app.

- **`P`**: Pick. This one is good.
- **`X`**: Reject. It stays on the Mac, gets dimmed and is left out later. **Nothing is ever deleted.**
- **`1` to `5`**: Stars. `0` takes them away.
- **`6` to `9`**: Red, yellow, green and blue label.
- **`U`**: Clears flag, stars and color. To take one mark away, press its key again.

These work on an open photo, on chosen photos in the library, and on photos that are still on a card. `⌘Z` takes back every mark, one after the other.

#### One mark, or several

A photo stays on screen when you mark it, so that it can get stars and a color. If one mark is enough for you, turn on **Settings > Marking > Auto-advance on rating**.

#### Where marks go

Marks are kept beside the photos and not in them. They go along to [Lightroom Classic](#lightroom) and into [copies](#copies).

| Action | Keys |
|---|---|
| Pick | P |
| Reject | X |
| Clear all marks | U |
| No stars | 0 |
| 1 star | 1 |
| 2 stars | 2 |
| 3 stars | 3 |
| 4 stars | 4 |
| 5 stars | 5 |
| Red label | 6 |
| Yellow label | 7 |
| Green label | 8 |
| Blue label | 9 |
| Purple label | none at first |

<a id="culling"></a>
### Culling

Hundreds of photos to a few good ones, without waiting for a single one.

Choose a shoot in the library and press `Return`. The next photos are opened before you reach them, so each appears at full size at once.

- **From photo to photo**: `→` and `←`, or swipe. `Home` and `End` go to the ends.
- **From group to group**: Photos taken in one go are a group. `↓` and `↑` jump over the rest of it.
- **Keep one**: `K` keeps this photo and rejects the others of its group.
- **Compare**: `C` puts up to four photos of the group side by side with one shared zoom. `Tab` goes around, and marks go to the chosen one.
- **Check the focus**: `Z` zooms to 100% where the camera focused, and stays there from photo to photo.
- **Faces**: `F`, or the button beside the photo, shows the faces large.
- **What is left**: `N` goes to the next photo without a mark.

`Esc`, or the arrow at the top left, goes back to all photos.

This is the same page as for a photo that you open beside the live view, with the same buttons and keys. Drag the bars beside the filmstrip and the column to resize them. For a vertical photo the filmstrip moves to the side, and if you run through many photos, it waits until you stop.

#### A good order of work

1. **First pass, fast.** Only `K` in bursts and `X` for what is plainly wrong.
2. **Second pass, picks.** Filter by unrated photos, and give `P` to what you would show.
3. **Third pass, stars.** Look at the picks only, and give stars to the best.

How long the pause between two groups is, and what stands over the photo, is in the **Culling Options** of the toolbar.

| Action | Keys |
|---|---|
| Next photo | → |
| Previous photo | ← |
| Next group | ↓ |
| Previous group | ↑ |
| First photo | Home |
| Last photo | End |
| Next unrated photo | N |
| Compare side by side | C |
| Keep this one, reject the rest of its group | K |
| Close-ups of faces | F |
| Cull, or open the photo large | Return, Space |
| Back to all photos | none at first |

<a id="marking-buttons"></a>
### Marking buttons

Zones on the photo in the filmstrip, for a finger or four keys.

The two buttons beside the filmstrip divide the chosen photo into zones. At first **Rate** has a flag and stars, and **Label** has four colors.

1. Press the key on the button, or click it. The zones appear on the photo in the filmstrip, never on the large picture.
2. Tap a zone, or press its number.
3. Press **and hold** a zone for its second action. Swipe across to go to the next photo without leaving the strip.
4. The button or `Esc` puts the zones away.

#### Make your own

Control-click a button and choose **Edit**, or choose **Photo > Edit Marking Buttons**. You change it on a real photo:

- **Zones**: Two to six, of any size. Drag the handle between them, or drag one zone onto another to swap them.
- **Actions**: What a tap and what holding does, also several steps in a row: pick, five stars, next photo.
- **Look**: Name, icon, colors, key, and where it is shown.
- **Share**: Export a button for another Mac.

Up to six buttons fit. **Fast Cull**, **Client**, **Bursts** and **Stars** are ready to use.

> If the rating button has the key R, pressing R and then L or R right after it still [rotates](#zoom).

| Action | Keys |
|---|---|
| Edit the marking buttons | none at first |

<a id="suggestions"></a>
### Suggestions

Closed eyes, missed focus and the best of a burst, as a hint and never as a verdict.

While you cull, Clickstop looks at each photo and writes what it noticed on it: **Eyes closed**, **Soft**, blown highlights, or **Suggested best** of its group, with the reasons. It never marks a photo by itself.

#### It learns from you

Each time you mark one photo of a group better than another, Clickstop learns a little about your taste. After 25 groups it begins to suggest by it, but only if that finds your pick more often than the usual rules do. **Settings > Suggestions** shows how often it is right, and lets you start over.

**Learn from Past Shoots** in the same place looks through photos you have already marked.

Everything runs on this Mac. To turn the hints off, use **Culling Options** in the toolbar.

> The hints have been tried on made-up photos and on few real ones. Look before you reject.

<a id="adjust"></a>
### Exposure, white balance and crop

Give a photo a first look. The file stays as the camera wrote it.

Three sliders stand first in the column beside every open photo. `V` hides them, and shows them again. Drag them, scroll over them, or click a number to type one. Double-click a name to set it back.

- **Exposure**: Five stops either way, with a mark for each. `]` and `[` change it by a third of a stop, as on the camera.
- **Temp and tint**: The color temperature of a RAW in kelvin and its tint, on the same scale as in Lightroom. They start where the camera had them. `⇧]` and `⇧[` change the temperature.
- **White balance with a click**: Click the eyedropper, and then something in the photo that should be gray.
- **Crop**: `⇧C` shows the frame. Drag its edges, corners or inside, choose a shape below, and press `Return`. Scrolling makes it larger or smaller, and `Esc` leaves it as it was.
- **Compare**: `O` shows exposure and colors as the camera made them, and again as you adjusted them.

#### The same look for more photos

The menu at the top right of the sliders gives the look to the photo’s group or to all photos. While shooting it also has **Use for New Photos**: from then on each photo arrives with this look, and a line below the sliders says so until you press **Stop** or start another shoot. A crop only goes to photos held the same way.

#### What it is, and what it is not

A RAW is developed again from what its sensor saw, so bright skies come back as far as the file has them. The look the camera gave the photo, with its picture style, stays the starting point. What you [export](#export) is made the same way.

A photo that is only a JPEG has no color temperature any more. There, temp and tint go from -100 to 100 from where the colors are, and white that is blown stays white.

#### In Lightroom Classic

Photos that go to [Lightroom Classic](#lightroom) take exposure, temperature, tint and crop along, as normal settings that you can go on changing there. A change here later on sets these four again. Lightroom has its own idea of colors and contrast, so the photo does not look exactly the same there. Of a RAW and JPEG, only the RAW gets them.

> The client’s web page gets the photo as it was taken, without these changes.

| Action | Keys |
|---|---|
| Adjust exposure, white balance and crop | V |
| Crop the photo | ⇧C |
| Exposure and colors as the camera made them, and back | O |
| Make the photo brighter | ] |
| Make the photo darker | [ |
| Make the photo warmer | ⇧] |
| Make the photo cooler | ⇧[ |

<a id="drawing"></a>
### Draw on a photo

Circle it, point at it, and send it to the retoucher.

`D` turns drawing on. Choose a pen, an arrow or a circle, and a color. Shift keeps an arrow straight and a circle round. `⌘Z` takes back a line, and `Esc` ends.

`⇧D` shows or hides all drawings.

Drawings are kept beside the photo, which never changes. [Copies](#copies) can carry a JPEG with the drawing on it.

| Action | Keys |
|---|---|
| Draw on the photo | D |
| Show or hide drawings | ⇧D |

<a id="client-preview"></a>
### Client preview

Another background behind a copy, to agree on a direction.

`⌥⌘P` opens the photo with its subject cut out. Put behind it:

- **Its own background**: Cleaned up or blurred.
- **A color**: With or without a shadow.
- **A picture**: From a file.

Save the copy or share it. It is kept under “Client Previews” in the shoot, and the photo itself stays as it is.

> It is a rough copy to talk about, not a retouch. Look at the edges before you send it.

| Action | Keys |
|---|---|
| Make a client preview | ⌥⌘P |

## Library and Files

<a id="shoots"></a>
### Shoots and sets

Name it once, and every photo finds its place.

A **shoot** is one job or one day. A **set** is one product, dish or look in it. On the Mac each is a folder, and every shoot’s folder begins with the date:

- 2026.12.24 Winter still life
- and in it: Pears, Oranges, Candles

- **New shoot**: `⌘N` asks for a name, or continues a shoot from before. **More options** has the first set, the files, photo info and Lightroom, and shows what the next photo will be called.
- **Next set**: `N`, a name, Return. The sets you already have are listed below, to go back to one.
- **From a barcode**: Turn on **Name sets from barcodes** and hold a barcode or QR code into the live view. The code becomes the name of the next set.
- **The title bar**: It always says what the next photo will be called.

Without a shoot, photos go into a folder with the date.

| Action | Keys |
|---|---|
| New shoot | ⌘N |
| New set | ⇧⌘N |
| Change the set | N |
| Name sets from barcodes | none at first |
| Show in the Finder | ⇧⌘R |

<a id="names"></a>
### File and folder names

Put names together from parts, and see the result before the first photo.

At first a photo is called like its shoot and has the camera’s own number: **2026.12.24_Winter still life_0156**. A RAW and its JPEG get the same name.

To change it, open **Settings > Files**, or **Change Names** in New Shoot, under **More options**:

- **Click a part**: Shoot, set, date, time, camera, camera number, ISO, shutter speed, aperture or a counter.
- **Drag it**: To another place in the name.
- **Type between the parts**: Your own words, spaces and lines.

The next name is shown while you do it. Folders always begin with the date.

> An existing file is never replaced. If a name is taken, the new photo gets “-2”.

<a id="photo-info"></a>
### Photographer, captions and keywords

Type your name once. It goes along with every photo.

Open **Photo Info** in New Shoot, under **More options**, or in the set menu, `N`.

- **Photographer**: Stays for every shoot and import until you change it.
- **Copyright**: Made from your name and the year. Type a line of your own, and it stays as you typed it.
- **Caption and keywords**: For the photos from now on. The word shoot or set in curly braces becomes the name of the shoot or set.

All of it goes into a small XMP file beside each RAW, which Lightroom and other programs read, and into Lightroom Classic directly. The photo itself is not changed. Every JPEG that you [export](#export) has all of it inside.

> The Mac can also describe photos by itself. See [Captions by the Mac](#descriptions).

<a id="library"></a>
### The library

Every photo you have, the newest day first.

`⌘2` opens the library, and `⌘1` goes back to shooting. Photos stand by day, and by shoot inside each day.

- **Sidebar**: All photos, picks, rejected, unrated, the last import, each shoot with its sets, and searches you have saved. `⌃⌘S` hides it.
- **Sort**: Newest or oldest first, by name, by stars, or the suggested ones first.
- **Filter**: By flag, stars, color, file type, set, camera or lens. See [Search and filter](#search).
- **Size**: `⌘+` and `⌘-`.
- **Info**: `I` opens the column with caption, keywords and what the camera wrote.

The arrow keys choose a photo, Shift chooses several, and `Return` opens it large to [cull](#culling). Marks work on all chosen photos at once.

The library only looks. It does not move, rename or delete photos, unless you ask it to [move a folder](#folders) that you have added.

| Action | Keys |
|---|---|
| Go to Library | ⌘2 |
| Go to Shoot | ⌘1 |
| Sidebar | ⌃⌘S |
| Larger photos | ⌘+ |
| Smaller photos | ⌘- |
| Info: what the camera is set to, or wrote into the photo | I, ⇧I |
| Cull, or open the photo large | Return, Space |

<a id="folders"></a>
### Add a folder

Look through any folder of photos, wherever it is.

Press `⌘O`, or drag a folder to the sidebar. It opens at once, whatever it is called and on whichever drive it is, and you can look through it, cull it and rate it like any shoot. The photos stay where they are. A folder that holds several shoots shows the photos of all of them.

To take a folder out of the sidebar, Control-click it and choose **Stop Showing**. Nothing happens to the photos.

#### Moving it to your other shoots

Only if you ask for it: Control-click the folder and choose **Move to Clickstop Folder**.

1. Give it a name. It gets a date in front, like every shoot.
2. Your marks, drawings and captions go along.
3. From another drive, each file is copied and checked before the original goes to the Trash. `⌘Z` brings the folder back.

| Action | Keys |
|---|---|
| Add a folder to the library | ⌘O |

<a id="search"></a>
### Search and filter

By what is in the photo, by how it was taken, or by what you thought of it.

`⌘F` goes to the search field from anywhere. Plain words are looked for in names, shoots, sets, cameras, lenses, and in what the Mac saw in the photo.

- **red dress, laughing**: What is in the photo. Commas separate things that all have to be there.
- **iso>800 f<4 mm:35-85**: How it was taken.
- **is:pick stars>=3 color:red**: What you gave it.
- **camera:r5 lens:50 type:raw**: With which camera, lens or file.
- **date:2026.12, date>=2026.12.21**: When, or since when.
- **-camera:r6**: Not these. A minus works before any word.

The buttons beside the search do the same with the mouse, for flags, stars, colors, sets, cameras and lenses.

**File > Save Search** keeps a search in the sidebar. It always shows the photos that fit now.

| Action | Keys |
|---|---|
| Find photos | ⌘F |
| Save the search | none at first |

<a id="descriptions"></a>
### Captions by the Mac

The Mac looks at each photo, so that you can find it by what is in it.

When nothing else is going on and the Mac is on power, it writes a caption and keywords for each photo. They stand in the info column of the library, `I`. Read them before you use them: they can be wrong. What you correct there stays.

**Photo > Send Description to Lightroom Classic** sends them there. A caption that is already there stays. The switch for this and for the describing itself is in **Settings > Suggestions** and **Settings > Lightroom**.

Captions need macOS 27 with Apple Intelligence turned on. Without it, photos get keywords. Everything happens on this Mac.

| Action | Keys |
|---|---|
| Send the description to Lightroom Classic | none at first |

<a id="import"></a>
### Import

A card becomes named shoots, and every copy is checked.

`⇧⌘I` opens the import. It reads the camera’s card over the cable, a card in a reader, which is much faster, or any folder.

1. **Look at the shoots.** Photos are split by day and by breaks in time. New photos are chosen, and those that are on the Mac already are not.
2. **Name them.** `N` goes to the name, and Return to the next one.
3. **Fit the split.** `D` makes one shoot of a whole day or splits it again. `←` and `→` change how long a break has to be. **Join Shoots** stands in each gap.
4. **Leave things out.** Click photos to select them, and press `Space`. A blue check always means that a photo is copied.
5. **Import** with `Return`, or with `⌘Return` while you type a name.

If you choose photos that are on the Mac already, Clickstop asks before it copies them a second time.

> If your Clickstop is from the App Store, macOS wants you to allow each card once: click **Open Card** and then **Choose**. After that the card opens by itself.

Go on working while it copies. `⌘.` stops it, and what is copied stays.

#### Why it is safe

- **Checked**: Each copy is read back from the disk and compared before it gets its name.
- **Twice**: A second copy can go to another drive in the same go.
- **Interrupted**: If the card comes out, the import goes on by itself when it is back.
- **Only reads**: Nothing on the card is changed or deleted. Erase it in the camera when the summary says that all is copied.

A movie of over 4 GB cannot come over the camera’s cable. Use a card reader for it.

| Action | Keys |
|---|---|
| Import photos | ⇧⌘I |
| Import from a folder | none at first |
| Name the shoot | N |
| Join or separate the day | D |
| Import, also while typing a name | ⌘Return |
| Stop importing | ⌘. |

<a id="import-cull"></a>
### Choose before you import

Copy only what you want to keep.

`V` opens the photos of a shoot large while they are still on the card. The keys are the same as in the library: `P`, `X`, `1` to `5`, `K`, `C`.

- **Rejected**: Photos you reject are not copied.
- **Keep Only Picks**: Leaves out everything you did not pick.
- **Stars from the camera**: Stars you gave with the camera’s rating button are shown. **Keep Only These** leaves out photos without stars.

Marks go along with the copies. `V` goes back to the shoots.

If you would rather not wait, start the import and press `C`: you choose from what has arrived while the rest is copied.

> Close-ups of faces and suggestions need a card reader, because the camera’s cable is too slow for them.

| Action | Keys |
|---|---|
| Cull the photos of a shoot, and back | V |
| Cull the imported photos, also while more are copied | C |

<a id="safety"></a>
### Where your photos are safe

What Clickstop does so that no photo is lost, and what is left to you.

- **On the card**: Clickstop never deletes a photo from the card. Until you format it, it is your first backup.
- **On the Mac**: A photo counts as copied only when all of it is there. A file that exists is never replaced.
- **On a second drive**: Choose a folder on another drive in **Settings > Files**, and each photo follows a moment later. If the drive is away, photos wait for it.
- **Cable out, or out of reach**: Clickstop connects again by itself, copies what was waiting, and fetches the photos taken in the meantime.
- **Quitting**: If photos are still only in the camera, Clickstop copies them first, or asks.

The camera button in the toolbar says whether your photos are in two places, and warns when a drive or the card fills up.

#### What is left to you

Take the second drive somewhere else, and format the card only when both copies are there. Marks, drawings and captions are kept on this Mac, in the Library folder of your account, and are part of a Time Machine backup.

## Handing Photos On

<a id="export"></a>
### Export

One button for everyone who waits for a photo.

Choose photos in the library, open one, or pick them while culling, and press `⌘E`. Clickstop remembers what you chose, so the next time it is `⌘E` and `Return`.

It all works from the keyboard: `←` and `→` choose where the photos go, `Tab` goes on to the format and the size, and the arrow keys change them.

- **AirDrop, Mail, Messages**: The Mac’s own windows open with the photos in them.
- **Folder**: For a client, a drive or another program. Nothing in it is replaced.
- **Lightroom Classic**: Adds the photos where they are, with their marks. It has to be [set up](#lightroom) once.

#### The format

- **Smaller JPEG**: For screens and messages. The long edge has 2,048 pixels, or as many as you choose.
- **Full-size JPEG**: For printing. Of a RAW, it is the picture that the camera made of it.
- **Original files**: RAW and JPEG as the camera wrote them. To a folder, they can take your marks along: see [Copy photos to a folder](#copies).

A JPEG is upright, has colors that every screen shows alike, and carries your copyright, caption and keywords. If you [adjusted or cropped](#adjust) the photo, the JPEG shows it that way. Where it was taken stays out. Your originals stay as they are.

| Action | Keys |
|---|---|
| Export: AirDrop, Mail, a folder or Lightroom Classic | ⌘E |
| Copy photos to a folder | ⇧⌘E |
| Send to Lightroom Classic | none at first |

<a id="lightroom"></a>
### Lightroom Classic

Photos appear in the open catalog as you shoot, in place and without a second copy.

#### Once

1. Click the camera button in the toolbar, or open **Settings > Lightroom**, and choose **Set Up Lightroom Classic**.
2. Quit Lightroom Classic and open it again.
3. In Lightroom, **Library > Plug-in Extras > Clickstop Status** says whether it works.

> If your Clickstop is from the App Store, step 1 opens Lightroom’s own folder in a window. Click **Choose** there, so that macOS lets Clickstop add the plug-in.

#### While you shoot

Turn on **Send photos as I shoot** in New Shoot, under **More options**. Each photo is then added to the open catalog where it is, in a collection for its set. A RAW and JPEG in the same folder are stacked. If Lightroom is closed, the photos wait and follow when it opens.

- **A look from the start**: Choose a develop preset for the shoot. Each photo gets it once, when it is added.
- **Marks**: Flags, stars and colors go along, and later changes to them too.
- **Exposure, color and crop**: What you [adjusted](#adjust) arrives as normal develop settings, which you can go on changing in Lightroom.

#### Afterward

Choose photos in the library, or pick them while culling, press `⌘E` and choose **Lightroom Classic**. **Photo > Send to Lightroom Classic** does it at once.

> Clickstop sends to Lightroom Classic. The cloud-based Lightroom has no way in for other apps. Add the folder there by hand.

| Action | Keys |
|---|---|
| Send to Lightroom Classic | none at first |
| Send the description to Lightroom Classic | none at first |

<a id="copies"></a>
### Copy photos to a folder

The original files for a retoucher or another program, with all your marks.

Choose photos in the library, or pick them while culling, and press `⇧⌘E`. If nothing is picked, the open photo is copied. The options are in the window where you choose the folder:

- **Files**: RAW and JPEG, or only one of the two.
- **Marks**: Flags, stars, colors and captions in an XMP file beside each RAW, for Adobe’s and other programs.
- **Drawings**: A JPEG with the drawing on it, for each photo you drew on.
- **Adjusted photos**: A finished JPEG with your [exposure, white balance and crop](#adjust), rotated as on screen.
- **Folders**: Each shoot in a folder of its own, if you like.

#### Copy and paste

Press **Command-C** on selected photos or on a large one, and **Command-V** where they should go:

- **Another shoot**: Choose it in the library’s sidebar and paste, or right-click it and choose **Paste Photos**. Marks, drawings, captions and [adjustments](#adjust) go along. Photos that you copied in the Finder can be pasted in the same way.
- **The Finder and other apps**: The files go there just as the camera made them, a RAW together with its JPEG. Marks and adjustments stay in Clickstop. [Export](#export) and `⇧⌘E` hand them on.

Pasting in Clickstop only ever copies. The originals stay where they are, no photo is replaced, and one that is there already is not copied again. **Edit > Undo** moves the copies to the Trash.

> In the Finder, Option-Command-V moves files instead of copying them. Use Command-V, so that the shoot stays complete.

#### Without copying

Drag photos out of the library or the filmstrip into another app, or choose **Photo > Open With**. `⇧⌘R` shows the files.

| Action | Keys |
|---|---|
| Copy photos to a folder | ⇧⌘E |
| Show in the Finder | ⇧⌘R |

<a id="automation"></a>
### Shortcuts and AppleScript

Let other apps work the camera, and let each new photo set off what you would do by hand.

#### Actions for Apple Shortcuts

The Shortcuts app lists them under Clickstop. Some are ready to use there and in Spotlight.

- **Shooting**: Take a photo, focus, start and stop a series or a movie. **Take Photo** waits until the photo is on the Mac and passes it on to the next action.
- **Camera settings**: Read and change any setting, make the photo brighter or darker by stops, or use a [saved setup](#setups).
- **Shoots and photos**: Start a shoot or a set, find photos by flag, stars and set, mark them, and send them to Lightroom Classic.
- **Everything else**: **Run Command** does what any key does, such as false color or the second display.

Type values as you would say them: 5.6, 1/250, 400 or Daylight. If the camera does not have the value, the shortcut stops and says so.

> Current versions of macOS run these actions only if Clickstop is signed with an Apple developer account. A copy that you built yourself lists them, and then says that it could not communicate with the app. **Settings > Automation** tells you which one you have. In such a copy, use the action **Run AppleScript** with the scripts below.

#### Run a shortcut by itself

Choose one in **Settings > Automation** for each of these moments:

- A photo is saved. The shortcut gets its JPEG, or the RAW if there is no JPEG.
- A photo is picked.
- A series is finished. The shortcut gets all of its photos.
- A set or a shoot starts. The shortcut gets the folder.
- A camera connects. The shortcut gets its name.

They run one after the other beside Clickstop, so shooting never waits for them. What a shortcut does in Clickstop does not start another one.

> Shortcuts get the photo itself, not a copy. Let them write to another place if the original should stay as it is.

#### AppleScript

**Settings > Automation > Open Dictionary** shows every word in Script Editor. The first time, macOS asks whether the other app may control Clickstop. This takes one photo at each of three shutter speeds and picks the last one:

```applescript
tell application "Clickstop"
    start shoot "Bottles" in set "Green"
    set aperture to "8"
    repeat with speed in {"1/60", "1/125", "1/250"}
        set shutter speed to speed
        set lastPhoto to take photo without focusing
    end repeat
    set flag of lastPhoto to picked
    set stars of lastPhoto to 3
end tell
```

This sends the photos with five stars to Lightroom Classic and goes on with the next set:

```applescript
tell application "Clickstop"
    send to Lightroom (photos whose stars is 5)
    next set
end tell
```

## Making It Yours

<a id="shortcuts"></a>
### Change the shortcuts

Every command can have the key that your fingers expect.

`?` lists all shortcuts as they are now, beside your work. Those that work in what the main window shows come first, and the list follows when you go somewhere else.

The search field at the top right works both ways. Type part of a name to see its keys, or keys to see what they do: “cmd e”, “shift g” or “r then l”. With the cursor in the field you can also press a shortcut with `⌘`, and the field shows it instead of doing it.

To change one, open **Settings > Shortcuts**:

1. Find the command by its name, or type a key to see what it does.
2. Click its shortcut and press the new keys: one key, or two one after the other, such as R and then L.
3. If the keys do something else already, Clickstop says what, and asks before it takes them away from there.

A command can have more than one shortcut, or none. **Reset** brings back the one it came with. The same key may do something else in the live view than while culling, and the list says so.

Tips on buttons, the menu bar, this manual and the tour show your keys right away.

#### From control to control

In every window, sheet and panel, `Tab` goes from one control to the next and `⇧Tab` goes back. A blue ring shows where you are. `Space` presses a button, switches a switch and opens a menu, and the arrow keys choose in a menu, a row of pictures or a slider. In the live view and beside a photo `Tab` has its own meaning, until you are in one of the panels. In Settings, `⌃Tab` opens the next page.

**Settings > Layout** puts dials and buttons in another order while you hold Option and press an arrow key. If **Keyboard navigation** is on in System Settings > Keyboard, the Mac does all this in its own way.

#### Keys that stay

`Esc` always leaves what is open, and the arrow keys always move in a grid. Keys that belong to the Mac, such as `⌘Q`, cannot be used.

| Action | Keys |
|---|---|
| List of keyboard shortcuts | ? |

<a id="command-box"></a>
### Type what you want

Every command in one box, in your own words.

The command bar is in the middle of the title bar while you shoot, in the library and beside a large photo. While you import, or in a very narrow window, the key opens the same box over the window. Click the bar or press `⌘K`, type what you want, look at the first line below it, and press `Return`. Nothing happens before that.

Type **?** to see everything you can type, or “? crop” for all about cropping.

#### Several things at once

- “f8, ISO 100, 1/125 and take a photo”
- “RAW, manual focus and hide the grid”
- “Turn on peaking and histogram”
- “New shoot called Autumn menu, ISO 100, daylight”

The first line says what Clickstop has understood, and below it how the camera is set now. If a part means nothing to it, that part is named.

#### In your own words

- **Light and color**: “Two stops darker”, “wide open”, “a bit warmer”, “5600”, “set everything to auto”
- **The camera**: “RAW plus JPEG”, “burst mode”, “eye AF”, “spot metering”, “silent shutter off”
- **Series**: “Focus stack, front to back, 20 photos”, “a photo every 10 seconds for an hour”, “take a photo in 10 seconds”
- **On the picture**: “Zebra at 95%”, “red peaking”, “square crop”, “overlay opacity 50%”, “gray background”, “clean view”
- **The photo on screen**: “A stop brighter”, “exposure +0.7”, “5600 kelvin”, “tint +10”, “crop to 4:5”, “reset white balance”, “same look for all photos”
- **Shoots and photos**: “Go to set Pears”, “photos from today over ISO 800”, “4 stars and next photo”, “sort by rating”, “AirDrop this photo”
- **Questions**: “How much battery is left”, “how many photos left”, “disk space”, “current settings”

“Hide”, “turn off” and “no” always turn something off, however often you say them. “Again” does the last thing once more.

While a photo is large on screen, “a stop brighter” and “warmer” are about that photo. The second line offers the same for the camera.

#### By a word

Part of a name is enough: “zebra” finds the warning for blown highlights, “second screen” the client’s display. The line shows the key that does the same, so you learn it on the way. Choose a camera setting such as the aperture, and the bar goes on with its values.

- **Another line**: `↑` and `↓`, the pointer or a finger.
- **Go on typing**: `⇧Return` does it, and you can type the next thing.
- **Leave**: `Esc` or a click anywhere else.

#### When not all of it can be done

The part that works is done, and the second line says beforehand what is left out: “f8 and dim the lights” sets the aperture. Below it stands what this manual says about the rest. If the missing part could change the picture, no photo is taken, and a series is only set up for you to start: “Focus stack, 20 photos with the red filter”. If only some of your words fit, the closest things are listed and none is chosen, so `Return` does nothing by mistake.

#### Ask a question

“Why is my live view black” or “how do I get my photos into Lightroom”: the bar shows the passage of this manual that answers it, and `Return` opens the page there. The search in this window and the one in the Help menu understand questions, too. If the manual has no answer, they say so.

A series that was typed is for this one time. After it, the shutter button does what it did before.

> The words are read on this Mac by fixed rules, the same as for [voice control](#voice). Nothing is sent anywhere, the same words always do the same, and an answer is always a passage of this manual.

<a id="pointer"></a>
### Mouse, trackpad and touch

Everything works without the keyboard too.

- **Scroll**: Over a dial, to change it. Over the picture, to turn the lens, fade the overlay or rotate a line, whichever is on.
- **Pinch**: On the live view or a photo, to look closer.
- **Swipe**: Sideways on a photo, for the next one.
- **Control-click**: On almost anything, for what can be done with it.
- **Drag**: The edges of panels to resize them. Double-click an edge to reset it.

With a touchscreen, everything that you would click can be tapped. The dials, the filmstrip zones and the shutter button are made large enough for a finger.

In **Settings > Shortcuts**, on the page for the mouse and trackpad, you choose whether scrolling changes a dial at all, in which direction, and how far you have to move for one step.

<a id="layout"></a>
### Arrange the screen

Large picture, or large controls: six layouts and your own sizes.

- **Layout**: Six arrangements in **Settings > Layout**: controls right or left with photos below, photos left or right with controls below, or one at each side.
- **Vertical pictures**: While the camera is held vertically, or a vertical photo is open, the photos move to the side opposite the controls. See [Vertical shooting](#vertical).
- **Sizes**: Drag the bars between the panels. **Reset** brings back the usual sizes.
- **Dials**: `⇧X`, or the button beside the shutter button, chooses which there are, and in which order. Fewer dials are larger.
- **Buttons**: In the same place: which camera settings have a button below the dials.
- **All controls**: `⌥⌘A`, or **All Controls** in the toolbar, goes from [what every photo needs](#screen) to everything, and back.
- **Toolbar**: **View > Customize Toolbar** adds, removes and moves buttons.

Save an arrangement in a [setup](#setups) to change between two of them with one key.

<a id="appearance"></a>
### Colors of the app

Light, dark or black, and the right gray around your pictures.

**Settings > Appearance** has the same choices for live shooting, the large photo and the library, together or each on its own. The quick ones are also in the **View** menu.

- **Appearance**: Auto follows the Mac. Black turns the pixels of an OLED display off.
- **Background**: Graphite, Neutral, Midnight, Forest, Umber, Plum, or a color of your own. Everything else follows it and stays readable.
- **Around the picture**: At first the color of the toolbar. A right click beside the picture changes it at once.
- **Contrast, color and glass**: How strong each of them is. What you chose for the whole Mac under Accessibility counts more.

> For judging exposure and color, put **middle gray** around the picture. On a dark surround photos look brighter and flatter than in print, and on a light one darker.

| Action | Keys |
|---|---|
| Inspector | ⌥⌘I |

## If Something Is Wrong

<a id="trouble-camera"></a>
### The camera does not connect

Nearly always it is the cable, Wi-Fi, or another app.

Clickstop looks for the camera all the time and says what to check. If the Mac does not see it at all, go through [Connect a camera](#connect).

#### “Isn’t Responding”

The Mac sees the camera, but Clickstop cannot get through.

1. Quit the apps named on the screen. EOS Utility also has a helper in the menu bar.
2. Turn the camera off, wait a few seconds, and turn it on.
3. Click **Try Again**.

#### It drops out in the middle

- **The plug**: Most cameras have a small clamp for the cable. Use it, or tape the cable to the tripod.
- **The hub**: Plug the cable into the Mac itself.
- **The battery**: An almost empty battery ends the connection first. The toolbar shows it early.
- **The Wi-Fi**: Over [Wi-Fi](#wireless), bring the camera and the Mac closer together, and use a 5 GHz network.

Photos taken in the meantime are not lost. They are fetched when the camera is back.

#### The live view is black

Take the lens cap off, turn the lens until it clicks, and check that the camera is not showing a menu. Then turn the camera off and on.

<a id="trouble-shutter"></a>
### It does not take the photo

Find out what the camera is waiting for.

- **It cannot focus**: In dim light or on a plain surface the camera finds nothing to hold on to. Press `⇧Space`, click **Take It Without Focusing**, or turn focusing off with `U`.
- **The card**: It may be full, locked or missing. The camera button in the toolbar shows how many photos fit.
- **It is busy**: After a long burst the camera writes to the card first. Wait a few seconds.
- **A series is set**: The shutter button says so. Open the series with `Q` and choose **Reset to One Photo**.
- **The key does nothing**: `Space` does not work while you type in a field. Press `Esc` first.

If one of the camera’s settings is dimmed, the shooting mode does not allow it, or a real switch on the camera or lens decides.

<a id="trouble-copying"></a>
### Photos arrive slowly or not at all

Speed is a question of the cable, and room a question of the drive.

- **Look at the cable**: Click the camera button in the toolbar. If it says USB 2, a USB 3 cable and port are several times as fast.
- **Over Wi-Fi**: It is always slower than a good cable. The same panel shows how fast the last photos came.
- **Copy less**: **Settings > Files** can copy only the JPEG while you shoot. The RAWs stay on the card, and [Import](#import) brings them in later.
- **Make room**: Clickstop warns before a drive is full. Photos stay on the card until there is room.
- **Find the second drive**: If the drive for second copies is away, photos wait for it, and shooting goes on.

#### A photo is missing

Press `⇧⌘I`. Whatever is on the card and not on the Mac is chosen there already.

<a id="trouble-lightroom"></a>
### Lightroom gets no photos

Settings > Lightroom says what it is waiting for.

- **Just set up?**: Quit Lightroom Classic and open it again once.
- **Turned off?**: In Lightroom Classic, choose **File > Plug-in Manager**, select Clickstop and click **Enable**.
- **No answer?**: In Lightroom Classic, choose **Library > Plug-in Extras > Clickstop Status**. That starts it.
- **Waiting?**: Lightroom does not add photos while one of its own windows asks something. Close it.

Photos that could not be added are safe in their folder, and **Try Again** sends them once more. See [Lightroom Classic](#lightroom) for how it works.

<a id="report"></a>
### Report a problem

What to send so that it can be found.

1. Choose **Help > Activity Log**. It lists connections, photos and problems with their time.
2. Copy it, and add what you did and what you expected.
3. If it is about speed, choose **Camera > Copy Timing Report** too.

Both stay on this Mac until you send them. They hold file names, but no photos.

To see whether it is the camera or the app, try the same with the practice camera of the [guided tour](#learn).

| Action | Keys |
|---|---|
| Activity log | none at first |
