#!/bin/bash
# look.sh <name> <json of the look>
name=$1; json=$2; mkdir -p shots
defaults write app.opentether.tryout look -data "$(printf '%s' "$json" | xxd -p | tr -d '\n')"
DYLD_INSERT_LIBRARIES=$PWD/probe.dylib dist/Clickstop.app/Contents/MacOS/Clickstop --demo 2>> shots/probe.txt &
app=$!
shot() { screencapture -x -t png /tmp/s.png; sips -Z 1600 -s format jpeg -s formatOptions 85 /tmp/s.png --out "shots/$name-$1.jpg" > /dev/null; }
tell() { printf '%s' "$1" > /tmp/probe.new; mv /tmp/probe.new /tmp/probe; sleep "${2:-1}"; }
key() { osascript -e "tell application \"System Events\" to $1" || true; sleep "${2:-1}"; }
sleep 6
osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $app) to true" || true
sleep 1; key 'key code 53' 2
echo "PROBE ##### $name" >> shots/probe.txt
key 'click menu item "Take Photo" of menu 1 of menu bar item "Camera" of menu bar 1 of process "Clickstop"' 3
shot 1-window; tell "window"
key 'key code 123' 3; shot 2-photo
tell full 5; tell "full screen"; shot 3-full
if [ "$name" = black-midnight ]; then tell "ground off" 1; shot 3b-full-before; tell "ground on" 1; fi
key 'keystroke "2" using command down' 4; shot 4-full-library; tell "full library"
tell "mouse top" 3; shot 5-full-menu; tell "mouse down" 2
key 'keystroke "1" using command down' 3; shot 6-full-back; tell "full back"
tell full 5; shot 7-window-again; tell "window again"
kill $app; sleep 1; kill -9 $app 2> /dev/null; true
