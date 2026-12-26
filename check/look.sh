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

box() { key k "command down" 1; }
begin() { start "$1" "$2" "$3" '{"showsExposure":false}' "${@:4}"; }
live() {
    begin 1512 945 "$midnight"
    shot live-0; osascript -e "tell application \"System Events\"" -e "keystroke \"k\" using command down" -e "keystroke \"f4, 1/60\"" -e "end tell"; shot live-1-early; key a "command down" 0.3; code 51 "" 0.5; shot live-1-empty; key "focus stack, front to back, 6 photos"; shot live-2-stack; code 36 "" 1.5; shot live-3-running; sleep 9
    box; key "f8, iso 400, hide the grid"; shot live-4-sentence; code 36 "" 1; shot live-5-done
    box; shot live-6-recent; key "aperture"; shot live-7-aperture; code 36; shot live-8-values; code 125; code 125; code 36 "" 1; shot live-9-turned
    box; key "peak"; shot live-10-peak; key a "command down" 0.3; key "how do i connect over wifi"; shot live-11-question; key a "command down" 0.3; key "raw"; shot live-12-raw
    key a "command down" 0.3; key "f22"; shot live-13-refused; key a "command down" 0.3; key "f8 and make it sparkle"; shot live-14-unclear
    key a "command down" 0.3; key "histogram"; code 36 "shift down" 1; shot live-15-stays; code 53
    key 2 "command down" 4; box; key "photos with 4 stars or more"; shot library-1; code 36 "" 2; shot library-2; stop
}
small() {
    begin 1100 720 "$light"; shot small-0; box; shot small-1-empty; key "s"; shot small-2-many; key "eries"; code 125; code 125; shot small-3-down; code 53
    box; key "f9000"; shot small-4-nothing; key a "command down" 0.3; key "new shoot called Autumn menu"; shot small-5-shoot; code 36 "" 1; shot small-6-shoot; stop
    begin 1512 945 "$light" --demo-vertical; box; key "white balance"; shot upright-1; code 36; shot upright-2; code 53; code 53; shot upright-3; stop
    begin 1512 945 '{"appearance":"Dark"}'; code 49 "" 3; code 48 "" 2; box; key "4 stars and next photo"; shot photo-1; code 36 "" 1.5; shot photo-2; box; key "timelapse"; shot photo-3; code 36 "" 1.5; shot photo-4-panel; stop
}
for scene in "$@"; do "$scene"; done
