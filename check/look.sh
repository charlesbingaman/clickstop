#!/bin/bash
out=$1; mkdir -p "$out"
hex() { printf '%s' "$1" | xxd -p | tr -d '\n'; }
start() { # <look> <height>
    defaults delete app.opentether.tryout 2> /dev/null
    defaults write app.opentether.tryout look -data "$(hex "$1")"
    rm -rf "$TMPDIR/Clickstop demo"
    dist/Clickstop.app/Contents/MacOS/Clickstop --demo 2>> "$out/errors.txt" & app=$!
    sleep 7
    osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $app) to true"
    sleep 1; code 53
    osascript -e "tell application \"System Events\" to tell (first process whose unix id is $app) to set size of window 1 to {1512, 945}"; sleep 1.5
}
stop() { kill "$app"; sleep 1; kill -9 "$app" 2> /dev/null; true; }
shot() { screencapture -x -t png /tmp/s.png; sips -s format jpeg -s formatOptions 85 /tmp/s.png --out "$out/$1.jpg" > /dev/null; }
key() { osascript -e "tell application \"System Events\" to keystroke \"$1\"${2:+ using $2}"; sleep "${3:-1.2}"; }
code() { osascript -e "tell application \"System Events\" to key code $1"; sleep 1; }
panel() {
    key v "{command down, shift down}"
    shot "$1-title"
    key o "{command down, shift down}" 2
    shot "$1-panel"
}
export LOOK_VOICE=1
start '{"appearance":"Black","tint":{"midnight":{}}}'; panel dark
osascript -e "tell application \"System Events\" to tell (first process whose unix id is $app) to click menu bar item \"Camera\" of menu bar 1" & sleep 3; shot menu; code 53; stop
start '{"appearance":"Light"}'; panel light; stop
export LOOK_PHRASES=1
start '{"appearance":"Black","tint":{"midnight":{}}}'; panel phrases; stop
