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
s += '\n dependencies { implementation("androidx.work:work-runtime-ktx:2.9.1") }\n'
p.write_text(s)
PY
flutter pub get
