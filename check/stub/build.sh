# Tiny apps that carry a bank app's id and post a made-up alert.
set -eu
SDK=${ANDROID_HOME:-$ANDROID_SDK_ROOT}
BT=$(ls -d $SDK/build-tools/* | sort -V | tail -1)
JAR=$(ls -d $SDK/platforms/android-3[4-6]/android.jar | sort -V | tail -1)
W=stubout; mkdir -p $W/cls
javac -source 8 -target 8 -cp "$JAR" -d $W/cls check/stub/Main.java
$BT/d8 --min-api 26 --lib "$JAR" --output $W $W/cls/chk/*.class
for p in com.maybank2u.life my.com.tngdigital.ewallet com.globe.gcash.android com.transferwise.android jp.naver.line.android; do
  cat > $W/AndroidManifest.xml <<X
<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="$p">
<uses-sdk android:minSdkVersion="26" android:targetSdkVersion="34"/>
<uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
<application android:label="stub"><activity android:name="chk.Main" android:exported="true"/></application></manifest>
X
  $BT/aapt2 link -o $W/$p.apk -I "$JAR" --manifest $W/AndroidManifest.xml
  (cd $W && zip -q $p.apk classes.dex)
  $BT/zipalign -f 4 $W/$p.apk $W/$p-a.apk
  $BT/apksigner sign --ks "$RUNNER_TEMP/check.keystore" --ks-pass pass:checkcheck --key-pass pass:checkcheck $W/$p-a.apk
done
ls -la $W/*-a.apk
