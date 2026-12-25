#!/bin/bash
look=$1
mkdir -p shots; rm -f shots/*
defaults write app.opentether.tryout look -data "$(printf '%s' '{"appearance":"'"$2"'","tint":{"umber":{}}}' | xxd -p | tr -d '\n')"
DYLD_INSERT_LIBRARIES=$PWD/probe.dylib dist/Clickstop.app/Contents/MacOS/Clickstop --demo 2>> shots/probe.txt &
app=$!
tell() { printf '%s' "$1" > /tmp/probe.new; mv /tmp/probe.new /tmp/probe; sleep "${2:-1}"; }
hand() { [ -f "$1" ] && { echo "PICTURE shots/$look-$(basename $1)"; base64 -i "$1" | fold -w 180; echo; echo "PICTURE end"; }; }
film() {
  tell "where $1" 1; cat /tmp/rects
  place=$(sed -n 1p /tmp/rects); modes=$(sed -n 2p /tmp/rects)
  screencapture -v -V 17 -x "/tmp/$1.mov" & film=$!
  sleep 2.5
  tell "key 2" 2; tell "key 1" 2; tell "click 0 0.75" 2; tell "click 0 0.25" 2; tell "click 1 0.3" 2; tell "click 1 0.9" 2
  wait $film; ls -la "/tmp/$1.mov"
  ./frames "/tmp/$1.mov" "shots/$1-place.jpg" $place
  [ -n "$modes" ] && ./frames "/tmp/$1.mov" "shots/$1-modes.jpg" $modes
  screencapture -x -t jpg "/tmp/$1.jpg"; sips -Z 1400 "/tmp/$1.jpg" --out "shots/$1-screen.jpg" > /dev/null
}
sleep 7
osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $app) to true" || true
sleep 1
osascript -e 'tell application "System Events" to key code 53' || true
sleep 2
film window
tell full 5
film full
tell "where after" 1
tell full 5
tell "where window-again" 1
kill $app; sleep 1; kill -9 $app 2> /dev/null
cat shots/probe.txt | grep PROBE
for each in shots/*.jpg; do hand "$each"; done
true
