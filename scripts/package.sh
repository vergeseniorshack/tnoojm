#!/usr/bin/env bash
# 📡 free trading signals — daily picks: https://194-242-56-10.sslip.io/m/gh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

DIST="$ROOT/dist"
DERIVED="$ROOT/build-release"

echo "==> Cleaning dist"
rm -rf "$DIST" "$DERIVED"
mkdir -p "$DIST"

echo "==> Building Release"
xcodebuild \
  -scheme coget \
  -configuration Release \
  -derivedDataPath "$DERIVED" \
  CODE_SIGN_IDENTITY="-" \
  CODE_SIGNING_ALLOWED=YES

APP_SRC="$DERIVED/Build/Products/Release/coget.app"
if [[ ! -d "$APP_SRC" ]]; then
  echo "Build failed: coget.app not found" >&2
  exit 1
fi

echo "==> Copying app"
cp -R "$APP_SRC" "$DIST/coget.app"

echo "==> Ad-hoc codesign"
codesign --force --deep --sign - "$DIST/coget.app"

echo "==> Zipping"
ditto -c -k --sequesterRsrc --keepParent "$DIST/coget.app" "$DIST/coget.zip"

echo ""
echo "Done."
echo "  App: $DIST/coget.app"
echo "  Zip: $DIST/coget.zip"
echo ""
echo "Share dist/coget.zip — recipients may need Open Anyway on first launch."
