#!/bin/bash
out=$1; errors=$out/errors.txt
defaults delete app.clickstop.tryout 2> /dev/null
dist/Clickstop.app/Contents/MacOS/Clickstop --demo 2>> $errors & app=$!
sleep 7
front() { osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $app) to true"; sleep 1; }
code() { osascript -e "tell application \"System Events\" to key code $1${2:+ using $2}" 2>> $errors; sleep "${3:-0.4}"; }
key() { osascript -e "tell application \"System Events\" to keystroke \"$1\"${2:+ using $2}" 2>> $errors; sleep "${3:-1}"; }
shot() { screencapture -x -t png /tmp/s.png; sips -s format jpeg -s formatOptions 75 /tmp/s.png --out "$out/$1.jpg" > /dev/null; kill -0 $app 2> /dev/null || echo "GONE at $1" >> $errors; }
tab() { for _ in $(seq $1); do code 48 "$2" 0.25; done; }
menu() { osascript -e "tell application \"System Events\" to tell (first process whose unix id is $app) to click menu item \"$2\" of menu 1 of menu bar item \"$1\" of menu bar 1" 2>> $errors; sleep "${3:-2}"; }
front; code 53; code 53
for _ in 1 2 3; do code 49 "" 1.5; done; shot 01-shots
m() { echo "== $1" >> $errors; }
m "marks soon"; menu Photo "Edit Marking Buttons…" 3; for n in 1 2 3; do tab 1; done; shot 41-marks; m esc; code 53; code 53; sleep 2; shot 42-after
m idle; sleep 10; m "marks late"; menu Photo "Edit Marking Buttons…" 3; for n in 1 2 3; do tab 1; done; shot 43-marks; tab 2; shot 44-marks; code 124; shot 45-marks; tab 1; code 124; code 124; shot 46-marks; m esc; code 53; code 53; sleep 1; shot 47-after
m "marks again"; menu Photo "Edit Marking Buttons…" 3; tab 3; shot 48-marks
kill $app; sleep 1; kill -9 $app 2> /dev/null; true
