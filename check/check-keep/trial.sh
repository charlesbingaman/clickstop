#!/bin/bash
out=$PWD/shots; app=dist/Clickstop.app/Contents/MacOS/Clickstop
shot() { screencapture -x -o -t png -l "$(/tmp/window $pid)" /tmp/w.png; sips -s format jpeg -s formatOptions 82 /tmp/w.png --out "$out/$1.jpg" > /dev/null; kill -0 $pid || echo "GONE at $1"; }
full() { screencapture -x -t png /tmp/s.png; sips -s format jpeg -s formatOptions 82 /tmp/s.png --out "$out/$1.jpg" > /dev/null; }
start() { defaults delete app.clickstop.tryout 2> /dev/null; defaults write app.clickstop.tryout look -data "$(printf '%s' "$1" | xxd -p | tr -d '\n')"; shift
  $app --demo "$@" 2>> $out/errors.txt & pid=$!; sleep 7; osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true"; osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pid) to set size of window 1 to {${W:-1512}, ${H:-945}}"; sleep 2; }
menu() { osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pid) to click menu bar item 2 of menu bar 1"; sleep 1.5; full "$1"; osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pid) to get name of every menu item of menu 1 of menu bar item 2 of menu bar 1"; osascript -e 'tell application "System Events" to key code 53'; sleep 1; }
stop() { kill $pid; sleep 1; kill -9 $pid 2> /dev/null; }
dark='{"appearance":"Black"}'; light='{"appearance":"Light"}'
start "$dark" --trial new; shot 1-new; menu 1-new-menu
/tmp/ax $pid press "Start Free Trial"; sleep 6; full 2-started; stop
W=1100 H=720 start "$light" --trial new; shot 3-new-small-light; stop
start "$light" --trial over; shot 4-over-light; menu 4-over-menu
osascript -e 'tell application "System Events" to keystroke "i" using {command down, shift down}'; sleep 4; shot 5-over-import; stop
start "$dark" --trial over --card "$PWD/check/card"; sleep 3; shot 6-over-card
/tmp/ax $pid press "Unlock"; sleep 2; full 7-window; /tmp/ax $pid list | grep AXButton | head -30; stop
start "$dark" --trial new --card "$PWD/check/card"; sleep 3; shot 8-new-card; stop
start "$dark" --trial running; full 9-running; menu 9-running-menu; stop
start "$dark" --trial offline; shot 10-offline; stop
true
