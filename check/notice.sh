set -x
P=com.aydiljoe.duitful
mkdir -p shots
adb install -r app_flutter/build/app/outputs/flutter-apk/app-debug.apk
adb shell pm grant $P android.permission.POST_NOTIFICATIONS
for s in gamer captain kira; do
  if [ $s = kira ]; then adb shell am start -W -S -n $P/.NoticeStage; else adb shell am start -W -S -n $P/.NoticeStage --es look $s; fi
  sleep 3; adb shell cmd statusbar expand-notifications; sleep 3
  adb exec-out screencap -p > shots/notice__$s.png; adb shell cmd statusbar collapse; sleep 1
done
adb logcat -d | grep -E "AndroidRuntime|DuitfulQuick" | tail -20
true
