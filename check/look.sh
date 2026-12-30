#!/bin/bash
# look.sh <folder for the pictures> <scenes...>
out=$1; shift; mkdir -p "$out"
midnight='{"appearance":"Black","tint":{"midnight":{}}}'; light='{"appearance":"Light"}'
hex() { printf '%s' "$1" | xxd -p | tr -d '\n'; }
start() { # <width> <height> <look> <screen> <arguments...>
    local w=$1 h=$2 look=$3 screen=$4; shift 4
    defaults delete app.clickstop.tryout 2> /dev/null
    defaults write app.clickstop.tryout look -data "$(hex "$look")"; defaults write app.clickstop.tryout screen -data "$(hex "$screen")"
    rm -rf /tmp/library "$TMPDIR/Clickstop demo"; cp -R check/library /tmp/library
    dist/Clickstop.app/Contents/MacOS/Clickstop --demo --library /tmp/library --demo-photos "$PWD/check/live" "$@" 2>> "$out/errors.txt" & app=$!
    sleep 6
    osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $app) to true" || true
    sleep 1; code 53; size "$w" "$h"
}
size() { osascript -e "tell application \"System Events\" to tell (first process whose unix id is $app) to set size of window 1 to {$1, $2}" || true; sleep 1.5; }
stop() { kill "$app"; sleep 1; kill -9 "$app" 2> /dev/null; true; }
shot() { screencapture -x -o -t png -l "$(/tmp/window $app)" /tmp/w.png 2> /dev/null && sips -s format jpeg -s formatOptions 82 /tmp/w.png --out "$out/w-$1.jpg" > /dev/null; screencapture -x -t png /tmp/s.png; sips -s format jpeg -s formatOptions 82 /tmp/s.png --out "$out/$1.jpg" > /dev/null; kill -0 "$app" 2> /dev/null || echo "GONE at $1" >> "$out/errors.txt"; }
key() { osascript -e "tell application \"System Events\" to keystroke \"$1\"${2:+ using $2}" || true; sleep "${3:-1.2}"; }
code() { osascript -e "tell application \"System Events\" to key code $1${2:+ using $2}" || true; sleep "${3:-1.2}"; }

