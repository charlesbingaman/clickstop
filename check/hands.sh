#!/bin/bash
# Uses the sandboxed app as a person would: panels, a memory card, Lightroom's folder, a restart. Throwaway machine only.
app=$PWD/dist/store/Clickstop.app; export LC_ALL=en_US.UTF-8; out=$PWD/shots; home=$HOME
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
type() { osascript -e "tell application \"System Events\" to keystroke \"$1\""; sleep 2; }
box() { key k "command down" 2; type "$1"; }
light() { for f in "$to"/*.jpg; do sips -s format bmp -z 60 90 "$f" --out /tmp/l.bmp > /dev/null; echo "mean light $(tail -c +139 /tmp/l.bmp | xxd -p -c1 | awk '{s+=strtonum("0x"$1)} END {print int(s/NR)}' 2> /dev/null || python3 -c "d=open('/tmp/l.bmp','rb').read()[138:];print(sum(d)//len(d))") $f"; done; }

bar() { osascript -e "tell application \"System Events\" to tell process \"Clickstop\" to click menu bar item $1 of menu bar 1"; sleep 1.5; shot "$2"; osascript -e "tell application \"System Events\" to tell process \"Clickstop\" to get name of every menu item of menu 1 of menu bar item $1 of menu bar 1"; }
tour() { # <menu item> <button>
    osascript -e "tell application \"System Events\" to tell process \"Clickstop\" to click menu item \"$1\" of menu 1 of last menu bar item of menu bar 1"; sleep 3; shot "$3-tour"; press "$2"; sleep 8; shot "$3-pretend"
    pgrep -fl "Clickstop.app/Contents/MacOS"; pid=$(pgrep -f "Clickstop.app/Contents/MacOS" | tail -1); code 49 "" 5; code 49 "" 4; shot "$3-pretend-photos"; /tmp/ax $pid list | grep -E "AXButton" | cut -c1-120 | tail -25; pkill -f "Clickstop.app/Contents/MacOS"; sleep 3; }
case $1 in
review)
    say "== what App Review is told to do"; begin; answer "Don"; shot first; /tmp/ax "$pid" list | cut -c1-200 | head -60
    press "Skip"; shot skipped; bar 2 app-menu; code 53
    menu Clickstop "Start Free Trial…"; sleep 5; shot offer; /tmp/ax "$pid" list | grep -E "AXStaticText|AXButton" | cut -c1-260 | head -40; key w "command down"
    tour "Guided Tour" "Start with a Pretend Camera" en
    say "== fr"; begin -AppleLanguages "(fr)"; shot fr-first; tour "Visite guidée" "Commencer avec un appareil simulé" fr
    say "== ja"; begin -AppleLanguages "(ja)"; shot ja-first; tour "ガイドツアー" "練習用カメラで開始" ja ;;
work)
    say "== shoot"; begin --demo; press "Start Shooting"; code 49 "" 5; code 48 "" 3
    export_it() { key e "command down" 3; exact "Folder"; shot "$1-sheet"; press "Choose Folder"; [ "$2" ] && choose "$2" || code 36 "" 4; sleep 4; facts; light; }
    say "== as taken"; export_it plain "$to"; shot after-plain
    say "== a stop brighter"; box "exposure +1"; code 36 "" 4; shot brighter; /tmp/ax "$pid" list | grep -iE "Exposure|Back to Live|Reset" | head; export_it bright
    say "== cropped"; box "crop to 4:5"; code 36 "" 4; shot cropped; /tmp/ax "$pid" list | grep -iE "crop|Back to Live|Done|Apply" | head; export_it crop
    ls -la "$to"; quit
    say "== after a restart"; begin --demo; code 48 "" 3; shot page-again; /tmp/ax "$pid" list | grep -iE "Exposure|Crop|Reset" | head; quit ;;
esac
log show --last 15m --style compact --predicate 'sender == "Sandbox" AND eventMessage CONTAINS "Clickstop"' 2> /dev/null | grep -o 'deny.*' | sort | uniq -c | sort -rn | head -40
ls ~/Library/Logs/DiagnosticReports | grep Clickstop
true
