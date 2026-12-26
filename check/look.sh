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
keys() {
    begin 1512 945 '{"appearance":"Dark"}'; sleep 2; code 53; code 53; code 49 "" 3
    key "?" "" 2; shot keys-1-live; key 2 "command down" 3; shot keys-2-library
    key f "command down" 1; key "cmd e" "" 1; shot keys-3-typed; key a "command down" 0.3; key i "{shift down, command down}" 1.5; shot keys-4-pressed
    key a "command down" 0.3; key "focus" "" 1; shot keys-5-name; key a "command down" 0.3; key "purple" "" 1; shot keys-6-none; key a "command down" 0.3; key "xyzzy" "" 1; shot keys-7-nothing
    key a "command down" 0.3; code 51 "" 1; code 53 "" 1; shot keys-8-cleared; key i "{shift down, command down}" 4; shot keys-9-import; code 53
    defaults write app.clickstop.tryout settingsPane -string Shortcuts; key , "command down" 3; shot keys-10-settings; stop
    begin 1100 720 "$light"; code 49 "" 3; code 48 "" 2; key "?" "" 2; shot keys-11-photo-light; stop
}
for scene in "$@"; do "$scene"; done
