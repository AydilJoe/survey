set -u
adb install -r app_flutter/build/app/outputs/flutter-apk/app-debug.apk
PKG=com.aydiljoe.duitful
ID=$(adb shell pm list packages -U "$PKG" | tr -d '\r' | sed -E 's/.*uid:([0-9]+).*/\1/' | head -1); echo "uid $ID"
state() { adb shell dumpsys audio | tr -d '\r' | grep "AudioPlaybackConfiguration" | grep "u/pid:$ID/" | grep -c "state:started"; }
go() { adb shell am start --activity-single-top -n "$PKG/com.aydiljoe.duitful.SoundStage" "$@" > /dev/null 2>&1; }
bad=0
want() { if [ "$2" = "$3" ]; then echo "ok: $1"; else echo "::error::$1: got $2, wanted $3"; bad=1; fi; }
soon() { for i in $(seq 1 25); do [ "$(state)" = 1 ] && { echo 1; return; }; sleep 0.2; done; echo 0; }
go --es do ring; sleep 5
go; want "plays with the ringer on" "$(soon)" 1
sleep 7; want "ended by itself" "$(state)" 0
go; want "plays again" "$(soon)" 1
go --es do stop; sleep 1; want "stops when asked" "$(state)" 0
go --es do vibrate; sleep 1; adb shell dumpsys audio | grep -A2 "^Ringer mode"
go; want "quiet on vibrate" "$(soon)" 0
go --es do ring; sleep 1; go; want "plays once the ringer is back" "$(soon)" 1
sleep 6; go --es do scene; want "a scene plays" "$(soon)" 1
go; sleep 2; want "Kira's sound beside it" "$(state)" 2
go --es do stopscene; sleep 1; want "only the scene stops" "$(state)" 1
go --es do vibrate; sleep 5; go --es do scene; want "the scene is quiet on vibrate" "$(soon)" 0
adb logcat -d | grep -iE "FATAL|AndroidRuntime.*duitful" | tail -10
exit $bad
