#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
flutter create --no-pub --platforms=android --org com.flowerauto --project-name flower_auto "$tmp/flower_auto"
mkdir -p android
cp -R "$tmp/flower_auto/android/." android/
if [ ! -f .metadata ]; then cp "$tmp/flower_auto/.metadata" .metadata; fi
cp -R native/android/. android/
python3 - <<'PY'
from pathlib import Path
p=Path('android/app/build.gradle.kts')
s=p.read_text()
s=s.replace('minSdk = flutter.minSdkVersion','minSdk = 28')
# Stable release signing uses only environment variables; never a tracked key file.
anchor='    buildTypes {'
assert anchor in s, 'Flutter Gradle template changed'
s=s.replace(anchor,'''    signingConfigs {
        create("flowerRelease") {
            val keyPath = System.getenv("FLOWER_KEYSTORE_PATH")
            if (!keyPath.isNullOrBlank()) {
                storeFile = file(keyPath)
                storePassword = System.getenv("FLOWER_STORE_PASSWORD")
                keyAlias = System.getenv("FLOWER_KEY_ALIAS")
                keyPassword = System.getenv("FLOWER_KEY_PASSWORD")
            }
        }
    }
'''+anchor)
old='signingConfig = signingConfigs.getByName("debug")'
assert old in s, 'Flutter release signing template changed'
s=s.replace(old,'signingConfig = signingConfigs.getByName("flowerRelease")')
s += '\n dependencies { implementation("androidx.work:work-runtime-ktx:2.9.1") }\n'
p.write_text(s)
PY
# Android 9+ uses this adaptive launcher icon; no additional image dependency.
res=android/app/src/main/res
mkdir -p "$res/drawable" "$res/mipmap-anydpi-v26"
cat > "$res/drawable/flower_icon_foreground.xml" <<'ICON'
<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="108dp" android:height="108dp" android:viewportWidth="108" android:viewportHeight="108">
  <path android:fillColor="#FFFFFF" android:pathData="M54,28 C46,28 44,37 48,43 C42,38 32,39 30,47 C28,55 35,60 43,58 C38,64 41,73 49,75 C57,77 62,70 60,62 C65,68 75,65 78,57 C81,49 75,43 67,44 C70,35 63,28 54,28 Z"/>
  <path android:fillColor="#3182F6" android:pathData="M54,45 A9,9 0,1 0,54,63 A9,9 0,1 0,54,45 Z"/>
  <path android:fillColor="#B7D8FF" android:pathData="M54,78 C57,70 65,68 72,70 C69,77 62,82 54,78 Z"/>
</vector>
ICON
cat > "$res/drawable/flower_icon_background.xml" <<'ICON'
<shape xmlns:android="http://schemas.android.com/apk/res/android" android:shape="rectangle"><solid android:color="#3182F6"/></shape>
ICON
cat > "$res/mipmap-anydpi-v26/ic_launcher.xml" <<'ICON'
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@drawable/flower_icon_background"/>
    <foreground android:drawable="@drawable/flower_icon_foreground"/>
    <monochrome android:drawable="@drawable/flower_icon_foreground"/>
</adaptive-icon>
ICON
flutter pub get
