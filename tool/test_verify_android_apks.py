import unittest

from verify_android_apks import (verify_certificate, verify_tv_and_lowest_android, verify_version_name,
                                 version_name_for_tag)


class CertificateTest(unittest.TestCase):
    pinned = 'ab' * 32

    def test_legacy_and_sdk_range_signers(self):
        for label in ('#1', '(minSdkVersion=28, maxSdkVersion=32)',
                      '(minSdkVersion=33, maxSdkVersion=2147483647)'):
            with self.subTest(label=label):
                verify_certificate(f'Signer {label} certificate SHA-256 digest: {self.pinned.upper()}', self.pinned)

    def test_all_sdk_ranges_must_match(self):
        lines = [f'Signer ({sdk}) certificate SHA-256 digest: {self.pinned}'
                 for sdk in ('minSdkVersion=28, maxSdkVersion=32', 'minSdkVersion=33, maxSdkVersion=2147483647')]
        verify_certificate('\n'.join(lines), self.pinned)
        with self.assertRaises(ValueError):
            verify_certificate('\n'.join(lines) + '\nSigner #2 certificate SHA-256 digest: ' + 'cd' * 32, self.pinned)

    def test_apksigner_v2_v3_labels(self):
        lines = [f'{label} certificate SHA-256 digest: {self.pinned}'
                 for label in ('V2 Signer:', 'V3 Signer:', 'V3.1 Signer:')]
        verify_certificate('Verifies\nNumber of signers: 1\n' + '\n'.join(lines), self.pinned)
        with self.assertRaises(ValueError):
            verify_certificate('\n'.join(lines) + '\nV3 Signer: certificate SHA-256 digest: ' + 'cd' * 32, self.pinned)

    def test_missing_wrong_malformed_or_other_hashes_fail(self):
        for output in ('', 'Signer #1 certificate SHA-256 digest: broken',
                       'Signer #1 certificate SHA-256 digest: ' + 'cd' * 32,
                       'Signer #1 public key SHA-256 digest: ' + self.pinned,
                       'Source Stamp Signer certificate SHA-256 digest: ' + self.pinned):
            with self.subTest(output=output), self.assertRaises(ValueError):
                verify_certificate(output, self.pinned)


class VersionNameTest(unittest.TestCase):
    def test_tag_becomes_version_name(self):
        self.assertEqual(version_name_for_tag('v0.19.394-selftest'), '0.19.394-selftest')
        self.assertEqual(version_name_for_tag('v0.19.370-beta'), '0.19.370-beta')
        self.assertEqual(version_name_for_tag('v0.18.264'), '0.18.264')

    def test_bad_tags_fail(self):
        for tag in ('', '0.19.394', 'v0.19', 'v0.19.394-rc', 'v0.19.394-selftest\n'):
            with self.subTest(tag=tag), self.assertRaises(ValueError):
                version_name_for_tag(tag)

    def test_apk_version_name_must_match(self):
        metadata = "package: name='com.flutify.music.flutify_app' versionCode='3940000' versionName='0.19.394-selftest'"
        verify_version_name(metadata, '0.19.394-selftest')
        for expected in ('0.0.22', '0.19.394'):
            with self.subTest(expected=expected), self.assertRaises(ValueError):
                verify_version_name(metadata, expected)
        with self.assertRaises(ValueError):
            verify_version_name("package: name='x' versionCode='1'", '0.19.394-selftest')


class TvTest(unittest.TestCase):
    metadata = ("sdkVersion:'23'\ntargetSdkVersion:'36'\n"
                "leanback-launchable-activity: name='MainActivity'  label='Flutify' icon='' banner='b.png'\n"
                "  uses-feature-not-required: name='android.hardware.touchscreen'\n")

    def test_tv_entry_and_lowest_version(self):
        verify_tv_and_lowest_android(self.metadata, 23)
        verify_tv_and_lowest_android(self.metadata.replace('sdkVersion:\'23', 'minSdkVersion:\'23', 1), 23)
        for broken in (self.metadata.replace("'23'", "'24'"),
                       self.metadata.replace('leanback-', ''),
                       self.metadata.replace('-not-required', '')):
            with self.subTest(broken=broken), self.assertRaises(ValueError):
                verify_tv_and_lowest_android(broken, 23)


if __name__ == '__main__':
    unittest.main()
