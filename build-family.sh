#!/usr/bin/env bash
# Espada family build: the optimized Release app plus a starter set of modules, signed Ad Hoc so
# it runs on a registered iPhone without Developer Mode.
# The modules stay outside the repo (it is public) and land only in build-family/, which is
# git-ignored and separate from build-release/, the folder resign-apps installs from.
set -euo pipefail

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
export PATH="$DEVELOPER_DIR/usr/bin:/opt/homebrew/bin:$PATH"

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

TEAM="${DEVELOPMENT_TEAM:-RV23UF9649}"
BUNDLE_ID="com.asignaciondelcielo.espada37swift"
MODULES="${FAMILY_MODULES_DIR:-$HOME/Documents/Espada-Familia-Modulos}"
OUT="$ROOT/build-family"
ARCHIVE="$OUT/Espada.xcarchive"
EXPORT="$OUT/adhoc"
LOG="$ROOT/build-family.log"

if [[ ! -d "$MODULES" ]]; then
  echo "ERROR: no folder $MODULES"
  exit 1
fi
if [[ -n "$(find "$MODULES" -mindepth 1 -maxdepth 1 -type d)" ]]; then
  echo "ERROR: $MODULES must not contain subfolders"
  exit 1
fi
if [[ -z "$(find -E "$MODULES" -maxdepth 1 -type f ! -name '.*' -iregex '.*\.(bbl|cmt|dct|lex|ref)[ix]?')" ]]; then
  echo "ERROR: no modules in $MODULES"
  exit 1
fi

# The iPhone(s) this build is for: export fails unless the Ad Hoc profile lists every one.
FAMILY_UDIDS="${FAMILY_UDIDS:?set FAMILY_UDIDS to the iPhone UDID(s) this build is for}"

mkdir -p "$OUT"
rm -rf "$OUT/Build" "$ARCHIVE" "$EXPORT"

# The voice's engine is too big for git: built once from two fixed commits.
"$ROOT/EspadaVoz/fetch-runtime.sh"

echo "==> Regenerating project (xcodegen)"
xcodegen generate

echo "==> Archive · arm64 · -O · wholemodule · Swift full LTO + cross-module optimization"
# SWIFT_LTO=YES is what gives Swift full LTO; LLVM_LTO only reaches C/ObjC.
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

echo "==> Embedding modules from $MODULES"
mkdir -p "$APP/SeedModules"
# `-exec … +` makes find fail when a copy fails, so set -e stops an incomplete family build.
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
  <key>method</key><string>release-testing</string>
  <key>teamID</key><string>$TEAM</string>
  <key>signingStyle</key><string>automatic</string>
  <key>destination</key><string>export</string>
  <key>thinning</key><string>&lt;none&gt;</string>
  <key>stripSwiftSymbols</key><true/>
</dict>
</plist>
PLIST

echo "==> Exporting Ad Hoc"
xcodebuild -exportArchive \
  -archivePath "$ARCHIVE" \
  -exportPath "$EXPORT" \
  -exportOptionsPlist "$OPTIONS" \
  -allowProvisioningUpdates \
  -allowProvisioningDeviceRegistration 2>&1 | tee -a "$LOG"

if [[ ! -f "$EXPORT/Espada.ipa" ]]; then
  echo "ERROR: Ad Hoc export produced no Espada.ipa"
  exit 1
fi

DEVICES="$(unzip -p "$EXPORT/Espada.ipa" Payload/Espada.app/embedded.mobileprovision \
  | security cms -D | plutil -extract ProvisionedDevices json -o - -)"
for udid in $FAMILY_UDIDS; do
  if ! grep -qi "\"$udid\"" <<<"$DEVICES"; then
    rm -f "$EXPORT/Espada.ipa"
    echo "ERROR: $udid is not in the Ad Hoc profile; refresh the profile and export again"
    exit 1
  fi
done
echo "==> Ad Hoc app: $EXPORT/Espada.ipa ($(du -sh "$EXPORT/Espada.ipa" | cut -f1))"
