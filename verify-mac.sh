#!/bin/bash
# Build for iOS without credentials or an attached phone.
set -euo pipefail
cd "$(dirname "$0")"
plutil -lint Info.plist Apex.xcodeproj/project.pbxproj
python3 check.py
xcodebuild -project Apex.xcodeproj -scheme Apex -configuration Debug \
  -destination 'generic/platform=iOS' -derivedDataPath "$PWD/DerivedData" \
  CODE_SIGNING_ALLOWED=NO build
