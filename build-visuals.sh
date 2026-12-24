#!/usr/bin/env bash
# Espada Visual: the visuals beta as an app of its own, next to the regular Espada on the phone.
# Its own bundle ID gives it its own data, so the regular app and its library are never touched.
# It is signed with the team's general profile already on this Mac, without
# -allowProvisioningUpdates on purpose: nothing gets registered or changed in the Apple account.
# But the model of «Explicar» lies in files of 5.8 GB that are read where they are, and iOS gives an
# app that many addresses only with the two permissions of visuals.entitlements, which a general
# profile cannot carry. With BIG_MODEL=1 Xcode registers this bundle ID in the account, with both.
# This script builds and checks; it never installs. Modules are copied onto the phone afterwards and
# never come near the repo (it is public).
set -euo pipefail

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
export PATH="$DEVELOPER_DIR/usr/bin:/opt/homebrew/bin:$PATH"

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

TEAM="${DEVELOPMENT_TEAM:-RV23UF9649}"
BUNDLE_ID="com.asignaciondelcielo.espada37swift.visuals"
DISPLAY_NAME="Espada Visual"
# One higher than the build on the phone, so it is always clear which one is running.
BUILD_NUMBER="${BUILD_NUMBER:?set BUILD_NUMBER, one higher than the build on the phone}"
# The devices this build is for: the package is rejected unless its profile lists each one.
VISUALS_UDIDS="${VISUALS_UDIDS:?set VISUALS_UDIDS to the device UDID(s) this build is for}"
SIGNING=()
if [ "${BIG_MODEL:-}" = 1 ]; then
  SIGNING=(-allowProvisioningUpdates ESPADA_ENTITLEMENTS="$ROOT/visuals.entitlements")
fi
OUT="$ROOT/build-visuals"
LOG="$ROOT/build-visuals.log"

# The voice's engine is too big for git: built once from two fixed commits.
"$ROOT/EspadaVoz/fetch-runtime.sh"

echo "==> Regenerating project (xcodegen)"
xcodegen generate > /dev/null

echo "==> Release · arm64 · -O · wholemodule · Swift full LTO + cross-module optimization (log: $LOG)"
rm -rf "${OUT:?}/Build/Products/Release-iphoneos/Espada.app"
if ! xcodebuild \
  -project EspadaSwift.xcodeproj \
  -scheme EspadaSwift \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "$OUT" \
  DEVELOPMENT_TEAM="$TEAM" \
  CODE_SIGN_STYLE=Automatic \
  PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" \
  ARCHS=arm64 \
  ONLY_ACTIVE_ARCH=NO \
  LLVM_LTO=YES \
  SWIFT_LTO=YES \
  SWIFT_CROSS_MODULE_OPTIMIZATION=YES \
  SWIFT_OPTIMIZATION_LEVEL=-O \
  SWIFT_COMPILATION_MODE=wholemodule \
  GCC_OPTIMIZATION_LEVEL=3 \
  DEAD_CODE_STRIPPING=YES \
  ENABLE_NS_ASSERTIONS=NO \
  VALIDATE_PRODUCT=YES \
  ${SIGNING[@]+"${SIGNING[@]}"} \
  build > "$LOG" 2>&1
then
  grep -E "error:|requires|No profiles" "$LOG" | sort -u | head -20
  echo "ERROR: the build failed"
  exit 1
fi

APP="$OUT/Build/Products/Release-iphoneos/Espada.app"
BIN="$APP/Espada"
MID="$OUT/Build/Intermediates.noindex/EspadaSwift.build/Release-iphoneos/EspadaSwift.build"

# LLVM_LTO alone never reaches Swift: every file handed to the linker has to be bitcode.
python3 -I - "$OUT/Build/Intermediates.noindex" <<'PY'
import pathlib, sys
lists = [p for n in ("Espada", "GRDB") for p in pathlib.Path(sys.argv[1]).rglob(n + ".LinkFileList")]
if len(lists) < 2:
    sys.exit("ERROR: the linker's file lists are missing")
for path in lists:
    files = path.read_text().split("\n")
    files = [f for f in files if f.strip()]
    bitcode = sum(open(f, "rb").read(4) in (b"BC\xc0\xde", b"\xde\xc0\x17\x0b") for f in files)
    print(f"    {path.stem}: {bitcode} of {len(files)} files are bitcode")
    if not files or bitcode != len(files):
        sys.exit("ERROR: full LTO did not reach every file")
PY

# A build that fails any check below must not be left around to install.
trap 'rm -rf "$APP"; echo "ERROR: verification failed, app removed"' ERR

/usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName $DISPLAY_NAME" "$APP/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$APP/Info.plist"
strip -x "$BIN" 2>/dev/null
SIGNER="$(security find-identity -v -p codesigning | grep "Apple Development" | head -1 | awk '{print $2}')"
codesign --force --sign "$SIGNER" --entitlements "$MID/Espada.app.xcent" --timestamp=none \
  --generate-entitlement-der "$APP" 2>/dev/null

codesign --verify --deep --strict "$APP"
# Single brackets on purpose: macOS Bash 3.2 ignores a failed [[ ]] under set -e and ERR traps.
[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist")" = "$BUNDLE_ID" ]
[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleDisplayName' "$APP/Info.plist")" = "$DISPLAY_NAME" ]
[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP/Info.plist")" = "$BUILD_NUMBER" ]
[ "$(lipo -archs "$BIN")" = "arm64" ]
[ -z "$(find "$APP" -iname '*.bbl*' -o -iname '*.cmt*' -o -iname '*.dct*' -o -iname '*.lex*' -o -iname '*.ref*')" ]
codesign -d --entitlements - --xml "$APP" 2>/dev/null | grep -q "<string>$TEAM.$BUNDLE_ID</string>"
if [ "${BIG_MODEL:-}" = 1 ]; then
  for key in extended-virtual-addressing increased-memory-limit; do
    codesign -d --entitlements - --xml "$APP" 2>/dev/null | grep -q "com.apple.developer.kernel.$key"
    security cms -D -i "$APP/embedded.mobileprovision" | grep -q "com.apple.developer.kernel.$key"
  done
else
  echo "    WITHOUT the permissions of «Explicar»: BIG_MODEL=1 asks the Apple account for them"
fi
PROFILE_DEVICES="$(security cms -D -i "$APP/embedded.mobileprovision" | plutil -extract ProvisionedDevices json -o - -)"
for udid in $VISUALS_UDIDS; do
  if ! grep -qi "\"$udid\"" <<<"$PROFILE_DEVICES"; then
    echo "ERROR: $udid is not in the signing profile"
    false
  fi
done
trap - ERR
echo "==> $DISPLAY_NAME ($BUILD_NUMBER): $APP ($(du -sh "$APP" | cut -f1)), checked"
