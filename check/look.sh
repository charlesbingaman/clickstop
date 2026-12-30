#!/bin/bash
# look.sh <folder for the pictures> <language> <scenes...>
out=$1; lang=$2; shift 2; mkdir -p "$out"
midnight='{"appearance":"Black","tint":{"midnight":{}}}'; light='{"appearance":"Light"}'
hex() { printf '%s' "$1" | xxd -p | tr -d '\n'; }
start() { # <width> <height> <look> <screen> <arguments...>
    local w=$1 h=$2 look=$3 screen=$4; shift 4
    defaults delete app.clickstop.tryout 2> /dev/null
    defaults write app.clickstop.tryout look -data "$(hex "$look")"; defaults write app.clickstop.tryout screen -data "$(hex "$screen")"
    rm -rf /tmp/library "$TMPDIR/Clickstop demo"; cp -R check/library /tmp/library
    app/Clickstop.app/Contents/MacOS/Clickstop --demo --library /tmp/library --demo-photos "$PWD/check/live" "$@" -AppleLanguages "($lang)" -AppleLocale "$lang" 2>> "$out/errors.txt" & app=$!
    sleep 6
    osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $app) to true" || true
    sleep 1; code 53; size "$w" "$h"
}
size() { osascript -e "tell application \"System Events\" to tell (first process whose unix id is $app) to set size of window 1 to {$1, $2}" || true; sleep 1.5; }
stop() { kill "$app"; sleep 1; kill -9 "$app" 2> /dev/null; true; }
shot() { screencapture -x -t png /tmp/s.png; sips -s format jpeg -s formatOptions 75 /tmp/s.png --out "$out/$lang-$1.jpg" > /dev/null; kill -0 "$app" 2> /dev/null || echo "GONE at $1" >> "$out/errors.txt"; }
key() { osascript -e "tell application \"System Events\" to keystroke \"$1\"${2:+ using $2}" || true; sleep "${3:-1.2}"; }
code() { osascript -e "tell application \"System Events\" to key code $1${2:+ using $2}" || true; sleep "${3:-1.2}"; }

main() {
    start 1512 945 "$midnight" '{"showsExposure":true}'
    shot 01-live; key k "command down" 2; shot 02-bar; key e "" 1.5; shot 03-bar-e; code 53; code 53
    key t; shot 04-assistants; code 53; key X "shift down" 2; shot 05-chooser; code 53; key s "" 2; shot 06-series; code 53
    code 49 "" 3; code 48 "" 2; key v "" 2; shot 07-photo; key e "command down" 2; shot 08-export; code 53; code 48
    key 2 "command down" 4; shot 09-library; code 124; code 36 "" 4; shot 10-cull; code 53; key 1 "command down" 2
    key n "command down" 2; shot 11-newshoot; code 53
    size 1100 720; shot 12-small-live; key t; shot 13-small-assistants; code 53; code 48 "" 2; shot 14-small-photo; code 48; key 2 "command down" 3; shot 15-small-library; stop
}
windows() {
    start 1512 945 "$light" '{}' --trial running
    for n in 2 3 4 5 6 7 8 9 10 11; do osascript -e "tell application \"System Events\" to tell (first process whose unix id is $app) to click menu bar item $n of menu bar 1" || true; sleep 1; shot "20-menu$n"; code 53 "" 0.5; done
    key , "command down" 2
    for n in 1 2 3 4 5 6 7 8 9 10 11 12; do osascript -e "tell application \"System Events\" to tell (first process whose unix id is $app) to click button $n of toolbar 1 of window 1" 2>> "$out/errors.txt" || break; sleep 1.5; shot "30-settings$n"; done
    key w "command down"; code 44 "{shift down, command down}" 3; shot 40-help; key w "command down"
    stop
}
basic() {
    start 1512 945 "$light" '{}' --trial over; sleep 1; key w "command down" 1; shot 52-basic; key , "command down" 2
    for n in 3 6 8; do osascript -e "tell application \"System Events\" to tell (first process whose unix id is $app) to click button $n of toolbar 1 of window 1" 2>> "$out/errors.txt" || true; sleep 1.5; shot "53-settings$n"; done; key w "command down" 1
    key 2 "command down" 3; shot 54-library
    osascript -e "tell application \"System Events\" to tell (first process whose unix id is $app) to click menu bar item 2 of menu bar 1"; sleep 1; shot 55-menu; code 53; osascript -e "tell application \"System Events\" to tell (first process whose unix id is $app) to click menu bar item 6 of menu bar 1"; sleep 1; shot 56-menu; code 53
    key 1 "command down" 2; size 1100 720; shot 57-small; stop
}
buy() { start 1512 945 "$light" '{}' --trial new; sleep 2; shot 50-trial; stop; start 1512 945 "$light" '{}' --trial over; sleep 2; shot 51-over; stop; }
help() {
    start 1512 945 "$light" '{}'
    osascript -e "tell application \"System Events\" to tell (first process whose unix id is $app) to get name of every menu item of menu 1 of last menu bar item of menu bar 1" >> "$out/errors.txt" 2>&1
    osascript -e "tell application \"System Events\" to tell (first process whose unix id is $app) to click menu item 1 of menu 1 of last menu bar item of menu bar 1" 2>> "$out/errors.txt" || true
    sleep 2.5; shot 41-help; code 125 "" 1.5; shot 42-help; code 125; code 125 "" 1.5; shot 43-help
    for n in 1 2 3 4 5 6 7 8 9 10; do code 125 "" 0.4; done; sleep 1; shot 44-help; for n in 1 2 3 4 5 6 7 8 9 10; do code 125 "" 0.4; done; sleep 1; shot 45-help; stop
}
first() { start 1512 945 "$midnight" '{}' --tour products; sleep 2; shot 60-tour; code 124 "" 1; for n in 1 2 3; do code 36 "" 1.5; shot 6$n-tour; done; stop; }
for scene in "$@"; do "$scene"; done
