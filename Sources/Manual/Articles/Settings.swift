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

            ## Keys that stay
            {=Esc} always leaves what is open, and the arrow keys always move in a grid. Keys that belong to the Mac, such as {=⌘Q}, cannot be used.

            ! help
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
