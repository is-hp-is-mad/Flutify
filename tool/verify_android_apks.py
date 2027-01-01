"""Verify all four release APKs use the pinned certificate and intended version codes and names."""
import hashlib
import os
from pathlib import Path
import re
import subprocess
import sys


def verify_certificate(output, expected):
    # New apksigner versions prefix labels with the signature scheme (V2 Signer:).
    # Inspect certificate digests only (never public-key or source-stamp hashes).
    lines = [line.strip() for line in output.splitlines()
             if re.match(r'^(?:Signer |V\d+(?:\.\d+)? Signer:)', line.strip())
             and ' certificate SHA-256 digest:' in line]
    certificates = [line.rsplit(':', 1)[-1].strip().lower() for line in lines]
    if not certificates or any(cert != expected for cert in certificates):
        raise ValueError(f'signing certificate mismatch: expected {expected}, got {certificates}')


def version_name_for_tag(tag):
    """Android versionName for a release tag: the tag without its leading v (v0.19.394-selftest -> 0.19.394-selftest).

    Third-party stores that track GitHub releases compare this with the release tag (issue #116).
    """
    match = re.fullmatch(r'v(\d+\.\d+\.\d+(?:-(?:beta|selftest))?)', tag or '')
    if match is None:
        raise ValueError(f'unexpected release tag {tag!r}')
    return match[1]


def verify_version_name(metadata, expected):
    name = re.search(r"versionName='([^']*)'", metadata)
    if name is None or name[1] != expected:
        raise ValueError(f'versionName mismatch: expected {expected}, got {name[1] if name else None}')


def verify_tv_and_lowest_android(metadata, lowest_sdk):
    """The APK shows on the home screen of TVs and installs from the intended Android version on."""
    sdk = re.search(r"^(?:minSdkVersion|sdkVersion):'(\d+)'", metadata, re.MULTILINE)
    if sdk is None or int(sdk[1]) != lowest_sdk:
        raise ValueError(f'lowest Android API mismatch: expected {lowest_sdk}, got {sdk[1] if sdk else None}')
    if 'leanback-launchable-activity:' not in metadata:
        raise ValueError('missing the entry for the home screen of TVs')
    if re.search(r"uses-feature: name='android\.hardware\.touchscreen'", metadata):
        raise ValueError('requires a touchscreen, which TVs do not have')


def verify(directory, build_number, version_name):
    expected = os.environ['ANDROID_SIGNING_CERT_SHA256'].replace(':', '').lower()
    if not re.fullmatch('[0-9a-f]{64}', expected):
        raise ValueError('Missing or invalid pinned Android certificate SHA-256')
    sdk = Path(os.environ.get('ANDROID_HOME') or os.environ['ANDROID_SDK_ROOT'])
    versions = sorted((sdk / 'build-tools').iterdir(),
                      key=lambda path: [int(n) for n in re.findall(r'\d+', path.name)])
    build_tools = versions[-1]
    suffix = '.bat' if os.name == 'nt' else ''
    apks = {
        'app-release.apk': 0,
        'app-armeabi-v7a-release.apk': 1000,
        'app-arm64-v8a-release.apk': 2000,
        'app-x86_64-release.apk': 4000,
    }
    for name, abi_offset in apks.items():
        apk = directory / name
        output = subprocess.check_output(
            [str(build_tools / ('apksigner' + suffix)), 'verify', '--verbose', '--print-certs', str(apk)],
            text=True)
        try:
            verify_certificate(output, expected)
        except ValueError as error:
            raise ValueError(f'{name}: {error}; verifier output: {output}') from error
        metadata = subprocess.check_output(
            [str(build_tools / ('aapt.exe' if os.name == 'nt' else 'aapt')), 'dump', 'badging', str(apk)], text=True)
        code = re.search(r"versionCode='(\d+)'", metadata)
        if code is None or int(code[1]) != build_number + abi_offset:
            raise ValueError(f'{name}: unexpected versionCode')
        try:
            verify_version_name(metadata, version_name)
            # Android 6 for the 32-bit package, Android 7 for the others
            verify_tv_and_lowest_android(metadata, 23 if name == 'app-armeabi-v7a-release.apk' else 24)
        except ValueError as error:
            raise ValueError(f'{name}: {error}') from error
        resources = subprocess.check_output(
            [str(build_tools / ('aapt.exe' if os.name == 'nt' else 'aapt')), 'dump', 'resources', str(apk)], text=True)
        for icon in ('ic_stat_music', 'audio_service_play_arrow', 'audio_service_pause',
                     'audio_service_skip_previous', 'audio_service_skip_next', 'audio_service_stop'):
            if f'drawable/{icon}' not in resources:
                raise ValueError(f'{name}: missing media notification icon {icon}')
        digest = hashlib.sha256(apk.read_bytes()).hexdigest()
        print(f'{name}: signature verified, versionCode={code[1]}, versionName={version_name}, SHA256={digest}')
    print('All four APKs use the pinned signing certificate.')


if __name__ == '__main__':
    verify(Path(sys.argv[1]), int(sys.argv[2]), version_name_for_tag(sys.argv[3]))
