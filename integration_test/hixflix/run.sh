#!/usr/bin/env bash
# Runs the playback check on the emulator that's already up, taking a picture of the screen every 4 seconds.
mkdir -p shots
python3 integration_test/hixflix/mock_hixflix.py > shots/mock.log 2>&1 & mock=$!
(while sleep 4; do adb exec-out screencap -p > "shots/$(date +%H%M%S).png"; done) & pics=$!
code=0
for check in sport_playback home; do
  flutter test integration_test/hixflix/${check}_test.dart --flavor mobile --dart-define=MOONFIN_FORCE_TV=true || code=$?
done
kill $mock $pics
adb logcat -d | grep -iE "media3|exoplayer|AndroidRuntime|chromium" | tail -150 > shots/player.log
exit $code
