# The live build's code makes a vault on a test phone; this build is then
# installed over it, as an update from Play is, opened and walked through.
set -u
PKG=com.aydiljoe.duitful
ACT=$PKG/com.aydiljoe.duitful.MainActivity
A="timeout 40 adb"
mkdir -p uout
shot() { $A exec-out screencap -p > uout/$1.png 2>/dev/null; python3 check/small.py uout/$1.png || true; }
errs() { $A logcat -d | grep -a "FATAL EXCEPTION\|ANR in \|E/flutter\|Unhandled Exception\|E AndroidRuntime" | cut -c1-300 | head -40; }
dump() { $A shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; $A exec-out cat /sdcard/u.xml > u.xml 2>/dev/null; }
texts() { dump; echo "TEXTS $1: $(python3 check/find.py u.xml --texts)"; }
tapl() { # label, fallback x, fallback y
  dump; xy=$(python3 check/find.py u.xml "$1")
  if [ -n "$xy" ]; then echo "tap $1 at $xy"; $A shell input tap $xy; else echo "tap $1 NOT FOUND, trying $2 $3"; $A shell input tap $2 $3; fi
  sleep 5
}
echo "=== phone"; $A shell wm size; $A shell getprop ro.build.version.sdk
read W H <<< "$($A shell wm size | sed -nE 's/.*: ([0-9]+)x([0-9]+).*/\1 \2/p' | tail -1)"
echo "=== 1. the live build's code makes a vault"
timeout 240 adb install old.apk || echo "OLD INSTALL FAILED"
$A logcat -c
$A shell am start -n $ACT
for i in $(seq 1 40); do $A logcat -d -s flutter > seed.txt; grep -q "SEED DONE" seed.txt && break; sleep 3; done
grep -a "SEED" seed.txt | cut -c1-500
errs
$A shell dumpsys package $PKG | grep -a "versionCode\|versionName" | head -2
$A shell am force-stop $PKG
echo "=== 2. this build goes over it"
timeout 240 adb install -r new.apk || echo "NEW INSTALL FAILED"
$A shell dumpsys package $PKG | grep -a "versionCode\|versionName" | head -2
$A logcat -c
$A shell am start -n $ACT
sleep 35
echo "PID after open: $($A shell pidof $PKG)"
dump; sleep 2; texts open; shot 1-open
# Out of the way: the test phone's own "isn't responding" box, and the
# welcome cards a vault brought over from a file gets once.
for i in 1 2 3; do
  dump
  for w in Wait Skip "Got it"; do
    xy=$(python3 check/find.py u.xml "$w"); [ -n "$xy" ] && { echo "tap $w"; $A shell input tap $xy; sleep 3; dump; }
  done
done
texts home; shot 1b-home
y=$((H - H/11))
tapl Monthly $((W*3/10)) $y; texts monthly; shot 2-monthly
tapl Debts $((W*7/10)) $y; texts debts; shot 3-debts
tapl Savings $((W*9/10)) $y; texts savings; shot 4-savings
tapl Home $((W*1/10)) $y; shot 5-home
tapl "Kira's story" 540 900; sleep 6; texts story; shot 5b-story
$A shell input keyevent KEYCODE_BACK; sleep 3; texts after-story
echo "PID after the tabs: $($A shell pidof $PKG)"
echo "=== 3. away and back, then a second cold start"
$A shell input keyevent KEYCODE_HOME; sleep 5
$A shell am start -n $ACT; sleep 8; shot 6-back
$A shell am force-stop $PKG; $A shell am start -n $ACT; sleep 25; texts second; shot 7-second-start
echo "PID after the second start: $($A shell pidof $PKG)"
echo "=== errors"; errs
echo "=== the app's own log"; $A logcat -d -s flutter | tail -30 | cut -c1-300
echo "UPGRADE CHECK DONE"
true
