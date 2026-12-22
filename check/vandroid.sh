set -u
PKG=com.aydiljoe.duitful
adb install -r app_flutter/build/app/outputs/flutter-apk/app-debug.apk
adb shell wm size
mkdir -p vout
go() { # name, extra
adb shell am force-stop $PKG; adb logcat -c
adb shell am start -n $PKG/com.aydiljoe.duitful.MainActivity $2
for i in $(seq 1 80); do adb logcat -d -s flutter | grep -q "VCHECK DONE" && break; sleep 3; done
echo "=== $1"
adb logcat -d | grep -a "VCHECK\|mpeller\|FATAL\|ANR in\|lowmemory.*duitful\|CCodec.*rror" | cut -c1-200 | head -90
for f in 0 1 2; do timeout 20 adb exec-out run-as $PKG cat app_flutter/vcheck/$f.mp4 > vout/$1$f.mp4; done
ls -la vout
}
go n ""
go s "--ez enable-impeller false"
