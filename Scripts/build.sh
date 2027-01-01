#!/bin/bash
# Builds "build/Turn Signal.app".
#
#   Scripts/build.sh                                            for this Mac, signed for local use
#   SIGN_IDENTITY="Developer ID Application: …" Scripts/build.sh   signed so other Macs accept it
#   SIGN_IDENTITY="…" NOTARY_PROFILE=name Scripts/build.sh          and notarized by Apple, with a zip to share
#
# NOTARY_PROFILE is a name saved with "xcrun notarytool store-credentials". UNIVERSAL=1 builds for Intel too.
set -euo pipefail
cd "$(dirname "$0")/.."

[[ "$(uname)" == Darwin ]] || { echo "The app can only be built on a Mac." >&2; exit 1; }

value() { sed -n "s/.*static let $1 = \"\(.*\)\"/\1/p" Sources/TurnSignalCore/Version.swift; }
version=$(value version)
identifier=$(value bundleIdentifier)
identity=${SIGN_IDENTITY:--}
options=(-c release)
[[ -n "${UNIVERSAL:-}" ]] && options+=(--arch arm64 --arch x86_64)

swift build "${options[@]}" --product TurnSignalApp
swift build "${options[@]}" --product turnsignal-hook
products=$(swift build "${options[@]}" --show-bin-path)

app="build/Turn Signal.app"
rm -rf "build/Turn Signal.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$app/Contents/Resources"
cp "$products/TurnSignalApp" "$app/Contents/MacOS/"
cp "$products/turnsignal-hook" "$app/Contents/Helpers/"
cp App/Resources/* "$app/Contents/Resources/"
[[ -f LICENSE ]] && cp LICENSE "$app/Contents/Resources/"
sed -e "s/__VERSION__/$version/" -e "s/__IDENTIFIER__/$identifier/" App/Info.plist > "$app/Contents/Info.plist"

# The helper first, since the app's signature covers it.
sign=(codesign --force --sign "$identity")
[[ "$identity" == - ]] || sign+=(--options runtime --timestamp)
"${sign[@]}" --identifier "$identifier.hook" "$app/Contents/Helpers/turnsignal-hook"
"${sign[@]}" "$app"
codesign --verify --strict --deep "$app"

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    [[ "$identity" == - ]] && { echo "Notarizing needs SIGN_IDENTITY." >&2; exit 1; }
    zip="build/Turn-Signal-$version.zip"
    ditto -c -k --keepParent "$app" "$zip"
    xcrun notarytool submit "$zip" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$app"
    ditto -c -k --keepParent "$app" "$zip"
    echo "Ready to share: $zip"
fi
echo "Built $app, version $version."
