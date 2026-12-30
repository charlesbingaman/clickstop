#!/bin/bash
out=$PWD/shots; app=dist/Clickstop.app/Contents/MacOS/Clickstop
shot() { screencapture -x -o -t png -l "$(/tmp/window $pid)" /tmp/w.png; sips -s format jpeg -s formatOptions 82 /tmp/w.png --out "$out/$1.jpg" > /dev/null; kill -0 $pid || echo "GONE at $1"; }
full() { screencapture -x -t png /tmp/s.png; sips -s format jpeg -s formatOptions 82 /tmp/s.png --out "$out/$1.jpg" > /dev/null; }
start() { defaults delete app.clickstop.tryout 2> /dev/null; defaults write app.clickstop.tryout look -data "$(printf '%s' "$1" | xxd -p | tr -d '\n')"; shift
  $app --demo "$@" 2>> $out/errors.txt & pid=$!; sleep 7; osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true"; osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pid) to set size of window 1 to {${W:-1512}, ${H:-945}}"; sleep 2; }
menu() { osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pid) to click menu bar item 2 of menu bar 1"; sleep 1.5; full "$1"; osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pid) to get name of every menu item of menu 1 of menu bar item 2 of menu bar 1"; osascript -e 'tell application "System Events" to key code 53'; sleep 1; }
stop() { kill $pid; sleep 1; kill -9 $pid 2> /dev/null; }
dark='{"appearance":"Black"}'; light='{"appearance":"Light"}'
again() { # keeps the photos of the start before
  L=$1; shift; defaults write app.clickstop.tryout look -data "$(printf '%s' "$L" | xxd -p | tr -d '\n')"
  $app --demo "$@" 2>> $out/errors.txt & pid=$!; sleep 7; osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true"; osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pid) to set size of window 1 to {${W:-1512}, ${H:-945}}"; sleep 2; }
bar() { osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pid) to click menu bar item \"$2\" of menu bar 1"; sleep 1.5; full "$1"; osascript -e 'tell application "System Events" to key code 53'; sleep 1; }
key() { osascript -e "tell application \"System Events\" to keystroke \"$1\"${2:+ using $2}"; sleep "${3:-1.5}"; }
code() { osascript -e "tell application \"System Events\" to key code $1"; sleep "${2:-1.5}"; }
places() { osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pid) to get {role, position, size} of UI elements of UI elements of UI elements of window 1" > $out/$1.txt 2>&1; }
start "$dark" --trial running; /tmp/ax $pid press "Skip"; sleep 2
for n in 1 2 3; do code 49 4; done
key 2 "command down" 4; shot a-running; places a-running; stop
again "$dark" --trial running; sleep 1; key 2 "command down" 4; shot b-running-again; stop
defaults delete app.clickstop.tryout access 2> /dev/null
again "$dark" --trial over; key 2 "command down" 4; shot c-over; places c-over; stop
true
