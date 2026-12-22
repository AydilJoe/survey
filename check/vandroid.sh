set -u
PKG=com.aydiljoe.duitful
adb install -r app_flutter/build/app/outputs/flutter-apk/app-debug.apk
adb logcat -c
adb shell am start -n $PKG/com.aydiljoe.duitful.MainActivity
for i in $(seq 1 200); do adb logcat -d -s flutter | grep -q "VCHECK DONE" && break; sleep 3; done
adb logcat -d -s flutter | grep -a "VCHECK\|rror" | head -40
adb logcat -d | grep -aiE 'FATAL|MPEG4Writer|CCodec|MediaCodec|C2Soft|avc' | grep -v flutter | tail -60
mkdir -p vout
for f in 0 1 2; do adb exec-out run-as $PKG cat app_flutter/vcheck/$f.mp4 > vout/a$f.mp4; done
# the phone's own player opens it
for f in 0 1 2; do adb push vout/a$f.mp4 /sdcard/Movies/; done
ls -la vout
