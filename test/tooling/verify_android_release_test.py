import importlib.util
import pathlib
import shutil
import subprocess
import os
import tempfile
import unittest
import zipfile

ROOT = pathlib.Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location('verify_release', ROOT / 'tool/verify_android_release.py')
verifier = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(verifier)


class ReleaseArtifactTests(unittest.TestCase):
    def apk(self, payload):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        path = pathlib.Path(directory.name) / 'fixture.apk'
        with zipfile.ZipFile(path, 'w', compression=zipfile.ZIP_DEFLATED) as apk:
            apk.writestr('lib/arm64-v8a/libapp.so', payload)
            apk.writestr('classes.dex', b' '.join(m.encode() for m in verifier.NATIVE_MARKERS))
        return path

    def test_rejects_v1_even_if_v2_markers_are_present(self):
        path = self.apk(b'android_usage_events_v2 sensing-features-v2 sensing-features-v1')
        with self.assertRaisesRegex(ValueError, 'sensing-features-v1'):
            verifier.verify_sensing(path)

    def test_missing_required_sensing_marker_cannot_pass(self):
        for payload, missing in [(b'sensing-features-v2', 'android_usage_events_v2'),
                                 (b'android_usage_events_v2', 'sensing-features-v2'),
                                 (b'android_usage_events_v2 sensing-features-v2', 'android_sensing_monitor_v1'),
                                 (b'android_usage_events_v2 sensing-features-v2 android_sensing_monitor_v1', 'ema-missed-windows-v2')]:
            with self.assertRaisesRegex(ValueError, missing):
                verifier.verify_sensing(self.apk(payload))

    def test_compressed_binary_markers_are_checked(self):
        verifier.verify_sensing(self.apk(b'android_usage_events_v2 sensing-features-v2 android_sensing_monitor_v1 ema-missed-windows-v2'))

    def test_missing_native_unlock_fix_is_rejected(self):
        path = self.apk(b' '.join(m.encode() for m in verifier.MARKERS))
        with zipfile.ZipFile(path,'w') as apk:
            apk.writestr('lib/arm64-v8a/libapp.so', b' '.join(m.encode() for m in verifier.MARKERS))
            apk.writestr('classes.dex',b'old native receiver')
        with self.assertRaisesRegex(ValueError,'Missing native android_screen_broadcasts_v2'):
            verifier.verify_sensing(path)

    def test_missing_background_lifecycle_fix_is_rejected(self):
        path = self.apk(b' '.join(m.encode() for m in verifier.MARKERS))
        with zipfile.ZipFile(path, 'w') as apk:
            apk.writestr('lib/arm64-v8a/libapp.so', b' '.join(m.encode() for m in verifier.MARKERS))
            apk.writestr('classes.dex', b'android_screen_broadcasts_v2')
        with self.assertRaisesRegex(ValueError, 'dwie_background_lifecycle_v1'):
            verifier.verify_sensing(path)

    def test_vendored_background_source_is_in_build_snapshot(self):
        snapshot = verifier.source_snapshot(ROOT)
        name = 'third_party/flutter_background/android/src/main/kotlin/de/julianassmann/flutter_background/IsolateHolderService.kt'
        self.assertIn(name, snapshot['files'])

    def test_bad_identity_and_certificate_fail_closed(self):
        badging = "package: name='org.dwie.research.dwie_cams_app' versionCode='15' versionName='1.3.9'"
        verifier.verify_identity(badging, '1.3.9', '15')
        verifier.verify_certificate('Signer #1 certificate SHA-256 digest: ' + verifier.CERTIFICATE)
        with self.assertRaises(ValueError):
            verifier.verify_identity(badging.replace(verifier.PACKAGE, 'org.wrong.app'), '1.3.9', '15')
        for version, code in [('1.3.8', '15'), ('1.3.9', '14')]:
            with self.assertRaises(ValueError):
                verifier.verify_identity(badging, version, code)
        with self.assertRaises(ValueError):
            verifier.verify_certificate('Signer #1 certificate SHA-256 digest: bad')

    def test_release_script_rejects_stale_built_apk(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        root = pathlib.Path(directory.name)
        for name in ('scripts', 'tool', 'android'):
            (root / name).mkdir()
        shutil.copy(ROOT / 'scripts/build_android_release.sh', root / 'scripts')
        shutil.copy(ROOT / 'tool/verify_android_release.py', root / 'tool')
        (root / 'android/key.properties').write_text('')
        (root / 'pubspec.yaml').write_text('version: 1.3.9+15\n')
        stale = self.apk(b'sensing-features-v1')
        runner = root / 'fake-runtime'
        runner.write_text('#!/bin/bash\nif [[ "$1" == build ]]; then\n'
                          'mkdir -p build/app/outputs/flutter-apk\n'
                          'cp "$TEST_STALE_APK" build/app/outputs/flutter-apk/app-release.apk\nfi\n')
        runner.chmod(0o755)
        environment = {**os.environ, 'DWIE_FLUTTER_BIN': str(runner),
                       'DWIE_DART_BIN': str(runner), 'DWIE_SYNC_MODE': 'status-only',
                       'DWIE_SYNC_ENDPOINT': 'https://example.invalid', 'TEST_STALE_APK': str(stale)}
        result = subprocess.run(['bash', str(root / 'scripts/build_android_release.sh')],
                                env=environment, capture_output=True, text=True)
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn('sensing-features-v1', result.stderr)
        self.assertNotIn('Signed release APK:', result.stdout)

    def test_distribution_rejects_stale_apk_before_firebase(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        root = pathlib.Path(directory.name)
        for name in ('scripts', 'tool'):
            (root / name).mkdir()
        shutil.copy(ROOT / 'scripts/distribute_firebase.sh', root / 'scripts')
        shutil.copy(ROOT / 'tool/verify_android_release.py', root / 'tool')
        stale = self.apk(b'sensing-features-v1')
        notes = root / 'notes.txt'
        notes.write_text('Synthetic release')
        marker = root / 'firebase-was-called'
        firebase = root / 'firebase'
        firebase.write_text('#!/bin/bash\ntouch "$TEST_FIREBASE_MARKER"\n')
        firebase.chmod(0o755)
        environment = {**os.environ, 'PATH': str(root) + os.pathsep + os.environ['PATH'],
                       'FIREBASE_APP_ID': 'test', 'FIREBASE_TESTER_GROUP': 'test',
                       'APK_PATH': str(stale), 'RELEASE_NOTES_FILE': str(notes),
                       'TEST_FIREBASE_MARKER': str(marker)}
        result = subprocess.run(['bash', str(root / 'scripts/distribute_firebase.sh')],
                                env=environment, capture_output=True, text=True)
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn('sensing-features-v1', result.stderr)
        self.assertFalse(marker.exists(), 'Firebase must not run before APK verification')

    def test_distribution_requires_matching_build_provenance(self):
        source = {'source_sha256': 'source-hash', 'files': {'lib/main.dart': 'file-hash'}}
        config = {'DWIE_SYNC_MODE': 'status-only', 'DWIE_SYNC_ENDPOINT': 'https://example.invalid'}
        record = {**source, 'apk_sha256': 'apk-hash', 'source_build_snapshot_verified': True,
                  'package': verifier.PACKAGE, 'version_name': '1.3.9', 'version_code': 15,
                  'certificate_sha256': verifier.CERTIFICATE, 'build_config': config}
        verifier.verify_provenance(record, source, 'apk-hash', '1.3.9', '15')
        for change in ({'source_build_snapshot_verified': False}, {'apk_sha256': 'stale'},
                       {'source_sha256': 'wrong-tree'}, {'build_config': {}}):
            with self.assertRaises(ValueError):
                verifier.verify_provenance({**record, **change}, source, 'apk-hash', '1.3.9', '15')

    def test_finder_metadata_does_not_change_source_identity(self):
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            (root / 'lib').mkdir()
            (root / 'lib/main.dart').write_text('source')
            before = verifier.source_snapshot(root)
            (root / 'lib/.DS_Store').write_bytes(b'finder metadata')
            self.assertEqual(before, verifier.source_snapshot(root))

    def test_source_changes_invalidate_snapshot(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        root = pathlib.Path(directory.name)
        (root / 'lib').mkdir()
        source = root / 'lib/main.dart'
        source.write_text('first')
        snapshot = verifier.source_snapshot(root)
        source.write_text('second')
        self.assertNotEqual(snapshot['source_sha256'], verifier.source_snapshot(root)['source_sha256'])


if __name__ == '__main__':
    unittest.main()
