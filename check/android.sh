set -u
adb install -r app_flutter/build/app/outputs/flutter-apk/app-debug.apk
PKG=$(adb shell pm list packages | tr -d '\r' | grep -i duitful | head -1 | cut -d: -f2)
ID=$(adb shell dumpsys package "$PKG" | grep -m1 userId= | sed -E 's/.*userId=([0-9]+).*/\1/')
echo "package $PKG uid $ID"
state() { adb shell dumpsys audio | tr -d '\r' | grep "AudioPlaybackConfiguration" | grep "/$ID" | grep -c "state:started"; }
go() { adb shell am start -S -n "$PKG/com.aydiljoe.duitful.SoundStage" "$@" > /dev/null; }
bad=0
want() { if [ "$2" = "$3" ]; then echo "ok: $1"; else echo "::error::$1: got $2, wanted $3"; bad=1; fi; }
adb shell cmd audio set-ringer-mode NORMAL
go; sleep 2; adb shell dumpsys audio | grep "/$ID" | head -5
want "plays with the ringer on" "$(state)" 1
sleep 6; want "ended by itself" "$(state)" 0
adb shell am start -n "$PKG/com.aydiljoe.duitful.SoundStage" > /dev/null; sleep 1
adb shell am start -n "$PKG/com.aydiljoe.duitful.SoundStage" --es do stop > /dev/null; sleep 1
want "stops when asked" "$(state)" 0
adb shell cmd audio set-ringer-mode VIBRATE; adb shell dumpsys audio | grep -i "ringer mode" -A3 | head -5
go; sleep 2; want "quiet on vibrate" "$(state)" 0
adb logcat -d | grep -iE "FATAL|MediaPlayer" | tail -10
exit $bad
