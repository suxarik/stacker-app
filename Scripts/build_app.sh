#!/bin/bash
# Builds build/Stacker.app (release) and code-signs it.
#   SIGN_IDENTITY="Developer ID Application: …"  use a real identity (default: ad-hoc "-")
#   UNIVERSAL=1                                  build arm64 + x86_64
#
# Tip: macOS ties Screen Recording / Accessibility grants to the code signature. An ad-hoc signature
# changes with every build, so macOS may ask again after a rebuild. A stable identity avoids that.
set -euo pipefail
cd "$(dirname "$0")/.."

ARCHS=()
[[ "${UNIVERSAL:-0}" == "1" ]] && ARCHS=(--arch arm64 --arch x86_64)
swift build -c release ${ARCHS[@]+"${ARCHS[@]}"}
BIN="$(swift build -c release ${ARCHS[@]+"${ARCHS[@]}"} --show-bin-path)/Stacker"

APP=build/Stacker.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Stacker"
cp Resources/Info.plist "$APP/Contents/Info.plist"
swift Scripts/make_icon.swift "$APP/Contents/Resources/AppIcon.icns"

# Ad-hoc signatures normally pin the grant to the exact build (cdhash), so macOS forgets Screen Recording /
# Accessibility after every rebuild. A designated requirement based on the bundle id keeps the grant across rebuilds.
if [[ -z "${SIGN_IDENTITY:-}" ]]; then
  codesign --force --options runtime --sign - -r='designated => identifier "app.stacker.Stacker"' "$APP"
else
  codesign --force --options runtime --sign "$SIGN_IDENTITY" "$APP"
fi
echo "Built $APP"
