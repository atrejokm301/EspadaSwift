#!/usr/bin/env bash
# Espada TestFlight build: the optimized Release app, archived and signed for App Store Connect.
#
#   ./build-testflight.sh                          archive + export locally, check, don't upload
#   UPLOAD=1 ./build-testflight.sh                 same, then upload to App Store Connect
#   WITH_FAMILY_MODULES=1 UPLOAD=1 ./build-testflight.sh
#                                                  also embed the family starter modules
#
# Module texts are copyrighted. Without WITH_FAMILY_MODULES=1 the build refuses to go out if any
# module file is inside it. With it, the build is marked internal-testing-only, so App Store
# Connect never lets it reach external testers or the App Store.
# Output goes to build-testflight/ (git-ignored), never to build-release/ (resign-apps) or
# build-family/ (Ad Hoc).
# The upload uses the Apple ID signed in under Xcode → Settings → Accounts; no password here.
# The upload step re-exports the same checked archive; only its signature is made anew.
set -euo pipefail

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
export PATH="$DEVELOPER_DIR/usr/bin:/opt/homebrew/bin:$PATH"

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

TEAM="${DEVELOPMENT_TEAM:-RV23UF9649}"
BUNDLE_ID="com.asignaciondelcielo.espada37swift"
# Every upload needs a new build number; a timestamp always grows. Override with BUILD_NUMBER=…
BUILD_NUMBER="${BUILD_NUMBER:-$(date -u +%Y%m%d%H%M)}"
WITH_FAMILY_MODULES="${WITH_FAMILY_MODULES:-0}"
if [[ "$WITH_FAMILY_MODULES" == "1" ]]; then INTERNAL_ONLY=true; else INTERNAL_ONLY=false; fi
UPLOAD="${UPLOAD:-0}"
MODULES="${FAMILY_MODULES_DIR:-$HOME/Documents/Espada-Familia-Modulos}"
OUT="$ROOT/build-testflight"
ARCHIVE="$OUT/Espada.xcarchive"
EXPORT="$OUT/export"
LOG="$ROOT/build-testflight.log"
MODULE_REGEX='.*\.(bbl|cmt|dct|lex|ref)[ix]?'

if [[ ! "$BUILD_NUMBER" =~ ^[0-9]+$ ]]; then
  echo "ERROR: BUILD_NUMBER must be digits only (got '$BUILD_NUMBER')"
  exit 1
fi

if [[ "$WITH_FAMILY_MODULES" == "1" ]]; then
  if [[ ! -d "$MODULES" ]]; then
    echo "ERROR: no folder $MODULES"
    exit 1
  fi
  if [[ -n "$(find "$MODULES" -mindepth 1 -maxdepth 1 -type d)" ]]; then
    echo "ERROR: $MODULES must not contain subfolders"
    exit 1
  fi
  if [[ -z "$(find -E "$MODULES" -maxdepth 1 -type f ! -name '.*' -iregex "$MODULE_REGEX")" ]]; then
    echo "ERROR: no modules in $MODULES"
    exit 1
  fi
fi

mkdir -p "$OUT"
rm -rf "$OUT/Build" "$ARCHIVE" "$EXPORT"
: > "$LOG"

# The voice's engine is too big for git: built once from two fixed commits.
"$ROOT/EspadaVoz/fetch-runtime.sh"

echo "==> Regenerating project (xcodegen)"
xcodegen generate

echo "==> Archive · build $BUILD_NUMBER · arm64 · -O · wholemodule · Swift full LTO + CMO"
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
  DEVELOPMENT_TEAM="$TEAM" \
  CODE_SIGN_STYLE=Automatic \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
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
  VALIDATE_PRODUCT=YES 2>&1 | tee -a "$LOG"

APP="$ARCHIVE/Products/Applications/Espada.app"
if [[ ! -d "$APP" ]]; then
  echo "ERROR: app not found at $APP"
  exit 1
fi

if [[ "$WITH_FAMILY_MODULES" == "1" ]]; then
  echo "==> Embedding family modules from $MODULES"
  mkdir -p "$APP/SeedModules"
  # `-exec … +` makes find fail when a copy fails, so set -e stops an incomplete build.
  find -E "$MODULES" -maxdepth 1 -type f ! -name '.*' -iregex "$MODULE_REGEX" \
    -exec sh -c 'cp -c "$@" "$0"/' "$APP/SeedModules" {} +
  du -sh "$APP/SeedModules"
fi

write_options() { # $1 = export | upload
  cat > "$OUT/ExportOptions-$1.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>teamID</key><string>$TEAM</string>
  <key>signingStyle</key><string>automatic</string>
  <key>destination</key><string>$1</string>
  <key>uploadSymbols</key><true/>
  <key>stripSwiftSymbols</key><true/>
  <key>manageAppVersionAndBuildNumber</key><false/>
  <key>testFlightInternalTestingOnly</key><$INTERNAL_ONLY/>
</dict>
</plist>
PLIST
}

