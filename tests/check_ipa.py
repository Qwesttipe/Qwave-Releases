"""Verify the single-architecture iPhone package produced by ios.yml."""

import argparse
import plistlib
import stat
import struct
import zipfile
from xml.parsers.expat import ExpatError


APP = "Payload/Qwave.app/"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def check_binary(data):
    # Thin little-endian mach_header_64, followed by its load commands.
    require(len(data) >= 32, "truncated Mach-O header")
    magic, cpu, _, kind, count, size, _, _ = struct.unpack_from("<8I", data)
    require(magic == 0xFEEDFACF and kind == 2, "expected a Mach-O 64-bit executable")
    require(cpu == 0x0100000C, "expected arm64")
    offset, end = 32, 32 + size
    require(end <= len(data), "truncated Mach-O commands")
    found = False
    for _ in range(count):
        require(offset + 8 <= end, "truncated Mach-O command")
        command, length = struct.unpack_from("<II", data, offset)
        require(8 <= length <= end - offset, "invalid Mach-O command size")
        if command == 0x32:  # LC_BUILD_VERSION
            require(length >= 24, "truncated Mach-O build version")
            platform, minimum = struct.unpack_from("<II", data, offset + 8)
            require(platform == 2, "expected iOS device platform")
            require(minimum == 17 << 16, "expected Mach-O deployment target 17.0")
            found = True
        offset += length
    require(offset == end and found, "invalid Mach-O commands or missing LC_BUILD_VERSION")


def check_info(info):
    require(isinstance(info, dict), "invalid Info.plist")
    for key, expected in {
        "CFBundleIdentifier": "io.github.qwesttipe.qwave",
        "CFBundleDisplayName": "Qwave",
        "CFBundleExecutable": "Qwave",
        "CFBundlePackageType": "APPL",
        "CFBundleSupportedPlatforms": ["iPhoneOS"],
        "MinimumOSVersion": "17.0",
    }.items():
        require(info.get(key) == expected, f"expected {key} = {expected}")
    families = info.get("UIDeviceFamily")
    require(isinstance(families, list) and 1 in families, "UIDeviceFamily must include iPhone")
    modes = info.get("UIBackgroundModes")
    require(isinstance(modes, list) and "audio" in modes, "missing background audio mode")
    icons = info.get("CFBundleIcons")
    primary = icons.get("CFBundlePrimaryIcon") if isinstance(icons, dict) else None
    require(isinstance(primary, dict) and primary.get("CFBundleIconName") == "AppIcon",
            "expected primary icon AppIcon")


def check_ipa(source):
    try:
        with zipfile.ZipFile(source) as archive:
            names = archive.namelist()
            require(len(names) == len(set(names)), "duplicate ZIP entries")
            for name in names:
                parts = name.split("/")
                require(not any(p.endswith(".appex") for p in parts), f"unexpected appex in {name}")
                for index, part in enumerate(parts):
                    if part.endswith(".app"):
                        require(index == 1 and name.startswith(APP), f"unexpected app in {name}")
            check_info(plistlib.loads(archive.read(APP + "Info.plist")))
            require(archive.getinfo(APP + "Assets.car").file_size > 0, "empty Assets.car")
            entry = archive.getinfo(APP + "Qwave")
            mode = entry.external_attr >> 16
            require(stat.S_ISREG(mode) and mode & stat.S_IXUSR, "expected executable file Qwave")
            check_binary(archive.read(entry))
            corrupt = archive.testzip()
            require(corrupt is None, f"corrupt ZIP entry {corrupt}")
    except zipfile.BadZipFile as error:
        raise ValueError(f"invalid ZIP archive ({error})") from error
    except KeyError as error:
        raise ValueError(str(error)) from error
    except (plistlib.InvalidFileException, ExpatError) as error:
        raise ValueError("invalid Info.plist") from error


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ipa")
    args = parser.parse_args()
    try:
        check_ipa(args.ipa)
    except (OSError, ValueError, RuntimeError) as error:
        parser.exit(1, f"IPA check failed - {error}\n")
    print("Qwave IPA OK (arm64, iOS 17.0+, background audio, app icon)")
