#!/usr/bin/env bash
set -euo pipefail
pkg=dev.obsidianx.runtime.v2.debug
export PATH="$ANDROID_HOME/build-tools/35.0.0:$ANDROID_HOME/platform-tools:$PATH"
sdk="$ANDROID_HOME/platforms/android-35/android.jar"
mkdir -p qa/classes qa/dex
cat > qa/AndroidManifest.xml <<EOF
<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="dev.obsidianx.screens">
  <uses-sdk android:minSdkVersion="26" android:targetSdkVersion="35"/>
  <instrumentation android:name=".ScreenTest" android:targetPackage="$pkg"/>
  <application android:label="OX tests"/>
</manifest>
EOF
javac -encoding UTF-8 --release 8 -cp "$sdk" -d qa/classes Android/qa/ScreenTest.java
d8 --min-api 26 --lib "$sdk" --output qa/dex qa/classes/dev/obsidianx/screens/*.class
aapt2 link -I "$sdk" --manifest qa/AndroidManifest.xml -o qa/test.apk
zip -qj qa/test.apk qa/dex/classes.dex
# Ephemeral certificates for this emulator only. Do not modify the release artifact.
keytool -genkeypair -keystore qa/temp.jks -storepass testing -keypass testing -alias qa -dname CN=QA -keyalg RSA -validity 2
apksigner sign --ks qa/temp.jks --ks-pass pass:testing qa/test.apk
apksigner sign --ks qa/temp.jks --ks-pass pass:testing --out qa/host.apk ObsidianX-Android-0.4-arm64.apk
adb uninstall "$pkg"
adb install --no-streaming qa/host.apk
adb install qa/test.apk
adb shell am instrument -w dev.obsidianx.screens/.ScreenTest > qa/result.txt &
testpid=$!
for i in {1..30}; do
  if adb shell dumpsys activity activities | grep 'mResumedActivity.*dev.obsidianx.mobile.Home' >/dev/null; then break; fi
  sleep 1
done
sleep 1
for page in Home Players System Versions; do
  adb exec-out screencap -p > "shots/$page.png"
  sleep 4
done
wait "$testpid"
cat qa/result.txt
grep -q 'screens=complete' qa/result.txt
