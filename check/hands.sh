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
say "== remote"; begin --demo; osascript -e 'tell application "System Events" to key code 53'; sleep 2
menu Camera "Control from Phone or Tablet…"; /tmp/ax "$pid" list | head -30; press "Control from phone or tablet"; sleep 6; shot remote-on; answer Allow; sleep 3; shot remote-on-2
/tmp/ax "$pid" list | head -30; lsof -nP -iTCP -sTCP:LISTEN | grep -i clickstop; ip=$(ipconfig getifaddr en0 || echo 127.0.0.1)
for u in "http://$ip/" "http://$ip:8322/" "http://127.0.0.1:8322/"; do curl -s -m 5 -o /tmp/page.html -w "$u %{http_code} %{size_download}\n" "$u"; done; head -c 400 /tmp/page.html
menu View "Share with the Client…"; sleep 2; /tmp/ax "$pid" list | head -30; shot client
quit
log show --last 15m --style compact --predicate 'sender == "Sandbox" AND eventMessage CONTAINS "Clickstop"' 2> /dev/null | grep -o 'deny.*' | sort | uniq -c | sort -rn | head -60
ls ~/Library/Logs/DiagnosticReports | grep Clickstop
true
