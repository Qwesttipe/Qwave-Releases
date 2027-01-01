import io
import plistlib
import struct
import unittest
import zipfile

from check_ipa import check_ipa


def executable(cpu=0x0100000C, platform=2, minimum=17 << 16, kind=2):
    build = struct.pack("<6I", 0x32, 24, platform, minimum, 26 << 16, 0)
    header = struct.pack("<8I", 0xFEEDFACF, cpu, 0, kind, 1, len(build), 0, 0)
    return header + build


def package(binary=None, permissions=0o755, assets=b"catalog", extra=None, **changes):
    info = {
        "CFBundleIdentifier": "io.github.qwesttipe.qwave",
        "CFBundleDisplayName": "Qwave",
        "CFBundleExecutable": "Qwave",
        "CFBundlePackageType": "APPL",
        "CFBundleSupportedPlatforms": ["iPhoneOS"],
        "MinimumOSVersion": "17.0",
        "UIDeviceFamily": [1],
        "UIBackgroundModes": ["audio"],
        "CFBundleIcons": {"CFBundlePrimaryIcon": {"CFBundleIconName": "AppIcon"}},
    }
    info.update(changes)
    stream = io.BytesIO()
    with zipfile.ZipFile(stream, "w") as archive:
        root = "Payload/Qwave.app/"
        archive.writestr(root + "Info.plist", plistlib.dumps(info, fmt=plistlib.FMT_BINARY))
        entry = zipfile.ZipInfo(root + "Qwave")
        entry.create_system = 3
        entry.external_attr = (0o100000 | permissions) << 16
        archive.writestr(entry, executable() if binary is None else binary)
        if assets is not None:
            archive.writestr(root + "Assets.car", assets)
        if extra:
            archive.writestr(extra, b"extra")
    stream.seek(0)
    return stream


class CheckIPA(unittest.TestCase):
    def test_bad_zip(self):
        with self.assertRaisesRegex(ValueError, "ZIP"):
            check_ipa(io.BytesIO(b"not an IPA"))

    def test_device_package(self):
        check_ipa(package())

    def test_invalid_packages(self):
        for changes, reason in [
            (dict(extra="Payload/Other.app/Info.plist"), "app"),
            (dict(extra="Payload/Qwave.app/PlugIns/Widget.appex/Info.plist"), "appex"),
            (dict(CFBundleIdentifier="other"), "CFBundleIdentifier"),
            (dict(CFBundleDisplayName="Other"), "CFBundleDisplayName"),
            (dict(CFBundleExecutable="Other"), "CFBundleExecutable"),
            (dict(CFBundlePackageType="FMWK"), "CFBundlePackageType"),
            (dict(CFBundleSupportedPlatforms=["iPhoneSimulator"]), "CFBundleSupportedPlatforms"),
            (dict(UIDeviceFamily=[2]), "UIDeviceFamily"),
            (dict(MinimumOSVersion="18.0"), "MinimumOSVersion"),
            (dict(UIBackgroundModes=["fetch"]), "audio"),
            (dict(CFBundleIcons={}), "icon"),
            (dict(CFBundleIcons={"CFBundlePrimaryIcon": {"CFBundleIconName": "Other"}}), "icon"),
            (dict(assets=b""), "Assets.car"),
            (dict(assets=None), "Assets.car"),
            (dict(permissions=0o644), "executable"),
            (dict(binary=b"empty"), "Mach-O"),
            (dict(binary=executable(kind=6)), "Mach-O"),
            (dict(binary=executable(cpu=0x01000007)), "arm64"),
            (dict(binary=executable(platform=7)), "iOS"),
            (dict(binary=executable(minimum=18 << 16)), "17.0"),
            (dict(binary=executable()[:-1]), "Mach-O"),
        ]:
            with self.subTest(reason=reason, changes=changes):
                with self.assertRaisesRegex(ValueError, reason):
                    check_ipa(package(**changes))


if __name__ == "__main__":
    unittest.main()
