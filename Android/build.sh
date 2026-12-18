#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
OUT=$(mktemp -d)
trap 'rm -rf -- "$OUT"' EXIT
SDK="$ANDROID_HOME/platforms/android-35/android.jar"
export PATH="$ANDROID_HOME/build-tools/35.0.0:$PATH"
mkdir -p "$OUT/res/drawable-nodpi" "$OUT/classes" "$OUT/dex"
cp ../Play/Mark.png "$OUT/res/drawable-nodpi/mark.png"
cp ../Play/Sunset.png "$OUT/res/drawable-nodpi/sunset.png"
cp ../Play/Eclipse.png "$OUT/res/drawable-nodpi/eclipse.png"
aapt2 compile --dir "$OUT/res" -o "$OUT/resources.zip"
aapt2 link -o "$OUT/base.apk" -I "$SDK" --manifest AndroidManifest.xml --java "$OUT/gen" "$OUT/resources.zip"
javac -encoding UTF-8 --release 8 -cp "$SDK" -d "$OUT/classes" "$OUT/gen/dev/obsidianx/mobile/R.java" src/*.java
jar cf "$OUT/classes.jar" -C "$OUT/classes" .
d8 --lib "$SDK" --min-api 26 --output "$OUT/dex" "$OUT/classes.jar"
(cd "$OUT/dex" && zip -q "$OUT/base.apk" classes.dex)
zipalign -f 4 "$OUT/base.apk" "$OUT/aligned.apk"
keytool -genkeypair -keystore "$OUT/debug.jks" -keyalg RSA -keysize 2048 -alias preview -storepass android -keypass android -dname "CN=ObsidianX Development" -validity 365 >/dev/null
apksigner sign --ks "$OUT/debug.jks" --ks-pass pass:android --out ../test.apk "$OUT/aligned.apk"
apksigner verify --verbose ../test.apk
aapt2 dump badging ../test.apk | grep 'package: name=.dev.obsidianx.mobile'
