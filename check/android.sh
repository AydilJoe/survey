set -x
P=com.aydiljoe.duitful
mkdir -p shots
adb install -r app_flutter/build/app/outputs/flutter-apk/app-debug.apk
adb shell appwidget grantbind --package $P --user 0
adb shell settings get global animator_duration_scale
shot() { adb exec-out screencap -p > shots/$1.png; }
go() { adb shell am start -W -S -n $P/.BoatStage --es state $1 --es page $2 $3; sleep 4; }
for s in rest shallow deepest nearly beach dry tread; do go $s 1; shot 1__$s; done
for s in rest shallow deepest beach; do go $s 2; shot 2__$s; done
go killing 1; for i in 1 2 3 4 5 6 7 8; do shot m$i; sleep 0.3; done
adb shell input keyevent HOME; sleep 6; adb shell am start -n $P/.BoatStage --activity-reorder-to-front; sleep 1
for i in 1 2 3; do shot back$i; sleep 0.4; done
go killing 1 "--es restOn 2020-01-01"; shot 1__old
adb shell settings put global animator_duration_scale 0
go killing 1; for i in 1 2 3; do shot s$i; sleep 0.4; done
adb logcat -d | grep -E "BoatStage|AndroidRuntime|RemoteViews|AppWidget" | tail -60
adb shell dumpsys appwidget | grep -A6 -i kiraboat | head -40
true
