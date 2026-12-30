#!/bin/bash
# Takes encrypted steps from the branch launch-film-do, runs them, and gives back encrypted pictures. Ends by itself.
sw_vers; sysctl -n machdep.cpu.brand_string hw.ncpu; defaults write com.apple.dock autohide -bool true; killall Dock
last=; for n in $(seq 330); do
  now=$(git ls-remote origin refs/heads/launch-film-do | cut -f1)
  if [ -n "$now" ] && [ "$now" != "$last" ]; then last=$now; git fetch -q --depth 1 origin launch-film-do; rm -rf /tmp/in; mkdir /tmp/in; git archive FETCH_HEAD | tar x -C /tmp/in
    if [ "$(cat /tmp/in/run)" = "$GITHUB_RUN_ID" ]; then
      openssl pkeyutl -decrypt -inkey /tmp/key.pem -in /tmp/in/key.enc -out /tmp/sym && cat /tmp/in/data.* | openssl enc -d -aes-256-cbc -pbkdf2 -pass file:/tmp/sym | tar xz -C /tmp/in
      id=$(cat /tmp/in/id); echo "step $id"; rm -rf /tmp/out; mkdir /tmp/out; source check/film.sh; (source /tmp/in/do.sh) > /tmp/out/said.txt 2>&1 < /dev/null
      rm -rf /tmp/back; mkdir /tmp/back; echo $id > /tmp/back/id; tar cz -C /tmp/out . | openssl enc -aes-256-cbc -pbkdf2 -pass file:/tmp/sym | split -b 90m - /tmp/back/data.; check/give.sh /tmp/back launch-film-back
      [ -e /tmp/stop ] && exit; fi; fi; sleep 8; done
