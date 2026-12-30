# Helpers for the steps that arrive one by one. Sourced.
F=/Users/runner/film; T=$F/t; OUT=/tmp/out; mkdir -p $OUT; D=app.clickstop.tryout
W=${W:-1440}; H=${H:-900}; X=${X:-80}; Y=${Y:-50}
begin() { # begin <arguments>: the studio's shoot, always in the same state. SIMPLE=1, PHOTOS, CONTROLS, SCENES
  pkill -x Clickstop; sleep 1; DEMO="$TMPDIR/Clickstop demo"; rm -rf "$DEMO" $F/Clickstop; cp -R $F/studio/Clickstop $F/Clickstop; mkdir -p "$DEMO/Lightroom"
  sed "s#/tmp/w/film/studio/Clickstop#$F/Clickstop#g" $T/marks-studio.json > "$DEMO/marks.json"
  printf 'demo-1\tStudio\tFood, Warm\n' > "$DEMO/Lightroom/presets.txt"
  python3 - "$F" "${PHOTOS:-132}" "${CONTROLS:-380}" "${SIMPLE:-0}" <<'P'
import sys,plistlib,json,time
F=sys.argv[1]; p=plistlib.load(open(F+"/t/settings-base.plist","rb")); u="file://"+F+"/Clickstop/"
p["shoots"]=json.dumps({"shoots":[{"name":"Steak on Slate","set":"Beef","day":"2026-12-24","dateStyle":"dots","root":u,"sendsToLightroom":False,"separatesRaw":False}],"root":u,"lastUsed":time.time()-978307200}).encode()
s=json.loads(p["screen"]); s["dials"]=["shutterSpeed","aperture","iso"]; s["tiles"]=["quality","whiteBalance","drive","metering","focusMode","focusArea","pictureStyle"]; s["sizes"]={"photos":float(sys.argv[2]),"controls":float(sys.argv[3])}
s.setdefault("tools",{})["peakingStrength"]="Medium"; s["beganSimple"]=True; s["showsAllControls"]=sys.argv[4]!="1"; p["screen"]=json.dumps(s).encode(); p["showsPhotoInfo"]=False; p.pop("wirelessID",None)
plistlib.dump(p,open("/tmp/new.plist","wb"))
P
  defaults delete $D 2>/dev/null; defaults import $D /tmp/new.plist; defaults write app.clickstop.guide mainUse food; defaults write -g AppleShowScrollBars WhenScrolling
  dist/Clickstop.app/Contents/MacOS/Clickstop --demo --library $F/Clickstop --demo-photos $F/${SCENES:-studio/scenes} "$@" > $OUT/app.txt 2>&1 & app=$!
  sleep 7; place; }
place() { osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $app) to true" -e "tell application \"System Events\" to tell (first process whose unix id is $app)" -e "set position of window 1 to {$X, $Y}" -e "set size of window 1 to {$W, $H}" -e "set position of window 1 to {$X, $Y}" -e "get {position, size} of window 1" -e "end tell"; sleep 1; }
hands() { /tmp/hands $X $Y; }
rec() { /tmp/rec "$(cat /tmp/display)" $X $Y $W $H $OUT/$1.mov > $OUT/$1.rec.txt 2>&1 & recorder=$!; sleep 2; }
cut_() { sleep 0.4; kill -INT $recorder; wait $recorder; cat $OUT/$1.rec.txt; }
take() { rec "$1"; hands > $OUT/$1.log; cut_ "$1"; }
snap() { screencapture -x -R$X,$Y,$W,$H -t jpg $OUT/$1.jpg; }
