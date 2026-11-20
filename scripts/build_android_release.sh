#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repository_root="$(cd "$script_dir/.." && pwd)"
cd "$repository_root"

flutter_bin="${DWIE_FLUTTER_BIN:-flutter}"
dart_bin="${DWIE_DART_BIN:-dart}"
sync_mode="${DWIE_SYNC_MODE:-}"
sync_endpoint="${DWIE_SYNC_ENDPOINT:-}"
task_results_pilot="${DWIE_TASK_RESULTS_PILOT:-false}"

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
if [[ "$task_results_pilot" != true && "$task_results_pilot" != false ]]; then
  echo "DWIE_TASK_RESULTS_PILOT must be true or false." >&2
  exit 2
fi
export DWIE_TASK_RESULTS_PILOT="$task_results_pilot"

"$flutter_bin" pub get
"$dart_bin" format --output=none --set-exit-if-changed lib test integration_test tool
"$flutter_bin" analyze
"$flutter_bin" test
"$dart_bin" tool/prepare_android_release.dart
apk_path="$repository_root/build/app/outputs/flutter-apk/app-release.apk"
rm -f "$apk_path" "$apk_path.provenance.json"
source_snapshot="$(mktemp "${TMPDIR:-/tmp}/dwie-release-source.XXXXXX")"
trap 'rm -f "$source_snapshot"' EXIT
python3 tool/verify_android_release.py snapshot --output "$source_snapshot" \
  --sync-mode "$sync_mode" --sync-endpoint "$sync_endpoint"
"$flutter_bin" build apk --release --no-pub \
  "--dart-define=DWIE_SYNC_MODE=$sync_mode" \
  "--dart-define=DWIE_SYNC_ENDPOINT=$sync_endpoint" \
  "--dart-define=DWIE_TASK_RESULTS_PILOT=$task_results_pilot"

if [[ ! -f "$apk_path" ]]; then
  echo "Release build completed without producing $apk_path" >&2
  exit 3
fi

python3 tool/verify_android_release.py verify --apk "$apk_path" \
  --source-snapshot "$source_snapshot" \
  --sync-mode "$sync_mode" --sync-endpoint "$sync_endpoint"
echo "Signed release APK: $apk_path"
