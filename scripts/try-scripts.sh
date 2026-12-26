#!/bin/bash
# Controls a copy of an app that was built with make-app.sh with AppleScript, as a photographer would, on the simulated camera.
# macOS asks once whether the terminal may control "Clickstop Test".
set -euo pipefail
cd "$(dirname "$0")/.."
app=$PWD/dist/Clickstop\ Test.app
rm -rf "$app"
cp -R "${1:-dist/Clickstop.app}" "$app"
name_of() { /usr/libexec/PlistBuddy -c "Set CFBundleIdentifier app.clickstop.AutomationTest" -c "Set CFBundleName Clickstop Test" "$app/Contents/Info.plist"; }
rights=()
if codesign -d --entitlements - "$app" 2> /dev/null | grep -q app-sandbox; then
    # The sandbox takes no program behind a shell script, so nothing keeps this copy from starting without --demo.
    [ -n "${CI:-}" ] || { echo "In the sandbox only on GitHub's machines, which have no camera." >&2; exit 1; }
    echo "In the sandbox"
    program=$app/Contents/MacOS/Clickstop
    rights=(--entitlements scripts/store/Clickstop.entitlements)
    name_of
else
    # A script starts an app again that has quit, and then without --demo, which would take over a real camera. So the copy has an
    # identity of its own and cannot be started in any other way.
    program="$app/Contents/MacOS/Clickstop Demo"
    mv "$app/Contents/MacOS/Clickstop" "$program"
    printf '#!/bin/sh\nexec "$(dirname "$0")/Clickstop Demo" --demo\n' > "$app/Contents/MacOS/Clickstop"
    chmod +x "$app/Contents/MacOS/Clickstop"
    name_of
    codesign --force --sign - "$program"
fi
codesign --force --sign - ${rights[@]+"${rights[@]}"} "$app"
process() { pgrep -f "$program --demo" || true; }
faults=0
tell() { osascript -e "with timeout of 30 seconds" -e "tell application \"$app\"" -e "$1" -e "end tell" -e "end timeout" 2>&1; }
# expect "what it is" "script" "pattern for its answer"
expect() {
    local answer; answer=$(tell "$2") || true
    # shellcheck disable=SC2053
    if [[ $answer == $3 ]]; then echo "✓ $1: ${answer:-done}"; else echo "✘ $1: \"$answer\" instead of \"$3\""; faults=$((faults + 1)); fi
    [[ $answer != *"(-1712)"* ]] || { echo "✘ The app or macOS does not answer. Is a question about permission on the screen?" >&2; exit 1; }
    [ -z "$3" ] || [ "$(process)" = "$began" ] || { echo "✘ The app stopped here" >&2; tail -40 "$said" >&2; exit 1; }
}
said=$(mktemp)
open -n -g --stdout "$said" --stderr "$said" "$app" ${rights[@]+--args --demo}
for _ in $(seq 60); do [ -n "$(process)" ] && break; sleep 0.5; done
began=$(process)
[ -n "$began" ] || { echo "The app did not start" >&2; exit 1; }
name="Script $(date +%H%M%S)"
expect "is there" 'version' "$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")"
expect "a setting" 'recording' 'false'
expect "waits for the camera" 'take photo without focusing
    camera connected' 'true'
expect "camera" 'camera name' 'Demo*'
expect "battery" 'battery level' '[0-9]*'
expect "room on the card" 'photos remaining' '[0-9]*'
expect "starts a shoot" "start shoot \"$name\" in set \"Green\"" "*Green*"
expect "name of the shoot" 'shoot name & "/" & set name' "$name/Green"
expect "folder" 'set place to shoot folder
    POSIX path of place' "*$name/Green*"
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
expect "next set" 'next set' 'Green 2'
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
# While the movie is being copied, Clickstop would ask whether to quit.
sleep 10
expect "quits" 'quit' ''
if [ ${#rights[@]} -gt 0 ]; then
    [ -d ~/Library/Containers/app.clickstop.AutomationTest/Data ] && echo "✓ has a container" || { echo "✘ It did not run in the sandbox"; faults=$((faults + 1)); }
    echo "What the sandbox refused:"
    log show --last 5m --style compact --predicate 'sender == "Sandbox" AND eventMessage CONTAINS "Clickstop"' 2> /dev/null | grep -o 'deny.*' | sort | uniq -c | sort -rn | head -40 || true
fi
[ $faults = 0 ] || { echo "$faults did not work" >&2; exit 1; }