echo "==> Exporting for App Store Connect (local copy to check)"
write_options export
xcodebuild -exportArchive \
  -archivePath "$ARCHIVE" \
  -exportPath "$EXPORT" \
  -exportOptionsPlist "$OUT/ExportOptions-export.plist" \
  -allowProvisioningUpdates 2>&1 | tee -a "$LOG"

IPA="$EXPORT/Espada.ipa"
if [[ ! -f "$IPA" ]]; then
  echo "ERROR: export produced no Espada.ipa"
  exit 1
fi

echo "==> Checking the package"
CHECK="$OUT/check"
rm -rf "$CHECK"
mkdir -p "$CHECK"
unzip -q "$IPA" -d "$CHECK"
CAPP="$CHECK/Payload/Espada.app"
fail() { echo "ERROR: $1"; rm -f "$IPA"; exit 1; }

PLIST_VAL() { /usr/libexec/PlistBuddy -c "Print :$1" "$CAPP/Info.plist" 2>/dev/null || true; }
[[ "$(PLIST_VAL CFBundleIdentifier)" == "$BUNDLE_ID" ]] || fail "bundle ID is $(PLIST_VAL CFBundleIdentifier)"
[[ "$(PLIST_VAL CFBundleVersion)" == "$BUILD_NUMBER" ]] || fail "build number is $(PLIST_VAL CFBundleVersion), not $BUILD_NUMBER"
[[ "$(PLIST_VAL ITSAppUsesNonExemptEncryption)" == "false" ]] || fail "ITSAppUsesNonExemptEncryption missing"
[[ -f "$CAPP/PrivacyInfo.xcprivacy" ]] || fail "PrivacyInfo.xcprivacy is not in the app"

# Nested bundles (GRDB's resources) must keep their own IDs: a copy of the app's ID is rejected
# on upload (ITMS-90685). That is why the archive does not pass PRODUCT_BUNDLE_IDENTIFIER.
while IFS= read -r -d '' nested; do
  nested_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$nested" 2>/dev/null || true)"
  [[ "$nested_id" != "$BUNDLE_ID" ]] || fail "${nested#$CAPP/} reuses the app's bundle ID"
done < <(find "$CAPP" -mindepth 2 -name Info.plist -print0)

PROFILE="$(security cms -D -i "$CAPP/embedded.mobileprovision" 2>/dev/null)" || fail "cannot read embedded.mobileprovision"
if plutil -extract ProvisionedDevices json -o - - <<<"$PROFILE" >/dev/null 2>&1; then
  fail "profile lists devices: this is not an App Store profile"
fi
[[ "$(plutil -extract Entitlements.get-task-allow raw -o - - <<<"$PROFILE" 2>/dev/null)" == "false" ]] \
  || fail "profile does not forbid debugging: this is not an App Store profile"
[[ "$(plutil -extract Entitlements.beta-reports-active raw -o - - <<<"$PROFILE" 2>/dev/null)" == "true" ]] \
  || fail "profile is not enabled for TestFlight"
[[ "$(/usr/libexec/PlistBuddy -c 'Print :testFlightInternalTestingOnly' "$EXPORT/ExportOptions.plist" 2>/dev/null)" == "$INTERNAL_ONLY" ]] \
  || fail "export is not marked testFlightInternalTestingOnly=$INTERNAL_ONLY"
codesign --verify --deep --strict "$CAPP" || fail "signature does not verify"
SIGNER="$(codesign -dvv "$CAPP" 2>&1 | sed -n 's/^Authority=//p' | head -1)"
[[ "$SIGNER" == "Apple Distribution"* ]] || fail "signed by '$SIGNER', not Apple Distribution"

MODULE_COUNT="$(find -E "$CAPP" -type f -iregex "$MODULE_REGEX" | wc -l | tr -d ' ')"
if [[ "$WITH_FAMILY_MODULES" == "1" ]]; then
  [[ "$MODULE_COUNT" -gt 0 ]] || fail "family modules were asked for but none are inside"
else
  [[ "$MODULE_COUNT" -eq 0 ]] || fail "$MODULE_COUNT module file(s) inside a build without WITH_FAMILY_MODULES=1"
fi

VERSION="$(PLIST_VAL CFBundleShortVersionString)"
echo "    Espada $VERSION ($BUILD_NUMBER) · $BUNDLE_ID · signed by $SIGNER"
echo "    iOS $(PLIST_VAL MinimumOSVersion)+ · $MODULE_COUNT module file(s) · $(du -sh "$IPA" | cut -f1) package"
echo "    TestFlight internal testers only: $INTERNAL_ONLY"
rm -rf "$CHECK"

if [[ "$UPLOAD" != "1" ]]; then
  echo "==> Not uploading (run with UPLOAD=1). Package: $IPA"
  exit 0
fi

echo "==> Uploading to App Store Connect"
write_options upload
xcodebuild -exportArchive \
  -archivePath "$ARCHIVE" \
  -exportPath "$OUT/upload" \
  -exportOptionsPlist "$OUT/ExportOptions-upload.plist" \
  -allowProvisioningUpdates 2>&1 | tee -a "$LOG"
echo "==> Uploaded Espada $VERSION ($BUILD_NUMBER). App Store Connect processes it before TestFlight shows it."
