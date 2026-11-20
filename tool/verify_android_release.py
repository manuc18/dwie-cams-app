#!/usr/bin/env python3
"""Fail closed on stale sensing APKs; record the verified artifact and source."""
import argparse
import hashlib
import json
import os
import pathlib
import re
import subprocess
import sys
import zipfile

PACKAGE = 'org.dwie.research.dwie_cams_app'
CERTIFICATE = '49c12d9c0c565628a44452ff75d478052f5379f9275f4ae8af30fc01a07068ee'
MARKERS = ('android_usage_events_v2', 'sensing-features-v2', 'android_sensing_monitor_v1', 'ema-missed-windows-v2', 'responsive-export-v1')
NATIVE_MARKERS = ('android_screen_broadcasts_v2', 'dwie_background_lifecycle_v1', 'step-counter-checkpoints-v1', 'dwie_recovery_v1')


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def verify_sensing(apk, task_results_pilot=False):
    with zipfile.ZipFile(apk) as archive:
        libraries = [n for n in archive.namelist() if re.fullmatch(r'lib/[^/]+/libapp\.so', n)]
        if not libraries:
            raise ValueError('APK has no Flutter release application library')
        for name in archive.namelist():
            if name.endswith('/'):
                continue
            data = archive.read(name)
            if any('sensing-features-v1'.encode(encoding) in data for encoding in ('utf-8', 'utf-16-le')):
                raise ValueError(f'Forbidden sensing-features-v1 literal in {name}')
            if name in libraries:
                pilot_marker = b'Server received all eligible task scores.'
                has_pilot = pilot_marker in data or pilot_marker.decode().encode('utf-16-le') in data
                if has_pilot != task_results_pilot:
                    raise ValueError(f'Unexpected task score pilot mode in {name}')
                for marker in MARKERS:
                    if not any(marker.encode(encoding) in data for encoding in ('utf-8', 'utf-16-le')):
                        raise ValueError(f'Missing {marker} in {name}')

        dex = b''.join(archive.read(n) for n in archive.namelist() if n.endswith('.dex'))
        for marker in NATIVE_MARKERS:
            if marker.encode() not in dex:
                raise ValueError(f'Missing native {marker} in APK DEX')


def verify_identity(output, version, code):
    package = re.search(r"^package: name='([^']+)' versionCode='([^']+)' versionName='([^']+)'", output, re.M)
    if not package or package.groups() != (PACKAGE, code, version):
        raise ValueError(f'APK package/version does not match {PACKAGE} {version}+{code}')


def verify_certificate(output):
    digests = re.findall(r'certificate SHA-256 digest:\s*([0-9a-fA-F:]+)', output)
    if not digests or any(d.replace(':', '').lower() != CERTIFICATE for d in digests):
        raise ValueError('APK signing certificate is not the production certificate')


def verify_build_config(config):
    if (not isinstance(config, dict) or config.get('DWIE_SYNC_MODE') != 'status-only' or
            not isinstance(config.get('DWIE_SYNC_ENDPOINT'), str) or not re.fullmatch(
                r'https://[A-Za-z0-9.-]+(?::[0-9]+)?/?', config['DWIE_SYNC_ENDPOINT'])):
        raise ValueError('Build provenance requires status-only mode and a public HTTPS origin')


def verify_provenance(record, source, apk_hash, version, code):
    expected = {'apk_sha256': apk_hash, 'package': PACKAGE, 'version_name': version,
                'version_code': int(code), 'certificate_sha256': CERTIFICATE,
                'source_build_snapshot_verified': True, **source}
    if not isinstance(record, dict) or any(record.get(key) != value for key, value in expected.items()):
        raise ValueError('APK build provenance does not match this artifact and source; rebuild before distributing')
    verify_build_config(record.get('build_config'))


def source_snapshot(root):
    files = []
    for directory in ('lib', 'android/app/src', 'scripts', 'tool', 'test', 'integration_test', 'assets', 'third_party/flutter_background'):
        path = root / directory
        if path.exists():
            files.extend(p for p in path.rglob('*') if p.is_file() and
                         '__pycache__' not in p.parts and p.name not in ('GeneratedPluginRegistrant.java', '.DS_Store'))
    for name in ('pubspec.yaml', 'pubspec.lock', 'android/app/build.gradle.kts',
                 'android/build.gradle.kts', 'android/settings.gradle.kts', 'android/gradle.properties',
                 'android/gradlew', 'android/gradlew.bat', 'android/gradle/wrapper/gradle-wrapper.properties',
                 'android/gradle/wrapper/gradle-wrapper.jar'):
        if (root / name).is_file():
            files.append(root / name)
    hashes = {p.relative_to(root).as_posix(): sha256(p.read_bytes()) for p in sorted(set(files))}
    digest = sha256(json.dumps(hashes, sort_keys=True, separators=(',', ':')).encode())
    return {'source_sha256': digest, 'files': hashes}


