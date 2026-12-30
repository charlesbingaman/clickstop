extension Handbook {
    static let settings: [Article] = [
        Article("shortcuts", "Change the shortcuts", "keyboard", "Every command can have the key that your fingers expect.", step: "shortcuts", words: "customize keys remap hotkey keyboard capture one lightroom binding", """
            {help} lists all shortcuts as they are now, beside your work. Those that work in what the main window shows come first, and the list follows when you go somewhere else.

            The search field at the top right works both ways. Type part of a name to see its keys, or keys to see what they do: "cmd e", "shift g" or "r then l". With the cursor in the field you can also press a shortcut with {=⌘}, and the field shows it instead of doing it.

            To change one, open **Settings > Shortcuts**:

            1. Find the command by its name, or type a key to see what it does.
            2. Click its shortcut and press the new keys: one key, or two one after the other, such as R and then L.
            3. If the keys do something else already, Clickstop says what, and asks before it takes them away from there.

            A command can have more than one shortcut, or none. **Reset** brings back the one it came with. The same key may do something else in the live view than while culling, and the list says so.

            Tips on buttons, the menu bar, this manual and the tour show your keys right away.

            ## From control to control
            In every window, sheet and panel, {=Tab} goes from one control to the next and {=⇧Tab} goes back. A blue ring shows where you are. {=Space} presses a button, switches a switch and opens a menu, and the arrow keys choose in a menu, a row of pictures or a slider. In the live view and beside a photo {=Tab} has its own meaning, until you are in one of the panels. In Settings, {=⌃Tab} opens the next page.

            **Settings > Layout** puts dials and buttons in another order while you hold Option and press an arrow key. If **Keyboard navigation** is on in System Settings > Keyboard, the Mac does all this in its own way.

            ## Keys that stay
            {=Esc} always leaves what is open, and the arrow keys always move in a grid. Keys that belong to the Mac, such as {=⌘Q}, cannot be used.

            ! help
            """),
        Article("command-box", "Type what you want", "magnifyingglass", "Every command in one box, in your own words.", words: "command box palette search type sentence natural language find anything commands spotlight", """
            The command bar is in the middle of the title bar while you shoot, in the library and beside a large photo. While you import, or in a very narrow window, the key opens the same box over the window. Click the bar or press {commandBox}, type what you want, look at the first line below it, and press {=Return}. Nothing happens before that.

            Type **?** to see everything you can type, or "? crop" for all about cropping.

            ## Several things at once
            - "f8, ISO 100, 1/125 and take a photo"
            - "RAW, manual focus and hide the grid"
            - "Turn on peaking and histogram"
            - "New shoot called Autumn menu, ISO 100, daylight"

            The first line says what Clickstop has understood, and below it how the camera is set now. If a part means nothing to it, that part is named.

            ## In your own words
            @ camera.aperture | Light and color | "Two stops darker", "wide open", "a bit warmer", "5600", "set everything to auto"
            @ dial.medium | The camera | "RAW plus JPEG", "burst mode", "eye AF", "spot metering", "silent shutter off"
            @ square.stack.3d.down.right | Series | "Focus stack, front to back, 20 photos", "a photo every 10 seconds for an hour", "take a photo in 10 seconds"
            @ grid | On the picture | "Zebra at 95%", "red peaking", "square crop", "overlay opacity 50%", "gray background", "clean view"
            @ slider.horizontal.below.sun.max | The photo on screen | "A stop brighter", "exposure +0.7", "5600 kelvin", "tint +10", "crop to 4:5", "reset white balance", "same look for all photos"
            @ folder | Shoots and photos | "Go to set Pears", "photos from today over ISO 800", "4 stars and next photo", "sort by rating", "AirDrop this photo"
            @ questionmark.circle | Questions | "How much battery is left", "how many photos left", "disk space", "current settings"

            "Hide", "turn off" and "no" always turn something off, however often you say them. "Again" does the last thing once more.

            While a photo is large on screen, "a stop brighter" and "warmer" are about that photo. The second line offers the same for the camera.

            ## By a word
            Part of a name is enough: "zebra" finds the warning for blown highlights, "second screen" the client's display. The line shows the key that does the same, so you learn it on the way.
            Choose a camera setting such as the aperture, and the bar goes on with its values.

            @ arrow.up.arrow.down | Another line | {=Up} and {=Down}, the pointer or a finger.
            @ shift | Go on typing | {=⇧Return} does it, and you can type the next thing.
            @ escape | Leave | {=Esc} or a click anywhere else.

            ## When not all of it can be done
            The part that works is done, and the second line says beforehand what is left out: "f8 and dim the lights" sets the aperture. Below it stands what this manual says about the rest.
            If the missing part could change the picture, no photo is taken, and a series is only set up for you to start: "Focus stack, 20 photos with the red filter".
            If only some of your words fit, the closest things are listed and none is chosen, so {=Return} does nothing by mistake.

            ## Ask a question
            "Why is my live view black" or "how do I get my photos into Lightroom": the bar shows the passage of this manual that answers it, and {=Return} opens the page there.
            The search in this window and the one in the Help menu understand questions, too. If the manual has no answer, they say so.

            A series that was typed is for this one time. After it, the shutter button does what it did before.

            > The words are read on this Mac by fixed rules, the same as for [voice control](voice). Nothing is sent anywhere, the same words always do the same, and an answer is always a passage of this manual.
            """),
        Article("pointer", "Mouse, trackpad and touch", "cursorarrow.motionlines", "Everything works without the keyboard too.", words: "scroll gesture touchscreen finger pinch swipe sensitivity reverse", """
            @ scroll | Scroll | Over a dial, to change it. Over the picture, to turn the lens, fade the overlay or rotate a line, whichever is on.
            @ hand.pinch | Pinch | On the live view or a photo, to look closer.
            @ hand.draw | Swipe | Sideways on a photo, for the next one.
            @ cursorarrow.click.2 | Control-click | On almost anything, for what can be done with it.
            @ arrow.left.and.right | Drag | The edges of panels to resize them. Double-click an edge to reset it.

            With a touchscreen, everything that you would click can be tapped. The dials, the filmstrip zones and the shutter button are made large enough for a finger.

            In **Settings > Shortcuts**, on the page for the mouse and trackpad, you choose whether scrolling changes a dial at all, in which direction, and how far you have to move for one step.
            """),
        Article("layout", "Arrange the screen", "rectangle.split.2x1", "Large picture, or large controls: six layouts and your own sizes.", words: "panels size position left right window toolbar dials buttons customize", """
            @ rectangle.split.2x1 | Layout | Six arrangements in **Settings > Layout**: controls right or left with photos below, photos left or right with controls below, or one at each side.
            @ rectangle.portrait | Vertical pictures | While the camera is held vertically, or a vertical photo is open, the photos move to the side opposite the controls. See [Vertical shooting](vertical).
            @ arrow.left.and.right | Sizes | Drag the bars between the panels. **Reset** brings back the usual sizes.
            @ dial.medium | Dials | {customizeControls}, or the button beside the shutter button, chooses which there are, and in which order. Fewer dials are larger.
            @ square.grid.2x2 | Buttons | In the same place: which camera settings have a button below the dials.
            @ slider.horizontal.3 | All controls | {allControls}, or **All Controls** in the toolbar, goes from [what every photo needs](screen) to everything, and back.
            @ menubar.rectangle | Toolbar | **View > Customize Toolbar** adds, removes and moves buttons.

            Save an arrangement in a [setup](setups) to change between two of them with one key.
            """),
        Article("appearance", "Colors of the app", "circle.lefthalf.filled", "Light, dark or black, and the right gray around your pictures.", words: "dark mode light theme background contrast gray surround glass tint oled", """
            **Settings > Appearance** has the same choices for live shooting, the large photo and the library, together or each on its own. The quick ones are also in the **View** menu.

            @ circle.lefthalf.filled | Appearance | Auto follows the Mac. Black turns the pixels of an OLED display off.
            @ paintpalette | Background | Graphite, Neutral, Midnight, Forest, Umber, Plum, or a color of your own. Everything else follows it and stays readable.
            @ photo.artframe | Around the picture | At first the color of the toolbar. A right click beside the picture changes it at once.
            @ circle.righthalf.filled | Contrast, color and glass | How strong each of them is. What you chose for the whole Mac under Accessibility counts more.

            > For judging exposure and color, put **middle gray** around the picture. On a dark surround photos look brighter and flatter than in print, and on a light one darker.

            ! inspector
            """),
    ]
}
