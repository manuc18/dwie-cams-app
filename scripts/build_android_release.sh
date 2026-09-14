#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repository_root="$(cd "$script_dir/.." && pwd)"
cd "$repository_root"

if [[ ! -f android/key.properties ]]; then
  echo "Missing android/key.properties. See docs/firebase-app-distribution.md." >&2
  exit 2
fi

flutter pub get
dart format --output=none --set-exit-if-changed lib test integration_test tool
flutter analyze
flutter test
flutter build apk --release

apk_path="$repository_root/build/app/outputs/flutter-apk/app-release.apk"
if [[ ! -f "$apk_path" ]]; then
  echo "Release build completed without producing $apk_path" >&2
  exit 3
fi

echo "Signed release APK: $apk_path"
