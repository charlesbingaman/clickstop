#!/bin/bash
# paste.sh <app> <name>: copies and pastes photos by hand, on the throwaway machine only.
app=$PWD/$1; name=$2; out=$PWD/shots; home=$HOME; n=0
shot() { n=$((n+1)); screencapture -x -t png /tmp/s.png; sips -s format jpeg -s formatOptions 75 /tmp/s.png --out "$out/$name-$(printf %02d $n)-$1.jpg" > /dev/null; }
say() { echo "[$name] $*"; }
yes() { if eval "$2" > /dev/null 2>&1; then say "✓ $1"; else say "✘ $1"; fi; }
front() { osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true"; sleep 1; }
key() { osascript -e "tell application \"System Events\" to keystroke \"$1\"${2:+ using $2}"; sleep "${3:-1.5}"; }
code() { osascript -e "tell application \"System Events\" to key code $1${2:+ using $2}"; sleep "${3:-1.5}"; }
item() { osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pid) to get enabled of menu item \"$1\" of menu 1 of menu bar item \"Edit\" of menu bar 1"; }
furls() { osascript -l JavaScript -e 'ObjC.import("AppKit"); const b=$.NSPasteboard.generalPasteboard.pasteboardItems; const r=[]; for (let i=0;i<b.count;i++) r.push(ObjC.unwrap($.NSURL.URLWithString(b.objectAtIndex(i).stringForType("public.file-url")).path)); r.join("\n")'; }
drop="$home/Desktop/Drop $name"; outside="$home/Desktop/Outside $name"; mkdir -p "$drop" "$outside"
cp Resources/Practice/scene.jpg "$outside/OUT_1.JPG"; cp Resources/Practice/scene.jpg "$outside/OUT_1.CR3"
"$app/Contents/MacOS/Clickstop" --demo 2>> "$out/errors.txt" & pid=$!; sleep 9; front
shot first; /tmp/ax $pid press "Start Shooting"; sleep 3; code 49 "" 5; code 49 "" 5; code 49 "" 5; shot taken
photo=$(find "$home/Library/Containers/app.clickstop.Clickstop/Data" "$TMPDIR" -path '*Clickstop demo/Photos*' \( -iname '*.jpg' -o -iname '*.cr3' \) 2> /dev/null | head -1); say "photo $photo"
root=${photo%%/Photos/*}/Photos; album="$root/2026.12.01 Album"; mkdir -p "$album"; sips -Z 1200 Resources/Practice/scene.jpg --out "$album/ALB_1.JPG" > /dev/null; cp "$album/ALB_1.JPG" "$album/ALB_1.CR3"; boxes="$root/2026.12.02 Boxes"; mkdir -p "$boxes"; sips -Z 900 Resources/Practice/scene.jpg --out "$boxes/BOX_1.JPG" > /dev/null
say "== the large photo beside the live view"; echo -n x | pbcopy; code 48 "" 3; key c "command down"; shot copied-large; furls
say "== the library: two photos, one with four stars, copied"; code 48; key 2 "command down" 5; shot library; say "copy with nothing selected: $(item Copy)"
code 124 "" 1; code 124 "" 1; key 4 "" 2; code 123 "shift down" 1; key c "command down"; shot copied; furls; say "copy: $(item Copy), paste: $(item Paste)"
say "== paste while all shoots show"; before=$(find "$root" -type f | wc -l); key v "command down" 3; shot paste-all; yes "nothing was pasted" '[ $before = $(find "$root" -type f | wc -l) ]'
say "== paste into Album"; /tmp/ax $pid click "Album" || { say "no Album"; /tmp/ax $pid list | head -80; }; sleep 3; shot album; key v "command down" 5; shot pasted; ls "$album"
say "== again"; key v "command down" 5; shot again; ls "$album"
say "== undo"; key z "command down" 4; shot undone; ls "$album"
say "== a pair to the Finder"; key a "command down" 1; key c "command down"; furls
osascript -e "tell application \"Finder\" to open POSIX file \"$drop\"" -e 'tell application "Finder" to activate'; sleep 3; key v "command down" 4; shot finder; ls -la "$drop"; yes "the originals are still there" '[ -f "$album/ALB_1.JPG" ] && [ -f "$album/ALB_1.CR3" ]'
say "== from the Finder"; osascript -e "tell application \"Finder\" to open POSIX file \"$outside\"" -e 'tell application "Finder" to activate'; sleep 3; key a "command down" 1; key c "command down" 1; furls; front
key v "command down" 5; shot from-finder; ls "$album"; yes "the pair came in whole" 'cmp "$album/OUT_1.CR3" "$outside/OUT_1.CR3" && cmp "$album/OUT_1.JPG" "$outside/OUT_1.JPG"'
say "== the search field keeps its own copy and paste"; key f "command down" 2; key hello "" 1; key a "command down" 1; key c "command down" 1; say "clipboard: $(pbpaste)"; key v "command down" 1; shot field; code 53; code 53
say "== the menu of a shoot"; /tmp/ax $pid click "Album"; sleep 2; key a "command down" 1; key c "command down"; /tmp/ax $pid list | grep -i "ready to paste"; /tmp/ax $pid menu "Boxes"; sleep 2; key "Paste" "" 1; code 36 "" 5; ls "$boxes"; /tmp/ax $pid list | grep -iE "copied|pasted|photos? in"; yes "both pairs came into Boxes" '[ -f "$boxes/ALB_1.CR3" ] && [ -f "$boxes/ALB_1.JPG" ] && [ -f "$boxes/OUT_1.CR3" ] && [ -f "$boxes/OUT_1.JPG" ]'; key z "command down" 4; ls "$boxes"
say "== large in the library"; code 124 "" 1; code 36 "" 4; key c "command down"; furls; say "copy: $(item Copy), paste: $(item Paste)"; shot large
kill $pid; sleep 2; ls ~/Library/Logs/DiagnosticReports | grep Clickstop
log show --last 6m --style compact --predicate 'sender == "Sandbox" AND eventMessage CONTAINS "Clickstop"' 2> /dev/null | grep -o 'deny.*' | sort | uniq -c | sort -rn | head -15
true
