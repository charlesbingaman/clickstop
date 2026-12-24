#!/bin/bash
# Starts an app that was built with make-app.sh with the simulated camera, and controls it with AppleScript as a photographer would.
# macOS asks once whether the terminal may control Clickstop. Quit other copies of Clickstop first: a script reaches only one.
set -euo pipefail
cd "$(dirname "$0")/.."
app=$(cd "${1:-dist/Clickstop.app}" && pwd)
faults=0
tell() { osascript -e "tell application \"$app\"" -e "$1" -e "end tell" 2>&1; }
# expect "what it is" "script" "pattern for its answer"
expect() {
    local answer; answer=$(tell "$2") || true
    # shellcheck disable=SC2053
    if [[ $answer == $3 ]]; then echo "✓ $1: ${answer:-done}"; else echo "✘ $1: \"$answer\" instead of \"$3\""; faults=$((faults + 1)); fi
}
open -n "$app" --args --demo
for _ in $(seq 60); do pgrep -f "$app/Contents/MacOS/Clickstop --demo" > /dev/null && break; sleep 0.5; done
name="Script $(date +%H%M%S)"
expect "is there" 'name' 'Clickstop'
expect "waits for the camera" 'take photo without focusing
    camera connected' 'true'
expect "camera" 'camera name' 'Demo*'
expect "battery" 'battery level' '[0-9]*'
expect "room on the card" 'photos remaining' '[0-9]*'
expect "starts a shoot" "start shoot \"$name\" in set \"Green\"" "*Green*"
expect "name of the shoot" 'shoot name & "/" & set name' "$name/Green"
expect "folder" 'POSIX path of (shoot folder as alias)' "*$name/Green*"
expect "sets the aperture and waits" 'set aperture to "8"
    aperture' 'f/8*'
expect "sets the shutter speed" 'set shutter speed to "1/125"
    shutter speed' '1/125'
expect "sets the ISO" 'set ISO to "400"
    ISO' '400'
expect "refuses what the camera does not have" 'set aperture to "3000"' '*no aperture*'
expect "sets anything else" 'change setting white balance setting to "Daylight"' 'Daylight'
expect "lists values" '(count of (list values aperture setting)) > 5' 'true'
expect "brighter" 'adjust exposure 1 using aperture setting' 'Aperture f/5.6'
expect "takes a photo" 'name of (take photo without focusing)' '*'"$name"'*'
expect "its file" 'set lastPhoto to take photo without focusing
    POSIX path of (file of lastPhoto as alias)' "*$name/Green/*"
expect "counts photos" 'count photos' '2'
expect "marks a photo" 'set stars of newest photo to 5
    set flag of newest photo to picked
    set color label of photo 1 to red label
    {stars, flag, color label} of newest photo' '5, picked, red label'
expect "refuses six stars" 'set stars of newest photo to 6' '*0 to 5*'
expect "finds photos" 'count (photos whose flag is picked)' '1'
expect "finds photos by stars" 'name of (photos whose stars is 5)' '*'"$name"'*'
expect "a photo by its id" 'set lastId to id of newest photo
    name of photo id lastId' '*'"$name"'*'
expect "next set" 'next set' '?*'
expect "next set by name" 'next set "Blue"' 'Blue'
expect "exposures as in the manual" 'repeat with speed in {"1/60", "1/125"}
        set shutter speed to speed
        set lastPhoto to take photo without focusing
    end repeat
    set flag of lastPhoto to picked
    flag of lastPhoto' 'picked'
expect "a set has its photos" 'count (photos whose set name is "Blue")' '2'
expect "starts a series" 'start series shots 2 interval 0.5
    series running' 'true'
sleep 4
expect "series ended" 'series running' 'false'
expect "photos of the series" 'count photos' '6'
expect "stops a series" 'start series shots 0 interval 1
    stop series
    delay 3
    series running' 'false'
expect "names of commands" '(count of command names) > 40' 'true'
expect "refuses an unknown command" 'do command "Fly"' '*no command*'
expect "movie" 'start movie
    delay 1
    set wasRecording to recording
    stop movie
    {wasRecording, recording}' 'true, false'
expect "quits" 'quit' ''
[ $faults = 0 ] || { echo "$faults did not work" >&2; exit 1; }
