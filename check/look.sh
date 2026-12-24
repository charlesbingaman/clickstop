#!/bin/bash
# look.sh <folder for the pictures> <scenes...>
out=$1; shift; mkdir -p "$out"
midnight='{"appearance":"Black","tint":{"midnight":{}}}'; light='{"appearance":"Light"}'
hex() { printf '%s' "$1" | xxd -p | tr -d '\n'; }
start() { # <width> <height> <look> <screen> <arguments...>
    local w=$1 h=$2 look=$3 screen=$4; shift 4
    defaults delete app.opentether.tryout 2> /dev/null
    defaults write app.opentether.tryout look -data "$(hex "$look")"; defaults write app.opentether.tryout screen -data "$(hex "$screen")"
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
place() { read -r x y <<< "$(osascript -e "tell application \"System Events\" to tell (first process whose unix id is $app) to get position of window 1" | tr ',' ' ')"; }
focus() {
    for name in dot.viewfinder target dot.scope; do
        start 1512 945 "$midnight" '{"showsExposure":false}' --focus-symbol "$name"; key t; shot "focus-$name-live"
        if [ "$name" = dot.viewfinder ]; then code 53; place; /tmp/click $((x + 1276)) $((y + 732)); sleep 2; shot focus-area; code 53; key k; shot focus-controls; code 53; code 49 "" 3; code 48 "" 2; key t; shot focus-photo; fi
        stop
    done
    start 1512 945 "$light" '{"showsExposure":false}'; key t; shot focus-light; stop
    start 1512 945 "$midnight" '{"showsExposure":true}'; key 2 "command down" 4; code 124; code 36 "" 4; key t; shot focus-cull; stop
}
for scene in "$@"; do "$scene"; done
