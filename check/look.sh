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
say() { key a "command down" 0.3; key "$1" "" 0.9; }
live() {
    begin 1512 945 "$midnight"
    box; shot live-1-empty; key "?"; shot live-2-all; code 125; for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do code 125 "" 0.1; done; shot live-3-down
    say "? crop"; shot live-4-crop; say "red peaking, square crop, zebra 90% and histogram at the bottom right"; shot live-5-sentence; code 36 "" 1.5; shot live-6-done
    box; say "lock the focus"; shot live-7-guess; say "don't take a photo"; shot live-8-dont; say "raw plus jpeg, burst mode, 1 stop brighter"; shot live-9-camera; code 36 "" 1.5; shot live-10-done
    box; shot live-11-recent; say "how much battery is left"; shot live-12-battery; code 36 "" 1; shot live-13-told
    box; say "clean view"; code 36 "" 1.5; shot live-14-clean; box; say "don't show new photos large and hide histogram"; shot live-15-off; say "photos from today over iso 200"; shot live-16-find; code 36 "" 3; shot live-17-found
    box; say "4 stars"; shot live-18-unselected; code 36 "" 1.5; shot live-19-unselected; stop
}
small() {
    start 1512 945 "$light" '{"showsExposure":false,"showsAllControls":false,"beganSimple":true}'; shot small-0; box; shot small-1-empty; say "all controls"; shot small-2-controls; stop
    start 1100 720 "$light" '{"showsExposure":false,"showsAllControls":false,"beganSimple":true}'; shot small-3-narrow; box; key "?"; shot small-4-all; say "save setup as Table"; shot small-5-setup; code 36 "" 1.5; shot small-6-saved; stop
    start 1512 945 "$light" '{"showsExposure":false}' --practice --tour products --step type; shot tour-1; box; key "f4, iso 800"; shot tour-2; code 36 "" 2; shot tour-3; stop
}
for scene in "$@"; do "$scene"; done
