#!/usr/bin/env bash
set -euo pipefail

# Build "Copilot Quota.app" (universal) into build/, Developer ID-signed when
# a certificate is available, ad-hoc otherwise.
#
#   ./scripts/build-app.sh            # Release (default)
#
# Override detection explicitly with CODE_SIGN_IDENTITY:
#   CODE_SIGN_IDENTITY="Developer ID Application: You (TEAMID)" ./scripts/build-app.sh
#   CODE_SIGN_IDENTITY="-" ./scripts/build-app.sh

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

APP_NAME="QuotaRing"
DERIVED="$ROOT/build/DerivedData"
OUTPUT="$ROOT/build/$APP_NAME.app"

SIGNING_IDENTITY="${CODE_SIGN_IDENTITY:-auto}"
if [[ "$SIGNING_IDENTITY" == "auto" ]]; then
  DETECTED_ID="$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Developer ID Application:[^"]*\)".*/\1/p' | head -n 1)"
  if [[ -n "$DETECTED_ID" ]]; then
    SIGNING_IDENTITY="$DETECTED_ID"
    echo "==> Using detected Developer ID certificate: $SIGNING_IDENTITY"
  else
    SIGNING_IDENTITY="-"
    echo "==> No Developer ID certificate found — building with ad-hoc signature."
  fi
fi

XCODEBUILD_ARGS=(
  -project "$ROOT/CopilotQuota.xcodeproj"
  -scheme CopilotQuota
  -configuration Release
  -derivedDataPath "$DERIVED"
  ARCHS="arm64 x86_64"
  ONLY_ACTIVE_ARCH=NO
  ENABLE_HARDENED_RUNTIME=YES   # required for notarization
  ENABLE_TESTABILITY=NO         # no get-task-allow — notarization rejects it
  CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO
  OTHER_CODE_SIGN_FLAGS="--timestamp"   # secure timestamp — notarization requires it
)

if [[ "$SIGNING_IDENTITY" == "-" ]]; then
  XCODEBUILD_ARGS+=(CODE_SIGN_IDENTITY="-" CODE_SIGN_STYLE=Manual)
else
  XCODEBUILD_ARGS+=(CODE_SIGN_IDENTITY="$SIGNING_IDENTITY" CODE_SIGN_STYLE=Manual)
  TEAM_ID="$(sed -n 's/.*(\([A-Z0-9]\{10\}\))$/\1/p' <<<"$SIGNING_IDENTITY")"
  [[ -n "$TEAM_ID" ]] && XCODEBUILD_ARGS+=(DEVELOPMENT_TEAM="$TEAM_ID")
fi

echo "==> Building Release (universal)..."
LOG="$ROOT/build/xcodebuild.log"
mkdir -p "$ROOT/build"
if ! xcodebuild "${XCODEBUILD_ARGS[@]}" build >"$LOG" 2>&1; then
  echo "xcodebuild failed — last 50 lines of $LOG:"
  tail -50 "$LOG"
  exit 1
fi

BUILT="$DERIVED/Build/Products/Release/$APP_NAME.app"
rm -rf "$OUTPUT"
cp -R "$BUILT" "$OUTPUT"

echo "==> Verifying signatures (app + embedded widget)..."
codesign --verify --deep --strict --verbose=2 "$OUTPUT" >/dev/null
codesign --verify --strict --verbose=2 "$OUTPUT/Contents/PlugIns/CopilotQuotaWidget.appex" >/dev/null

# Prevent local build artifacts from polluting PlugInKit / LaunchServices with
# duplicate or stale-version widget extensions (which causes chronod to reject
# timelines with "Bundle version did not match").
LSREG="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
for candidate in \
  "$DERIVED/Build/Products/Debug/$APP_NAME.app" \
  "$BUILT" \
  "$OUTPUT"; do
  pluginkit -r "$candidate/Contents/PlugIns/CopilotQuotaWidget.appex" >/dev/null 2>&1 || true
  [[ -x "$LSREG" ]] && "$LSREG" -u "$candidate" >/dev/null 2>&1 || true
done
rm -rf "$DERIVED/Build/Products/Debug/$APP_NAME.app" "$BUILT"
if [[ -d "/Applications/$APP_NAME.app" ]]; then
  [[ -x "$LSREG" ]] && "$LSREG" -f "/Applications/$APP_NAME.app" >/dev/null 2>&1 || true
  pluginkit -a "/Applications/$APP_NAME.app/Contents/PlugIns/CopilotQuotaWidget.appex" >/dev/null 2>&1 || true
fi

VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$OUTPUT/Contents/Info.plist")"
echo "$OUTPUT (v$VERSION)"
