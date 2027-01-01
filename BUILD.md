# Qwave 0.2.1

Qwave is a modified version of LastWave iOS, distributed under GNU GPLv3. See LICENSE and UPSTREAM_NOTICES.md, including the license for the embedded font. The build identifier is 3. This archive contains the complete build sources without the development repository's history.

## Build and installation

On a Mac with Xcode 26.6 and Swift 6, install XcodeGen 2.49.1. In this directory, run the following commands. Python 3 and PyYAML are needed for the local configuration check.

    python3 tests/check_qwave.py
    python3 -B -m unittest discover -s tests -v
    xcodegen generate --spec project.yml
    xcodebuild build -project Qwave.xcodeproj -scheme Qwave -configuration Release -destination 'generic/platform=iOS' -derivedDataPath .build/DerivedData ARCHS=arm64 CODE_SIGNING_ALLOWED=NO
    mkdir -p .build/package/Payload
    ditto .build/DerivedData/Build/Products/Release-iphoneos/Qwave.app .build/package/Payload/Qwave.app
    (cd .build/package && /usr/bin/zip -qry Qwave.ipa Payload)
    python3 tests/check_ipa.py .build/package/Qwave.ipa

Use your own Apple account and iOS development signing profile to sign the resulting IPA, for example via SideStore. On iOS 17 or newer, follow the installation guide supplied with the app. No signing key or device profile is included or required from the project maintainer. The included docs/ios.yml also describes the automated build. The app uses third-party services. Access depends on provider availability and applicable terms. Qwave is provided without warranty.
