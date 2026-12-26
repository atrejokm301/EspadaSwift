#!/usr/bin/env bash
# Espada Beta: a separate app on the phone, next to the regular Espada.
# Its own bundle ID gives it its own data. Modules come from outside the repo (it is public) and
# land only in build-beta/, which is git-ignored. This script builds; it never installs.
set -euo pipefail

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
export PATH="$DEVELOPER_DIR/usr/bin:/opt/homebrew/bin:$PATH"

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

TEAM="${DEVELOPMENT_TEAM:-RV23UF9649}"
BUNDLE_ID="com.asignaciondelcielo.espada37swift.beta"
DISPLAY_NAME="Espada Beta"
MODULES="${BETA_MODULES_DIR:-$HOME/Documents/Espada-Familia-Modulos}"
OUT="$ROOT/build-beta"
ARCHIVE="$OUT/Espada.xcarchive"
EXPORT="$OUT/development"
LOG="$ROOT/build-beta.log"
# The devices this build is for: the package is rejected unless its profile lists each one.
BETA_UDIDS="${BETA_UDIDS:?set BETA_UDIDS to the device UDID(s) this build is for}"
if [ -z "${BETA_UDIDS//[[:space:]]/}" ]; then
  echo "ERROR: BETA_UDIDS is blank"
  exit 1
fi

if [[ -z "$(find -E "$MODULES" -maxdepth 1 -type f ! -name '.*' -iregex '.*\.(bbl|cmt|dct|lex|ref)[ix]?' 2>/dev/null)" ]]; then
  echo "ERROR: no modules in $MODULES"
  exit 1
fi

mkdir -p "$OUT"
rm -rf "${OUT:?}/Build" "${ARCHIVE:?}" "${EXPORT:?}"

echo "==> Regenerating project (xcodegen)"
xcodegen generate

echo "==> Archive · arm64 · -O · wholemodule · Swift full LTO + cross-module optimization"
xcodebuild archive \
  -project EspadaSwift.xcodeproj \
  -scheme EspadaSwift \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$ARCHIVE" \
  -derivedDataPath "$OUT" \
  -skipPackageUpdates \
  -allowProvisioningUpdates \
  -allowProvisioningDeviceRegistration \
  DEVELOPMENT_TEAM="$TEAM" \
  CODE_SIGN_STYLE=Automatic \
  PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" \
  'OTHER_SWIFT_FLAGS=$(inherited) -DESPADA_BETA' \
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
  VALIDATE_PRODUCT=YES 2>&1 | tee "$LOG"

APP="$ARCHIVE/Products/Applications/Espada.app"
if [[ ! -d "$APP" ]]; then
  echo "ERROR: app not found at $APP"
  exit 1
fi

# Before export, which signs the final app over these changes.
/usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName $DISPLAY_NAME" "$APP/Info.plist"

echo "==> Embedding modules from $MODULES"
mkdir -p "$APP/SeedModules"
find -E "$MODULES" -maxdepth 1 -type f ! -name '.*' \
  -iregex '.*\.(bbl|cmt|dct|lex|ref)[ix]?' \
  -exec sh -c 'cp -c "$@" "$0"/' "$APP/SeedModules" {} +
du -sh "$APP/SeedModules"

OPTIONS="$OUT/ExportOptions.plist"
cat > "$OPTIONS" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>debugging</string>
  <key>teamID</key><string>$TEAM</string>
  <key>signingStyle</key><string>automatic</string>
  <key>destination</key><string>export</string>
  <key>thinning</key><string>&lt;none&gt;</string>
  <key>stripSwiftSymbols</key><true/>
</dict>
</plist>
PLIST

echo "==> Exporting"
xcodebuild -exportArchive \
  -archivePath "$ARCHIVE" \
  -exportPath "$EXPORT" \
  -exportOptionsPlist "$OPTIONS" \
  -allowProvisioningUpdates \
  -allowProvisioningDeviceRegistration 2>&1 | tee -a "$LOG"

IPA="$EXPORT/Espada.ipa"
if [[ ! -f "$IPA" ]]; then
  echo "ERROR: export produced no Espada.ipa"
  exit 1
fi

# A package that fails any check below must not be left around to install.
trap 'rm -f "$IPA"; echo "ERROR: verification failed, package removed"' ERR

CHECK="$OUT/verify"
rm -rf "${CHECK:?}"
mkdir -p "$CHECK"
unzip -q "$IPA" -d "$CHECK"
BUILT="$CHECK/Payload/Espada.app"
codesign --verify --deep --strict "$BUILT"
# Single brackets on purpose: macOS Bash 3.2 ignores a failed [[ ]] under set -e and ERR traps.
BUILT_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$BUILT/Info.plist")"
BUILT_NAME="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleDisplayName' "$BUILT/Info.plist")"
BUILT_MODULES="$(ls -A "$BUILT/SeedModules")"
[ "$BUILT_ID" = "$BUNDLE_ID" ]
[ "$BUILT_NAME" = "$DISPLAY_NAME" ]
[ -n "$BUILT_MODULES" ]
# The devices this build is for (BETA_UDIDS): installing fails unless the profile lists each one.
PROFILE_DEVICES="$(security cms -D -i "$BUILT/embedded.mobileprovision" | plutil -extract ProvisionedDevices json -o - -)"
for udid in ${BETA_UDIDS:-}; do
  if ! grep -qi "\"$udid\"" <<<"$PROFILE_DEVICES"; then
    echo "ERROR: $udid is not in the signing profile"
    false
  fi
done
trap - ERR
echo "==> Espada Beta: $IPA ($(du -sh "$IPA" | cut -f1)), verified"
