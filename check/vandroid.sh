set -u
PKG=com.aydiljoe.duitful
A="timeout 20 adb"
timeout 90 adb install -r app_flutter/build/app/outputs/flutter-apk/app-debug.apk
mkdir -p vout
go() { # name, extra
$A shell am force-stop $PKG; $A logcat -c
$A shell am start -n $PKG/com.aydiljoe.duitful.MainActivity $2
for i in $(seq 1 60); do $A get-state >/dev/null 2>&1 || { echo "EMULATOR GONE after $((i*3)) s"; break; }; $A logcat -d -s flutter > now.txt; grep -q "VCHECK DONE" now.txt && break; sleep 3; done
echo "=== $1"
grep -a "VCHECK\|mpeller" now.txt | cut -c1-200 | head -90
$A logcat -d | grep -a "FATAL\|ANR in\|CCodec.*rror" | cut -c1-200 | head -20
for f in 0 1 2; do $A exec-out run-as $PKG cat app_flutter/vcheck/$f.mp4 > vout/$1$f.mp4; done
ls -la vout
}
go s "--ez enable-impeller false"
go n ""
ps aux | grep -c "[q]emu-system"; sudo dmesg | grep -i "oom\|segfault\|killed" | tail -5
true
