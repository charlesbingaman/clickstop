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
press() { # the first button whose name begins so
    osascript - "$1" <<'A' || say "✘ no button $1"
on run {wanted}
    tell application "System Events" to tell process "Clickstop"
        set frontmost to true
        repeat with w in windows
            repeat with e in (entire contents of w)
                try
                    if role of e is "AXButton" then
                        set found to ""
                        try
                            set found to found & (name of e)
                        end try
                        try
                            set found to found & "|" & (description of e)
                        end try
                        if found starts with wanted or found contains ("|" & wanted) then
                            perform action "AXPress" of e
                            return "pressed " & found
                        end if
                    end if
                end try
            end repeat
        end repeat
        error "not found"
    end tell
end run
A
    sleep 2; }
choose() { key G "{command down, shift down}" 2; key "$1" "" 2; code 36 "" 2; shot "panel"; code 36 "" 3; }
menu() { osascript -e "tell application \"System Events\" to tell process \"Clickstop\" to click menu item \"$2\" of menu 1 of menu bar item \"$1\" of menu bar 1"; sleep 2; }
mkdir -p "$home/Desktop/Demo shoots"; say "$(sw_vers -productVersion)"
# A stand-in for Lightroom Classic, and a memory card
mkdir -p "/Applications/Lightroom Stand-in.app/Contents/MacOS" "$adobe" "$shoots" /tmp/card/DCIM/100EOSR5
printf '#!/bin/sh\nsleep 900\n' > "/Applications/Lightroom Stand-in.app/Contents/MacOS/lr"; chmod +x "/Applications/Lightroom Stand-in.app/Contents/MacOS/lr"
plutil -create xml1 /tmp/i.plist; for p in "CFBundleIdentifier com.adobe.LightroomClassicCC7" "CFBundleExecutable lr" "CFBundlePackageType APPL" "CFBundleName Lightroom"; do plutil -insert ${p% *} -string ${p#* } /tmp/i.plist; done
cp /tmp/i.plist "/Applications/Lightroom Stand-in.app/Contents/Info.plist"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "/Applications/Lightroom Stand-in.app"
i=100; find "/System/Library/Desktop Pictures" -maxdepth 1 -name '*.heic' | head -5 | while read -r f; do i=$((i+1)); sips -Z 2400 -s format jpeg "$f" --out "/tmp/card/DCIM/100EOSR5/9K8A0$i.JPG" > /dev/null; done
hdiutil create -quiet -srcfolder /tmp/card -volname EOS_DIGITAL -fs 'MS-DOS FAT32' -size 200m -format UDRW /tmp/card.dmg && hdiutil attach -quiet /tmp/card.dmg; ls /Volumes /Volumes/EOS_DIGITAL/DCIM/*
# An older plug-in is there, as on a Mac that had the other version: no question may come at the start
mkdir -p "$adobe/Modules/Clickstop.lrplugin"; echo old > "$adobe/Modules/Clickstop.lrplugin/Info.lua"
# Culling fast, in a window that can be seen: do the histogram and the photo belong together?
lib=$box/tmp/lib; mkdir -p "$lib/2026.12.20 Test"
i=0; for f in "/System/Library/Desktop Pictures/"*.heic "/System/Library/Desktop Pictures/Solid Colors/"*.png; do i=$((i+1)); [ $i -gt 14 ] && break; sips -Z 5000 -s format jpeg "$f" --out "$lib/2026.12.20 Test/2026.12.20_Test_$(printf %04d $((60+i))).JPG" > /dev/null; done; ls -la "$lib/2026.12.20 Test"
say "== culling fast"; begin --library "$lib"; osascript -e 'tell application "System Events" to key code 53'; sleep 1; key 2 "command down" 4; code 124; code 36 "" 4; shot cull-start
keys() { osascript -e "tell application \"System Events\"" -e "repeat $1 times" -e "key code 124" -e "delay $2" -e "end repeat" -e "end tell"; sleep 3; }
for round in 1 2 3; do code 115 "" 3; keys 3 0.03; shot "cull-fast-$round"; done
code 115 "" 3; for _ in 1 2 3; do code 124 "" 2; done; shot cull-slow
quit
say "== first start"; begin; shot first
yes "no panel at the start" '[ "$(osascript -e "tell application \"System Events\" to tell process \"Clickstop\" to count windows")" = 1 ]'
yes "runs in the sandbox" '[ -d "$box" ]'
press "Choose"; choose "$shoots"; shot chosen
press "Set Up Lightroom Classic"; shot lightroom-panel; code 36 "" 4; shot lightroom-done
yes "plug-in added" 'grep -q "Adobe/Lightroom/Clickstop" "$adobe/Modules/Clickstop.lrplugin/Place.lua"'
ls "$adobe/Modules/Clickstop.lrplugin"
press "Start Shooting"; shot started
say "== import"; key i "{command down, shift down}" 5; shot import
press "Open Card"; shot card-panel; code 36 "" 6; shot card
press "Import "; sleep 8; shot imported
find "$shoots" "$home/Pictures" -type f | head -20; find "$adobe/Clickstop" -type f | head; cat "$adobe/Clickstop/"*.job 2> /dev/null | head -20
yes "photos in the chosen folder" 'find "$shoots" -name "*.JPG" | grep -q .'
yes "a note for Lightroom where it can read it" 'ls "$adobe/Clickstop/"*.job'
quit
say "== second start"; begin; shot second
osascript -e 'tell application "System Events" to tell process "Clickstop" to key code 53'; sleep 1
key 2 "command down" 5; shot library; key i "{command down, shift down}" 5; shot import-again
quit
say "== demo photos into a chosen folder, before and after a restart"
for round in 1 2; do
    begin --demo; [ $round = 1 ] && { press "Choose"; choose "$home/Desktop/Demo shoots"; }
    press "Start Shooting"; sleep 3; code 49 "" 5; code 49 "" 5; shot "demo-$round"; find "$home/Desktop/Demo shoots" -type f | wc -l; quit
done
say "== settings, remote, practice"; begin --demo; press "Skip"; key , "command down" 3; shot settings; key w "command down"
menu Camera "Control from Phone or Tablet…"; sleep 4; shot remote; lsof -nP -iTCP -sTCP:LISTEN | grep -i clickstop; for port in 80 8321 8322; do curl -s -m 5 -o /dev/null -w "port $port: %{http_code}\n" "http://127.0.0.1:$port/"; done; key w "command down"
menu Help "Clickstop Help"; shot help; osascript -e 'tell application "System Events" to tell process "Clickstop" to get name of every menu item of menu 1 of every menu bar item of menu bar 1'
quit
log show --last 15m --style compact --predicate 'sender == "Sandbox" AND eventMessage CONTAINS "Clickstop"' 2> /dev/null | grep -o 'deny.*' | sort | uniq -c | sort -rn | head -60
ls ~/Library/Logs/DiagnosticReports | grep Clickstop
true
