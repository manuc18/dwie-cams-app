#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repository_root="$(cd "$script_dir/.." && pwd)"
cd "$repository_root"

flutter_bin="${DWIE_FLUTTER_BIN:-flutter}"
dart_bin="${DWIE_DART_BIN:-dart}"
sync_mode="${DWIE_SYNC_MODE:-}"
sync_endpoint="${DWIE_SYNC_ENDPOINT:-}"

if [[ "$sync_mode" != 'status-only' ]]; then
  echo "DWIE_SYNC_MODE must be status-only for a signed release." >&2
  exit 2
fi
if [[ ! "$sync_endpoint" =~ ^https://[A-Za-z0-9.-]+(:[0-9]+)?/?$ ]]; then
  echo "DWIE_SYNC_ENDPOINT must be an HTTPS origin without a path, credentials, query, or fragment." >&2
  exit 2
fi

if [[ ! -f android/key.properties ]]; then
  echo "Missing android/key.properties. See docs/firebase-app-distribution.md." >&2
  exit 2
fi

"$flutter_bin" pub get
"$dart_bin" format --output=none --set-exit-if-changed lib test integration_test tool
"$flutter_bin" analyze
"$flutter_bin" test
"$dart_bin" tool/prepare_android_release.dart
"$flutter_bin" build apk --release --no-pub \
  "--dart-define=DWIE_SYNC_MODE=$sync_mode" \
  "--dart-define=DWIE_SYNC_ENDPOINT=$sync_endpoint"

apk_path="$repository_root/build/app/outputs/flutter-apk/app-release.apk"
if [[ ! -f "$apk_path" ]]; then
  echo "Release build completed without producing $apk_path" >&2
  exit 3
fi

echo "Signed release APK: $apk_path"