def android_tool(root, name):
    sdk = os.environ.get('ANDROID_SDK_ROOT') or os.environ.get('ANDROID_HOME')
    local = root / 'android/local.properties'
    if not sdk and local.exists():
        match = re.search(r'^sdk.dir=(.+)$', local.read_text(), re.M)
        if match:
            sdk = match.group(1).replace('\\:', ':').replace('\\\\', '\\')
    if not sdk:
        raise ValueError('Android SDK is required: set ANDROID_SDK_ROOT or android/local.properties')
    candidates = list((pathlib.Path(sdk) / 'build-tools').glob(f'*/{name}'))
    candidates.sort(key=lambda p: tuple(int(n) for n in re.findall(r'\d+', p.parent.name)))
    if not candidates:
        raise ValueError(f'Android build tool missing: {name}')
    return str(candidates[-1])


def run(command):
    result = subprocess.run(command, capture_output=True, text=True)
    if result.returncode:
        raise ValueError(f'{pathlib.Path(command[0]).name} failed: {result.stderr.strip()}')
    return result.stdout + result.stderr


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=('snapshot', 'verify'))
    parser.add_argument('--root', type=pathlib.Path, default=pathlib.Path(__file__).resolve().parents[1])
    parser.add_argument('--apk', type=pathlib.Path)
    parser.add_argument('--source-snapshot', type=pathlib.Path)
    parser.add_argument('--output', type=pathlib.Path)
    parser.add_argument('--require-provenance', action='store_true', help='Require a matching build receipt; never rewrite it')
    parser.add_argument('--sync-mode', default=os.environ.get('DWIE_SYNC_MODE'))
    parser.add_argument('--sync-endpoint', default=os.environ.get('DWIE_SYNC_ENDPOINT'))
    parser.add_argument('--expected-version', help='Explicit version+code for checking an older artifact')
    args = parser.parse_args()
    root = args.root.resolve()
    source = source_snapshot(root)
    config = {'DWIE_SYNC_MODE': args.sync_mode, 'DWIE_SYNC_ENDPOINT': args.sync_endpoint}
    pilot = os.environ.get('DWIE_TASK_RESULTS_PILOT', 'false')
    if pilot not in ('true', 'false'):
        raise ValueError('DWIE_TASK_RESULTS_PILOT must be true or false')
    if pilot == 'true':
        config['DWIE_TASK_RESULTS_PILOT'] = pilot
    if args.action == 'snapshot':
        if not args.output:
            parser.error('snapshot requires --output')
        verify_build_config(config)
        args.output.write_text(json.dumps({**source, 'build_config': config}, indent=2) + '\n')
        return
    if not args.apk or not args.apk.is_file():
        parser.error('verify requires an existing --apk')
    # Never leave a stale success receipt beside a rejected/rebuilt APK.
    receipt = args.output or pathlib.Path(str(args.apk) + '.provenance.json')
    if not args.require_provenance:
        receipt.unlink(missing_ok=True)
    verify_sensing(args.apk, pilot == 'true')
    version = args.expected_version
    if not version:
        match = re.search(r'^version:\s*([^\s#]+)', (root / 'pubspec.yaml').read_text(), re.M)
        version = match.group(1) if match else ''
    if not re.fullmatch(r'\d+\.\d+\.\d+\+\d+', version):
        raise ValueError('Expected pubspec version must contain versionName+versionCode')
    name, code = version.split('+')
    verify_identity(run([android_tool(root, 'aapt2'), 'dump', 'badging', str(args.apk)]), name, code)
    verify_certificate(run([android_tool(root, 'apksigner'), 'verify', '--verbose', '--print-certs', str(args.apk)]))
    apk_hash = sha256(args.apk.read_bytes())
    if args.require_provenance:
        verify_provenance(json.loads(receipt.read_text()), source, apk_hash, name, code)
        print(f'Verified release APK and build provenance: {args.apk}')
        return
    if args.source_snapshot:
        verify_build_config(config)
        before = json.loads(args.source_snapshot.read_text())
        if before != {**source, 'build_config': config}:
            raise ValueError('Source changed during the release build; rebuild before distributing')
    commit = run(['git', '-C', str(root), 'rev-parse', 'HEAD']).strip() if args.source_snapshot else None
    record = {
        'apk_sha256': apk_hash, 'package': PACKAGE,
        'version_name': name, 'version_code': int(code), 'certificate_sha256': CERTIFICATE,
        'sensing_markers': list(MARKERS), 'source_commit': commit,
        'source_build_snapshot_verified': args.source_snapshot is not None,
        'build_config': config if args.source_snapshot else None,
        **(source if args.source_snapshot else {'source_sha256': None}),
    }
    receipt.write_text(json.dumps(record, indent=2, sort_keys=True) + '\n')
    print(f'Verified release APK: {args.apk}\nProvenance: {receipt}')


if __name__ == '__main__':
    try:
        main()
    except (ValueError, OSError, zipfile.BadZipFile) as error:
        print(f'Release verification failed: {error}', file=sys.stderr)
        sys.exit(2)
