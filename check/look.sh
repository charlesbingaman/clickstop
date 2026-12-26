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
edit() {
    begin 1512 945 '{"appearance":"Dark"}'; code 49 "" 3; code 48 "" 2; box; shot edit-0-empty; say "a stop brighter"; shot edit-1; say "2/3 stop brighter, a bit warmer and tint +10"; shot edit-2; code 36 "" 2; shot edit-3-done
    box; say "crop to 4x5"; shot edit-4; code 36 "" 2; shot edit-5-crop; code 36 "" 1.5; shot edit-6; box; say "5600 kelvin"; shot edit-7-kelvin; say "?"; shot edit-8-all; say "remove all adjustments"; code 36 "" 1.5; shot edit-9; stop
    begin 1512 945 "$light"; key 2 "command down" 3; key a "command down" 1; box; say "4 stars"; shot grid-1; code 36 "" 2; shot grid-2; box; say "photos from the last 30 days"; shot grid-3; code 36 "" 2; shot grid-4; stop
}
full() { osascript -e "tell application \"System Events\" to tell (first process whose unix id is $app) to set value of attribute \"AXFullScreen\" of window 1 to $1" >> "$out/errors.txt" 2>&1; sleep 4; }
tap() { local p; p=$(osascript -e "tell application \"System Events\" to tell (first process whose unix id is $app) to get position of window 1" | tr -d ' '); /tmp/click $((${p%,*} + $1)) $((${p#*,} + $2)); sleep 1.2; }
widths() { for w in 1100 1200 1300 1400 1500 1600 1800; do size $w 800; shot "$1-$w"; done; }
bar() {
    begin 1512 900 '{"appearance":"Dark"}'; shot bar-0; tap 870 26; shot bar-1-open; tap 300 400; shot bar-1-closed; box; key "f4, iso 800"; shot bar-2-typed; code 36 "" 1.5; shot bar-3-done
    box; key "aperture"; code 36; shot bar-4-scope; code 53; code 53
    code 49 "" 3; code 48 "" 2; box; key "a stop brighter"; shot bar-5-photo; code 53
    key 2 "command down" 4; shot bar-6-library; box; key "4 stars"; shot bar-7-library; code 53; code 36 "" 3; shot bar-8-culling; box; shot bar-9-culling; code 53; code 53
    key 1 "command down" 3; full true; shot bar-10-full; box; key "f8"; shot bar-11-full; code 53; full false; shot bar-12-back; stop
}
rest() {
    begin 1512 900 "$light"; widths light; box; shot light-open; key 2 "command down" 4; widths library; stop
    begin 1512 900 "$midnight"; shot black-0; box; key "warmer"; shot black-1; code 53; key i "{option down, command down}" 2; shot black-2-inspector; box; shot black-3-inspector; stop
    start 1512 900 '{"appearance":"Dark"}' '{"showsAllControls":false}'; widths simple; box; shot simple-open; stop
    dist/Clickstop.app/Contents/MacOS/Clickstop --library /tmp/library 2>> "$out/errors.txt" & app=$!; sleep 8; osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $app) to true"; sleep 1; code 53; size 1600 900; shot none-1; box; shot none-2; code 53; size 1140 800; shot none-3; stop
    begin 1512 900 '{"appearance":"Dark"}' --tour products --step type; sleep 3; shot tour-1; box; shot tour-2; stop
}
last() {
    begin 1512 900 "$light"; for w in 1100 1200 1300 1400 1512 1600; do size $w 800; shot "n-$w"; done
    code 49 "" 3; code 48 "" 2; shot photo; key 2 "command down" 4; code 36 "" 3; shot culling-1; for w in 1100 1200 1300 1600; do size $w 800; shot "c-$w"; done; box; key "4 stars"; shot culling-2; stop
}
ask() {
    begin 1512 900 '{"appearance":"Dark"}'; box; key "why is my live view black"; shot ask-1; key a "command down" 0.3; key "f8, iso 200 and dim the lights" "" 1; shot ask-2-part; key a "command down" 0.3; key "f8 and focus stack 20 photos with the red filter" "" 1; shot ask-3-setup; code 36 "" 2; shot ask-4-setup; code 53; code 53
    box; key "how do i order a pizza"; shot ask-5-none; key a "command down" 0.3; key "how do i get my photos into lightroom" "" 1; shot ask-6; code 36 "" 3; shot ask-7-page; key f "command down" 1; key "what do the red areas on the picture mean"; shot ask-8-help; code 125; code 125; shot ask-9-help; stop
    begin 1300 800 "$light"; box; key "how do i crop a photo"; shot ask-light; code 36 "" 3; shot ask-light-page; osascript -e "tell application \"System Events\" to tell (first process whose unix id is $app) to click menu bar item \"Help\" of menu bar 1"; sleep 1; key "how do i order a pizza"; shot help-menu-0; key a "command down" 0.3; key "why is my picture so slow to arrive"; sleep 1; shot help-menu; stop
}
for scene in "$@"; do "$scene"; done
