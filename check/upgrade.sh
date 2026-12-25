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
LS=$PKG/com.aydiljoe.duitful.plugins.DuitfulNotificationListenerService
post() { # package, title, text
  local q="'" r="'\\''"; local t="${2//$q/$r}" x="${3//$q/$r}"
  $A shell "am start -n $1/chk.Main --es title '$t' --es text '$x'" 2>&1 | tail -1; sleep 3; }
diag() { echo "DIAG $1"; $A shell "cat /data/data/$PKG/shared_prefs/*iag*.xml" 2>&1 | sed 's/&quot;/"/g' | cut -c1-2500; $A shell "ls -la /data/data/$PKG/shared_prefs" ; }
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
$A root; sleep 5
for f in stubout/*-a.apk; do timeout 60 adb install -r $f; done
for p in com.maybank2u.life my.com.tngdigital.ewallet com.globe.gcash.android com.transferwise.android jp.naver.line.android; do $A shell pm grant $p android.permission.POST_NOTIFICATIONS 2>/dev/null; done
$A shell cmd notification allow_listener $LS
$A shell settings put secure enabled_notification_listeners $LS
sleep 5
$A shell input keyevent KEYCODE_HOME
echo "=== 1b. an alert kept by the live build, not yet read"
post my.com.tngdigital.ewallet "DuitNow Payment" "You have paid RM12.50 to KEDAI LAMA CONTOH."
diag old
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
echo "=== 2b. alerts under the new build, app in the background"
$A shell input keyevent KEYCODE_HOME; sleep 3
$A shell dumpsys notification | grep -a -A6 "Live notification listeners" | head -8
post com.maybank2u.life "Maybank2u: Card Transaction" "You've just spent RM 24.50 at KEDAI CONTOH PETALING JAYA MYS with your MasterCard Platinum ending 1234. View your receipt now."
post com.globe.gcash.android "You have received money in GCash!" "You have received PHP 1,250.00 of GCash from AL*I A. 0917****123."
post my.com.tngdigital.ewallet "Win big" "Spend RM20 and stand a chance to win RM50,000 this week!"
post jp.naver.line.android "Siti" "Can you pay me ฿500.00 for lunch?"
post com.transferwise.android "Card payment" "15.00 MYR spent at KEDAI WISE CONTOH. Want to split this bill? Tap to get started."
diag new
$A shell am start -n $ACT; sleep 12; texts alerts; shot 8-alerts
$A shell input swipe $((W/2)) $((H*3/4)) $((W/2)) $((H/3)) 400; sleep 3; texts alerts-down; shot 9-alerts-down
echo "PID after the alerts: $($A shell pidof $PKG)"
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
