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
start "$dark" --trial running; shot 01-trial-running
for n in 1 2 3; do code 49 4; done; shot 02-trial-photos; stop
defaults delete app.clickstop.tryout access 2> /dev/null
again "$dark" --trial over; shot 10-free-dark
code 49 1.6; shot 11-free-new-photo; sleep 3; shot 12-free-after
for m in Clickstop View Camera Photo File Window; do bar "20-menu-$m" "$m"; done
osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pid) to get name of every menu bar item of menu bar 1"
key i "{command down, shift down}" 2; full 21-offer; /tmp/ax $pid list | grep -E "AXButton|AXPopUp|AXMenuButton" | sort | uniq -c | head -90 > $out/buttons.txt
key w "command down"; key 2 "command down" 4; shot 30-library; stop
again "$light" --trial over; shot 40-free-light; key k "command down" 1; key "series" "" 2; full 41-bar-series; code 53; code 53
key 2 "command down" 4; shot 42-library-light; key 1 "command down" 2; key , "command down" 3; full 43-settings; stop
W=1100 H=720 again "$light" --trial over; shot 50-small-light; stop
start "$dark" --trial over; key 2 "command down" 4; shot 60-empty-library; key a "{command down, option down}" 2; key 1 "command down" 2; shot 61-all-controls; stop
start "$light" --trial bought; shot 70-bought; stop
true
