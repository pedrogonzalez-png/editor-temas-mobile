#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")"
command -v flutter >/dev/null || { echo 'Flutter SDK não encontrado no PATH. Instale/configure o Flutter e o Android SDK.'; exit 1; }
if [[ ! -d android ]]; then
  tmp=$(mktemp -d)
  trap 'rm -rf -- "$tmp"' EXIT
  flutter create --platforms=android --org com.end4local --project-name editor_temas_mobile "$tmp/editor_temas_mobile"
  cp -a "$tmp/editor_temas_mobile/android" ./android
fi
python3 tools/prepare_android.py
flutter pub get
flutter test
flutter analyze --no-fatal-infos --no-fatal-warnings
flutter build apk --release
printf '\nAPK: %s/build/app/outputs/flutter-apk/app-release.apk\n' "$PWD"
