#!/usr/bin/env bash
# Builds Baker.app (Release), and optionally signs it with Developer ID, notarises and staples it.
#
#   SIGN_ID         Developer ID Application identity. Default "-" (ad hoc, local testing only).
#   NOTARY_PROFILE  notarytool keychain profile. Set to notarise and staple (needs a Developer ID SIGN_ID).
#   UNIVERSAL=1     Build arm64 + x86_64 (Baker needs macOS 26 on Apple silicon, so the default is arm64 only).
#   XCODEGEN=1      Regenerate Baker.xcodeproj from project.yml first (needs xcodegen; the default uses the committed project).
#   OPEN=1          Open the app after building (default is not to).
#
# Output: build/Baker.app and build/Baker-<version>.zip (the zip to publish as a GitHub release).
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="Baker"
SIGN_ID="${SIGN_ID:--}"
OUT="build"
DERIVED="$OUT/DerivedData"
APP="$OUT/$APP_NAME.app"

ARCHS="arm64"
if [[ "${UNIVERSAL:-0}" == "1" ]]; then ARCHS="arm64 x86_64"; fi

if [[ "${XCODEGEN:-0}" == "1" ]]; then
  echo "==> Generating project"
  xcodegen generate
fi

echo "==> Building $APP_NAME (Release, $ARCHS)"
# Xcode's own signing is switched off; the app is signed below so that Developer ID and the hardened runtime are explicit.
xcodebuild -project Baker.xcodeproj -scheme "$APP_NAME" -configuration Release \
  -derivedDataPath "$DERIVED" ARCHS="$ARCHS" ONLY_ACTIVE_ARCH=NO \
  CODE_SIGNING_ALLOWED=NO CODE_SIGN_IDENTITY="" build

rm -rf "$APP"
ditto "$DERIVED/Build/Products/Release/$APP_NAME.app" "$APP"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"

echo "==> Signing $APP_NAME $VERSION ($SIGN_ID)"
# Baker runs outside the App Sandbox and shells out to the tart CLI, so it needs no entitlements.
if [[ "$SIGN_ID" == "-" ]]; then
  codesign --force --sign - "$APP"
else
  codesign --force --options runtime --timestamp --sign "$SIGN_ID" "$APP"
fi
codesign --verify --strict --verbose=2 "$APP"

ZIP="$OUT/$APP_NAME-$VERSION.zip"
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  if [[ "$SIGN_ID" == "-" ]]; then
    echo "Notarisation needs a Developer ID Application identity in SIGN_ID." >&2
    exit 1
  fi
  echo "==> Notarising"
  ditto -c -k --keepParent "$APP" "$OUT/$APP_NAME-notarise.zip"
  xcrun notarytool submit "$OUT/$APP_NAME-notarise.zip" --keychain-profile "$NOTARY_PROFILE" --wait
  rm -f "$OUT/$APP_NAME-notarise.zip"
  xcrun stapler staple "$APP"
  xcrun stapler validate "$APP"
  spctl --assess --type execute --verbose=2 "$APP"
fi

# Zip last, so a notarised build ships with its ticket stapled.
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
echo "==> Done: $APP"
echo "    $ZIP"

if [[ "${OPEN:-0}" == "1" ]]; then open "$APP"; fi
