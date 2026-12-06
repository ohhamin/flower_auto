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
flutter pub get
