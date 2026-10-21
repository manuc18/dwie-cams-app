#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repository_root="$(cd "$script_dir/.." && pwd)"
apk_path="${APK_PATH:-$repository_root/build/app/outputs/flutter-apk/app-release.apk}"
release_notes_file="${RELEASE_NOTES_FILE:-$repository_root/release-notes.txt}"

if [[ -z "${FIREBASE_APP_ID:-}" ]]; then
  echo "Missing FIREBASE_APP_ID. Find it in Firebase Project settings." >&2
  exit 2
fi
if [[ -z "${FIREBASE_TESTER_GROUP:-}" ]]; then
  echo "Missing FIREBASE_TESTER_GROUP. Use the Firebase tester group alias." >&2
  exit 2
fi
if [[ ! -f "$apk_path" ]]; then
  echo "Signed APK not found: $apk_path" >&2
  exit 2
fi
if [[ ! -f "$release_notes_file" ]]; then
  echo "Release notes file not found: $release_notes_file" >&2
  exit 2
fi
python3 "$repository_root/tool/verify_android_release.py" verify --root "$repository_root" \
  --apk "$apk_path" --require-provenance
if ! command -v firebase >/dev/null 2>&1; then
  echo "Firebase CLI is not installed or not on PATH." >&2
  exit 2
fi

firebase appdistribution:distribute "$apk_path" \
  --app "$FIREBASE_APP_ID" \
  --groups "$FIREBASE_TESTER_GROUP" \
  --release-notes-file "$release_notes_file"
