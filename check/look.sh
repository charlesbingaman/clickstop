#!/bin/bash
# look.sh <folder for the pictures> <scenes...>
out=$1; shift; mkdir -p "$out"
midnight='{"appearance":"Black","tint":{"midnight":{}}}'; light='{"appearance":"Light"}'
hex() { printf '%s' "$1" | xxd -p | tr -d '\n'; }
start() { # <width> <height> <look> <screen> <arguments...>
    local w=$1 h=$2 look=$3 screen=$4; shift 4
    defaults delete app.clickstop.tryout 2> /dev/null
    defaults write app.clickstop.tryout look -data "$(hex "$look")"; defaults write app.clickstop.tryout screen -data "$(hex "$screen")"
    rm -rf /tmp/library "$TMPDIR/Clickstop demo"; cp -R "$LIB" /tmp/library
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

open_first() { key 2 "command down" 4; code 124; code 36 "" 4; }
stack() {
    export LIB=/tmp/libs/stack; start 1512 945 "$midnight" '{}'; open_first; shot stack-1-photo
    key M "shift down" 0.6; shot stack-2-growing; sleep 5; shot stack-3-done; read -r x y <<< "$(osascript -e "tell application \"System Events\" to tell (first process whose unix id is $app) to get position of window 1" | tr ',' ' ')"; echo "window $x $y" >> "$out/build.txt"
    key z "" 2; shot stack-4-zoom; key z; key p "" 1; shot stack-5-marked; code 53; shot stack-6-back; size 1100 720; key M "shift down" 6; shot stack-7-small; stop
}
gaps() { export LIB=/tmp/libs/gaps; start 1512 945 "$light" '{}'; open_first; key M "shift down" 6; shot gaps-1; stop; }
night() { export LIB=/tmp/libs/night; start 1512 945 "$midnight" '{}'; open_first; shot night-1-photo; key M "shift down" 6; shot night-2-done; stop; }
live() { export LIB=/tmp/libs/night; start 1512 945 "$midnight" '{"showsExposure":true}'; code 49 "" 3; code 49 "" 3; code 48 "" 2; shot live-1; key M "shift down" 5; shot live-2; code 53; code 48; shot live-3; stop; }
click_at() { read -r x y <<< "$(osascript -e "tell application \"System Events\" to tell (first process whose unix id is $app) to get position of window 1" | tr ',' ' ')"; /tmp/click $((x + $1)) $((y + $2)); sleep 2; }
maps() { export LIB=/tmp/libs/stack; start 1512 945 "$midnight" '{}'; open_first; key M "shift down" 5; click_at 638 749; shot map-1-stack; click_at 720 749; shot map-2-saved; find /tmp/library -name "*preview*" >> "$out/build.txt"; stop
    export LIB=/tmp/libs/night; start 1512 945 "$midnight" '{}'; open_first; key M "shift down" 5; shot map-3-hdr; click_at 638 749; shot map-4-hdr; stop; }
big() { export LIB=/tmp/libs/big; start 1512 945 "$midnight" '{}'; open_first; key M "shift down" 0; for n in 1 2 3 4 5 6 7 8; do date +%s.%N >> "$out/build.txt"; ps -o rss= -p $app >> "$out/build.txt"; screencapture -x -t jpg "$out/big-$n.jpg"; sleep 0.7; done; stop; }
speak() { export LIB=/tmp/libs/$2; start 1100 720 "$midnight" '{}' -AppleLanguages "($1)"; open_first; key M "shift down" 6; shot lang-$1-$2; stop; }
languages() { for l in de fr es it ja; do speak $l stack; speak $l gaps; done; speak de night; speak fr night; }
free() { export LIB=/tmp/libs/stack; start 1512 945 "$midnight" '{}' --trial over; open_first; shot free-1-star; key M "shift down" 4; shot free-2-offer; stop; }
walk() { export LIB=/tmp/libs/stack; start 1512 945 "$midnight" '{}'; open_first; key M "shift down" 6; shot walk-0; click_at 620 749; for n in 1 2 3; do code 48 "" 0.6; shot walk-$n; done; stop; }
for scene in "$@"; do "$scene"; done
