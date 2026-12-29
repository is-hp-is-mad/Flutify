"""Verify the iOS package without a signing identity: layout, identity, version, minimum system, widgets and arm64 code."""
import argparse
from pathlib import Path
import plistlib
import re
import struct
import zipfile

BUNDLE_ID = 'com.flutify.music.flutifyApp'
MINIMUM_OS = '15.0'
APP = 'Payload/Runner.app/'
WIDGETS = f'{APP}PlugIns/FlutifyWidgets.appex/'
WIDGETS_MINIMUM_OS = '17.0'
# Signing tools take the App Group from the ad-hoc signature
APP_GROUP_KEY = b'<key>com.apple.security.application-groups</key>'
CPU_ARM64 = 0x0100000C
MACHO_64 = 0xFEEDFACF
FAT = 0xCAFEBABE
PLATFORM_IOS = 2
LC_VERSION_MIN_IPHONEOS = 0x25
LC_BUILD_VERSION = 0x32


def bundle_version(tag):
    """CFBundleShortVersionString allows digits only: v0.19.540-selftest -> 0.19.540."""
    match = re.fullmatch(r'v(\d+\.\d+\.\d+)(?:-(?:beta|selftest))?', tag or '')
    if match is None:
        raise ValueError(f'unexpected release tag {tag!r}')
    return match[1]


def device_slice(name, data):
    """The arm64 part of a universal binary, or the binary itself when it holds one architecture."""
    magic, count = struct.unpack('>2I', data[:8])
    if magic != FAT:
        return data
    for index in range(count):
        cpu, _, offset, size, _ = struct.unpack('>5I', data[8 + index * 20:28 + index * 20])
        if cpu == CPU_ARM64:
            return data[offset:offset + size]
    raise ValueError(f'{name}: no arm64 code in this universal binary')


def check_binary(name, data):
    """Accept arm64 Mach-O code built for iOS devices only (not the simulator)."""
    data = device_slice(name, data)
    if struct.unpack('<I', data[:4])[0] != MACHO_64:
        raise ValueError(f'{name}: not a 64-bit Mach-O binary')
    cpu, _, _, commands = struct.unpack('<4I', data[4:20])
    if cpu != CPU_ARM64:
        raise ValueError(f'{name}: CPU type 0x{cpu:08X} is not arm64')
    offset = 32
    for _ in range(commands):
        command, size, value = struct.unpack('<3I', data[offset:offset + 12])
        if command == LC_VERSION_MIN_IPHONEOS or (command == LC_BUILD_VERSION and value == PLATFORM_IOS):
            return
        if command == LC_BUILD_VERSION:
            raise ValueError(f'{name}: built for platform {value}, not iOS devices')
        offset += size
    raise ValueError(f'{name}: no target platform recorded')


def verify(path, tag, build_number):
    with zipfile.ZipFile(path) as ipa:
        names = ipa.namelist()
        if f'{WIDGETS}Info.plist' not in names:
            raise ValueError('the widget extension is missing')
        outside = [name for name in names if name != 'Payload/' and not name.startswith(APP)]
        if outside:
            raise ValueError(f'unexpected entries outside the app: {outside[:5]}')
        if f'{APP}embedded.mobileprovision' in names:
            raise ValueError('the package contains a provisioning profile')
        info = plistlib.loads(ipa.read(f'{APP}Info.plist'))
        expected = {
            'CFBundleIdentifier': BUNDLE_ID,
            'CFBundleShortVersionString': bundle_version(tag),
            'CFBundleVersion': build_number,
            'MinimumOSVersion': MINIMUM_OS,
        }
        for key, value in expected.items():
            if info.get(key) != value:
                raise ValueError(f'{key}: expected {value}, got {info.get(key)}')
        if 'audio' not in info.get('UIBackgroundModes', []):
            raise ValueError('background audio is not declared')
        frameworks = [name for name in names
                      if re.fullmatch(re.escape(APP) + r'Frameworks/([^/]+)\.framework/\1', name)]
        for required in ('App', 'Flutter', 'rust_lib_flutify'):
            if f'{APP}Frameworks/{required}.framework/{required}' not in frameworks:
                raise ValueError(f'{required}.framework is missing')
        widgets = plistlib.loads(ipa.read(f'{WIDGETS}Info.plist'))
        for key, value in {**expected, 'CFBundleIdentifier': f'{BUNDLE_ID}.Widgets',
                           'MinimumOSVersion': WIDGETS_MINIMUM_OS}.items():
            if widgets.get(key) != value:
                raise ValueError(f'widgets {key}: expected {value}, got {widgets.get(key)}')
        if not any(name.startswith(f'{APP}Metadata.appintents/') for name in names):
            raise ValueError('the actions for Shortcuts are missing')
        signed = [APP + info['CFBundleExecutable'], WIDGETS + widgets['CFBundleExecutable']]
        for name in signed:
            if APP_GROUP_KEY not in ipa.read(name):
                raise ValueError(f'{name.removeprefix(APP)}: no App Group entitlement')
        binaries = [*signed, *frameworks]
        for name in binaries:
            check_binary(name.removeprefix(APP), ipa.read(name))
    print(f'Verified {Path(path).name}: {expected}, {len(binaries)} arm64 binaries, no signing identity.')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('ipa', type=Path)
    parser.add_argument('tag')
    parser.add_argument('build_number')
    args = parser.parse_args()
    verify(args.ipa, args.tag, args.build_number)
