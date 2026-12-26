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

raws() {
    start 1512 945 "$midnight" '{}'
    sleep 8; key 2 "command down" 4; key 2 "command down" 4; code 124; code 36 "" 5; key v "" 5; shot r1-open
    for n in 1 2 3; do key "]" "" 0.1; done; sleep 1; shot r2-one-stop
    for n in 1 2 3 4 5 6 7 8 9; do key "[" "" 0.1; done; sleep 1; shot r3-two-stops-down
    for n in 1 2 3 4 5 6; do key "]" "" 0.1; done; for n in 1 2 3 4 5 6 7 8; do key "}" "" 0.1; done; sleep 1; shot r4-warmer
    key o "" 2; shot r5-original; key o; key c "" 4; shot r6-compare; key c; key z "" 4; shot r7-zoom; key z
    for n in 2 3; do code 124 "" 6; shot "r8-photo$n"; key "]" "" 0.1; key "]" "" 1.5; shot "r9-photo$n-brighter"; done
    key e "command down" 3; shot r10-export; code 53
    size 1100 720; shot r11-small; stop
}
adjust() {
    start 1512 945 "$midnight" '{}'
    key 2 "command down" 4; code 124; code 36 "" 4; key v "" 2; shot a1-open
    for n in 1 2 3 4 5 6 7 8; do key "]" "" 0.1; done; for n in 1 2 3 4 5 6 7 8 9 10; do key "}" "" 0.1; done; sleep 1.5; shot a2-brighter
    key o "" 2; shot a3-original; key o
    key C "shift down" 2; shot a4-crop; key x; for n in 1 2 3 4 5 6 7 8; do key "-" "" 0.1; done; code 124 "shift down"; shot a5-crop-smaller
    code 36 "" 2; shot a6-cropped; key z "" 2; shot a7-zoom; key z; key c "" 3; shot a8-compare; key c
    for n in 2 3 4 5; do code 124 "" 2; shot "a9-photo$n"; done
    key C "shift down" 2; shot a10-crop-upright; code 53; shot a11-closed
    code 53 "" 3; shot a12-grid
    size 1100 720; code 36 "" 3; shot a13-small; key C "shift down" 2; shot a14-small-crop; code 53; key i; key h; shot a15-only; stop
}
beside() {
    start 1512 945 "$midnight" '{}'
    code 49 "" 3; code 48 "" 2; key v "" 2; shot b1-photo; for n in 1 2 3 4 5; do key "]" "" 0.1; done; sleep 1; shot b2-brighter; key C "shift down" 2; shot b3-crop; code 36 "" 2
    size 1100 720; shot b4-small; stop
}
bright() {
    start 1512 945 "$light" '{}'
    key 2 "command down" 4; code 124; code 124; code 36 "" 4; key v "" 2; for n in 1 2 3 4 5; do key "[" "" 0.1; done; sleep 1; shot c1-light; key C "shift down" 2; shot c2-light-crop; stop
}
for scene in "$@"; do "$scene"; done