live() {
    start 1512 945 "$midnight" '{"showsExposure":false}'
    shot live-1; key I "shift down"; shot live-2-info; key f; shot live-3-falsecolor; key f
    key t; shot live-4-assistants; code 53; shot live-5-closed
    code 49 "" 3; code 48 "" 2; shot photo-1; key t; shot photo-2-assistants; code 53; key i; key h; shot photo-3-no-column; key i; key h
    key d; shot photo-4-draw; key d; code 53
    size 1100 720; shot live-6-small; code 48 "" 2; shot photo-5-small; stop
}
cull() {
    start 1512 945 "$midnight" '{}'
    key 2 "command down" 4; key i; shot grid-1-info; key i; code 124; code 36 "" 4; shot cull-1
    key t; shot cull-2-assistants; code 53; shot cull-2b-closed; key f "" 4; shot cull-3-closeups; key f
    for n in 2 3 4 5 6 7; do code 124 "" 2; shot "cull-4-photo$n"; done
    key G "shift down"; shot cull-5-grid; key c "" 3; shot cull-6-compare; key c; key d; shot cull-7-draw; key d; key z "" 2; shot cull-8-zoom; key z
    key i; key h; shot cull-9-no-column
    size 1100 720; shot cull-10-small; for n in 1 2 3 4 5; do code 123 "" 1.5; shot "cull-11-small$n"; done
    key i; key h; shot cull-12-small-column; stop
}
card() {
    start 1512 945 "$light" '{"showsExposure":true}' --demo-vertical
    shot upright-1; key f; shot upright-2-falsecolor; key f; size 1100 720; shot upright-3-small; size 1512 945
    code 49 "" 3; code 48 "" 2; shot upright-4-photo; code 48
    key i "{shift down, command down}" 5; key v "" 4; shot card-1; key t; shot card-2-assistants; stop
}
title() {
    start 1512 945 "$midnight" '{}' --title-bar
    shot title-1-live; code 49 "" 3; code 48 "" 2; shot title-2-photo; code 48; size 1100 720; shot title-3-small; size 1512 945
    key 2 "command down" 4; code 124; code 36 "" 4; shot title-4-cull; code 124 "" 2; shot title-5-cull; code 124 "" 2; shot title-6-cull; code 124; code 124 "" 3; shot title-7-cull; stop
}
small() {
    start 1100 720 "$midnight" '{"showsExposure":true}'
    shot small-1-live; key f; shot small-2-falsecolor; key f; key t; shot small-3-assistants; code 53
    code 49 "" 3; code 48 "" 2; shot small-4-photo; key i; key h; shot small-5-wide; key i; key h; code 48
    key 2 "command down" 4; code 124; code 36 "" 4; shot small-6-cull; code 124 "" 2; shot small-7-cull; code 124 "" 2; shot small-8-cull; key c "" 3; shot small-9-compare; key c
    /tmp/click 734 366; sleep 2; shot small-10-click; stop
    start 1100 720 "$light" '{"showsExposure":true}' --demo-vertical
    shot small-11-upright; key f; shot small-12-upright; key f; code 49 "" 3; code 48 "" 2; shot small-13-upright; stop
    start 1512 945 "$midnight" '{"showsExposure":true}'; key 2 "command down" 4; code 124; code 36 "" 4; read -r x y <<< "$(osascript -e "tell application \"System Events\" to tell (first process whose unix id is $app) to get position of window 1" | tr ',' ' ')"
    /tmp/click $((x + 1125)) $((y + 230)); sleep 2; shot chevron-1; stop
}
front() { osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $app) to true" || true; sleep 1; }
fresh() { # <look> <arguments...>: a new user, with the simulated camera
    local look=$1; shift
    defaults delete app.clickstop.tryout 2> /dev/null; defaults write app.clickstop.tryout look -data "$(hex "$look")"
    rm -rf "$TMPDIR/Clickstop demo"
    dist/Clickstop.app/Contents/MacOS/Clickstop --demo "$@" 2>> "$out/errors.txt" & app=$!; sleep 6; front
}
nocamera() {
    defaults delete app.clickstop.Clickstop 2> /dev/null
    dist/Clickstop.app/Contents/MacOS/Clickstop 2>> "$out/errors.txt" & app=$!
    sleep 5; front; shot a1-start; size 1100 720; sleep 6; shot a2-late-small; key n "command down" 2; shot a3-new-shoot; stop
}
newuser() { # <name> <look>
    fresh "$2"; shot "$1-1-name"; key "Winter Dinner"; code 36 "" 3; size 1512 945; shot "$1-3-simple"
    osascript -e 'tell application "System Events" to keystroke " "'
    for n in 1 2 3 4 5; do screencapture -x -o -t jpg -l "$(/tmp/window $app)" "$out/$1-4-shot$n.jpg"; sleep 0.4; done; sleep 3; shot "$1-5-after"
    key a "{option down, command down}" 2; shot "$1-6-all"; key x "shift down" 2; shot "$1-7-chooser"; code 53
    key a "{option down, command down}" 2; key x "shift down" 2; shot "$1-8-chooser-simple"; code 53
    size 1100 720; shot "$1-9-small"; size 1512 945
    code 48 "" 2; key e "command down" 2; shot "$1-10-export"; code 53; code 48
    key 2 "command down" 4; code 124; key e "command down" 2; shot "$1-11-export-grid"; code 53; code 36 "" 3; key p; shot "$1-12-cull"
    key 1 "command down" 3; key n "command down" 2; shot "$1-13-second-shoot"
    code 53; key , "command down" 3; shot "$1-14-settings"; stop
}
naming() {
    fresh "$midnight"; key "Winter"; shot n1-half; sleep 4; shot n2-row; key " Dinner"; shot n3-whole; code 36 "" 3; shot n4-started; stop
    fresh "$midnight"; sleep 8; shot n5-late; key "Winter Dinner"; shot n6-typed; code 36 "" 3; shot n7-started; stop
}
panels() {
    fresh "$midnight"; code 36 "" 3
    key q "" 2; shot s1-series; code 53
    key o "{shift down, command down}" 2; shot s2-onset; code 53
    osascript -e "tell application \"System Events\" to tell (first process whose unix id is $app) to click menu item \"Share with the Client…\" of menu 1 of menu bar item \"View\" of menu bar 1" 2>> "$out/errors.txt" || true
    sleep 2; shot s3-client; code 53
    size 1100 720; key q "" 2; shot s4-series-small; code 53; size 1512 945
    key a "{option down, command down}" 2; key q "" 2; shot s5-series-all; code 53; key o "{shift down, command down}" 2; shot s6-onset-all; stop
}
arrows() { # <name> <keyboard navigation: 0 or 2>
    defaults write -g AppleKeyboardUIMode -int "$2"
    fresh "$light"; code 36 "" 3; code 49 "" 5; code 125 "command down" 2; key e "command down" 2
    shot "$1-0-open"; code 48; shot "$1-1-tab"; code 48; shot "$1-2-tab"; code 125 "" 0.6; shot "$1-3-down"; code 48; shot "$1-4-tab"
    code 48 "shift down"; shot "$1-5-back"; code 48 "shift down"; code 125 "" 0.8; shot "$1-6-back-down"; code 48; shot "$1-7-tab"
    code 48 "shift down"; code 126 "" 0.8; shot "$1-8-back-up"; code 48; shot "$1-9-tab"; code 48 "shift down"; code 48 "shift down"; code 124 "" 0.5; shot "$1-a-top-right"
    code 48 "shift down"; shot "$1-b-back"; code 48; shot "$1-c-tab"; code 36 "" 3; shot "$1-d-return"; stop
}
keys() { arrows on 2; arrows off 0; }
dark() { newuser dark "$midnight"; }
light() { newuser light "$light"; }
folder() {
    fresh "$midnight"; code 36 "" 3; code 49 "" 5
    mkdir -p /tmp/client; defaults write app.clickstop.tryout exportTarget Folder; defaults write app.clickstop.tryout exportFolder /tmp/client
    code 48 "" 2; key e "command down" 2; shot e1-sheet; key "A Name"; code 36 "" 3; shot e3-panel; code 36 "" 4; shot e4-done
    ls -l /tmp/client > "$out/client.txt"; for f in /tmp/client/*; do sips -g all "$f" >> "$out/client.txt"; done
    key e "command down" 2; shot e5-again; code 53; stop
}
practice() { fresh "$midnight" --practice --tour products; sleep 3; shot p1; stop; }
for scene in "$@"; do "$scene"; done
