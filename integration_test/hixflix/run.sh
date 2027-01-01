#!/usr/bin/env bash
# Runs the playback check on the emulator that's already up, taking a picture of the screen every 5 seconds.
mkdir -p shots
python3 integration_test/hixflix/mock_hixflix.py > shots/mock.log 2>&1 & mock=$!
(while sleep 5; do adb exec-out screencap -p > "shots/$(date +%H%M%S).png"; done) & pics=$!
flutter test integration_test/hixflix/sport_playback_test.dart --flavor mobile --dart-define=MOONFIN_FORCE_TV=true; code=$?
kill $mock $pics
adb logcat -d | grep -iE "media3|exoplayer|AndroidRuntime" | tail -150 > shots/player.log
exit $code
