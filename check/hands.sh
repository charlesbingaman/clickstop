#!/bin/bash
# Uses the sandboxed app as a person would: panels, a memory card, Lightroom's folder, a restart. Throwaway machine only.
app=$PWD/dist/store/Clickstop.app; out=$PWD/shots; home=$HOME
adobe="$home/Library/Application Support/Adobe/Lightroom"; shoots="$home/Desktop/My shoots"
box=$home/Library/Containers/app.clickstop.Clickstop/Data
n=0
shot() { n=$((n+1)); screencapture -x -t png /tmp/s.png; sips -s format jpeg -s formatOptions 75 /tmp/s.png --out "$out/$(printf %02d $n)-$1.jpg" > /dev/null; }
say() { echo "$(date +%T) $*"; }
yes() { if eval "$2" > /dev/null 2>&1; then say "✓ $1"; else say "✘ $1"; fi; }
begin() { open "$app" ${1:+--args "$@"}; sleep 8; pid=$(pgrep -f "$app/Contents/MacOS/Clickstop" | head -1); say "started $pid"; }
quit() { osascript -e 'tell application "System Events" to tell process "Clickstop" to keystroke "q" using command down'; sleep 3; pgrep -f "$app/Contents/MacOS/Clickstop" > /dev/null && { say "still running"; pkill -f "$app/Contents/MacOS/Clickstop"; sleep 2; }; true; }
key() { osascript -e "tell application \"System Events\" to keystroke \"$1\"${2:+ using $2}"; sleep "${3:-1.5}"; }
code() { osascript -e "tell application \"System Events\" to key code $1${2:+ using $2}"; sleep "${3:-1.5}"; }
press() { osascript -e 'tell application "System Events" to set frontmost of process "Clickstop" to true' ; /tmp/ax "$pid" press "$1" || { say "✘ no button $1"; /tmp/ax "$pid" list | head -60; }; sleep 2; }
shows() { if /tmp/ax "$pid" list | grep -q "$1"; then say "✓ shows: $1"; else say "✘ does not show: $1"; fi; }
answer() { # macOS's own question
    for name in UserNotificationCenter universalAccessAuthWarn; do for q in $(pgrep -x $name); do /tmp/ax "$q" list | head -8; /tmp/ax "$q" press "$1" && { sleep 3; return 0; }; done; done; say "no question to answer"; }
choose() { key G "{command down, shift down}" 2; key "$1" "" 2; code 36 "" 2; shot "panel"; code 36 "" 3; }
menu() { osascript -e "tell application \"System Events\" to tell process \"Clickstop\" to click menu item \"$2\" of menu 1 of menu bar item \"$1\" of menu bar 1"; sleep 2; }
mkdir -p "$home/Desktop/Demo shoots"; say "$(sw_vers -productVersion)"
# A stand-in for Lightroom Classic, and a memory card
mkdir -p "/Applications/Lightroom Stand-in.app/Contents/MacOS" "$adobe" "$shoots" /tmp/card/DCIM/100EOSR5
exact() { osascript -e 'tell application "System Events" to set frontmost of process "Clickstop" to true'; /tmp/ax "$pid" exact "$1" || say "✘ no button named $1"; sleep 2; }
to="$home/Desktop/Handed on"; mkdir -p "$to"
look() { osascript -e 'tell application "System Events" to get name of every process whose background only is false'; }
facts() { find "$to" -type f | while read -r f; do echo "$(stat -f %z "$f") $f"; sips -g pixelWidth -g pixelHeight -g profile -g copyright -g artist "$f" 2> /dev/null | tail -5 | tr '\n' ' '; echo; done; }
say "== first start of a new user"; begin --demo; shot first; /tmp/ax "$pid" list | grep AXButton | head -40
press "Start Shooting"; code 49 "" 5; code 49 "" 5; shot taken
say "== export to a folder"; code 48 "" 3; shot photo; key e "command down" 3; shot sheet; /tmp/ax "$pid" list | grep -E 'AXButton|AXTextField|AXPopUp' | head -60
exact "Folder"; osascript -e 'tell application "System Events" to keystroke "Test Person"'; shot sheet-folder
press "Choose Folder"; choose "$to"; sleep 5; shot exported; facts; yes "a JPEG in the chosen folder" 'find "$to" -iname "*.jpg" | grep -q .'
say "== the sheet again"; key e "command down" 3; /tmp/ax "$pid" list | grep AXPopUp; shot sheet-again; code 53
for t in AirDrop Mail Messages; do
    say "== $t"; key e "command down" 3; exact "$t"; shot "sheet-$t"; exact "Export"; sleep 7; shot "$t"; look
    /tmp/ax "$pid" list | grep -iE "cannot|did not|set up|turn on" | head; for b in OK Cancel; do /tmp/ax "$pid" exact $b; done; for q in Mail Messages; do pkill -x $q; done; sleep 2; done
ls -R "$box/tmp/Exports" | head -20
quit
say "== after a restart"; begin --demo; press "Start Shooting"; code 49 "" 5; code 48 "" 3; key e "command down" 3; exact "Folder"; press "Choose Folder"; shot panel-remembers; code 36 "" 6; facts; shot exported-again
quit
say "== what App Review is told to do"; begin; answer "Don"; shot real-first; press "Skip"; menu Help "Guided Tour"; shot tour; press "Start with a Pretend Camera"; sleep 7; shot pretend; pgrep -fl "Clickstop.app/Contents/MacOS"; quit; pkill -f "$app/Contents/MacOS/Clickstop"
log show --last 15m --style compact --predicate 'sender == "Sandbox" AND eventMessage CONTAINS "Clickstop"' 2> /dev/null | grep -o 'deny.*' | sort | uniq -c | sort -rn | head -60
ls ~/Library/Logs/DiagnosticReports | grep Clickstop
true
