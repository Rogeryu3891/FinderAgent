#!/usr/bin/env zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="${TMPDIR:-/tmp}/FinderAgentBuild"
STAGE_DIR="$BUILD_DIR/src"
OUT_APP="$BUILD_DIR/FinderAgent.app"
OUT_APPEX="$OUT_APP/Contents/PlugIns/FinderAgentSync.appex"
INSTALL_PATH="/Applications/FinderAgent.app"
SKIP_INSTALL="${SKIP_INSTALL:-0}"
APP_VERSION="${APP_VERSION:-$(tr -d '[:space:]' < "$ROOT_DIR/VERSION")}"
APP_BUILD="${APP_BUILD:-$(git -C "$ROOT_DIR" rev-list --count HEAD 2>/dev/null || echo 5)}"
DEFAULT_CERT_NAME="FinderAgent Local Dev"
if [[ -z "${SIGN_IDENTITY:-}" ]]; then
  if security find-identity -v -p codesigning 2>/dev/null | grep -Fq "\"$DEFAULT_CERT_NAME\""; then
    SIGN_IDENTITY="$DEFAULT_CERT_NAME"
  else
    SIGN_IDENTITY="-"
  fi
fi

rm -rf "$BUILD_DIR"
mkdir -p "$STAGE_DIR" "$BUILD_DIR/modules"
mkdir -p "$OUT_APP/Contents/MacOS" "$OUT_APP/Contents/Resources"
mkdir -p "$OUT_APPEX/Contents/MacOS" "$OUT_APPEX/Contents/Resources"

# Stage locally to avoid SMB clock-skew errors and speed up compilation
cp -R "$ROOT_DIR/Packages" "$ROOT_DIR/App" "$ROOT_DIR/FinderSyncExt" "$ROOT_DIR/scripts" "$STAGE_DIR/"

SHARED_SOURCES=($(find "$STAGE_DIR/Packages/SharedCore/Sources/SharedCore" -name '*.swift' | sort))
APP_SOURCES=($(find "$STAGE_DIR/App" -name '*.swift' | sort))
EXT_SOURCES=($(find "$STAGE_DIR/FinderSyncExt" -name '*.swift' | sort))

echo "==> Building SharedCore module..."
swiftc -parse-as-library \
  -O \
  -target arm64-apple-macosx14.0 \
  -module-name SharedCore \
  -emit-module \
  -emit-module-path "$BUILD_DIR/modules/SharedCore.swiftmodule" \
  -emit-library \
  -Xlinker -install_name -Xlinker "@rpath/libSharedCore.dylib" \
  -framework AppKit \
  -framework ApplicationServices \
  -framework Foundation \
  -framework CryptoKit \
  -framework Security \
  -framework UserNotifications \
  "${SHARED_SOURCES[@]}" \
  -o "$BUILD_DIR/modules/libSharedCore.dylib"

mkdir -p "$OUT_APP/Contents/Frameworks"
cp "$BUILD_DIR/modules/libSharedCore.dylib" "$OUT_APP/Contents/Frameworks/"

echo "==> Building FinderAgent.app..."
swiftc -parse-as-library \
  -O \
  -target arm64-apple-macosx14.0 \
  -I "$BUILD_DIR/modules" \
  -L "$BUILD_DIR/modules" \
  -lSharedCore \
  -framework AppKit \
  -framework SwiftUI \
  -framework FinderSync \
  -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
  "${APP_SOURCES[@]}" \
  -o "$OUT_APP/Contents/MacOS/FinderAgent"

echo "==> Building FinderAgentSync.appex..."
swiftc -parse-as-library \
  -O \
  -target arm64-apple-macosx14.0 \
  -I "$BUILD_DIR/modules" \
  -L "$BUILD_DIR/modules" \
  -lSharedCore \
  -framework Cocoa \
  -framework Foundation \
  -framework FinderSync \
  -Xlinker -e -Xlinker _NSExtensionMain \
  -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
  -Xlinker -rpath -Xlinker @executable_path/../../../../Frameworks \
  "${EXT_SOURCES[@]}" \
  -o "$OUT_APPEX/Contents/MacOS/FinderAgentSync"

echo "==> Generating AppIcon.icns..."
swift "$STAGE_DIR/scripts/generate_icon.swift" "$BUILD_DIR/AppIcon.iconset"
iconutil -c icns "$BUILD_DIR/AppIcon.iconset" -o "$OUT_APP/Contents/Resources/AppIcon.icns"

cp "$STAGE_DIR/App/Info.plist" "$OUT_APP/Contents/Info.plist"
cp "$STAGE_DIR/FinderSyncExt/Info.plist" "$OUT_APPEX/Contents/Info.plist"

/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $APP_VERSION" "$OUT_APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $APP_BUILD" "$OUT_APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $APP_VERSION" "$OUT_APPEX/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $APP_BUILD" "$OUT_APPEX/Contents/Info.plist"

ACTUAL_APP_VER=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$OUT_APP/Contents/Info.plist")
ACTUAL_EXT_VER=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$OUT_APPEX/Contents/Info.plist")
if [[ "$ACTUAL_APP_VER" != "$APP_VERSION" || "$ACTUAL_EXT_VER" != "$APP_VERSION" ]]; then
  echo "Version mismatch: app=$ACTUAL_APP_VER ext=$ACTUAL_EXT_VER expected=$APP_VERSION" >&2
  exit 1
fi

echo "==> Signing frameworks, appex, and app (identity: $SIGN_IDENTITY)..."
if [[ "$SIGN_IDENTITY" == "-" ]]; then
  echo "    Note: using ad-hoc signing (macOS Accessibility permission resets after rebuild)."
  echo "    Tip: create a self-signed Code Signing cert named '$DEFAULT_CERT_NAME' in Keychain Access"
  echo "         or pass SIGN_IDENTITY='...' to preserve permissions across updates."
fi
codesign --force --sign "$SIGN_IDENTITY" "$OUT_APP/Contents/Frameworks/libSharedCore.dylib"
codesign --force --sign "$SIGN_IDENTITY" --entitlements "$STAGE_DIR/FinderSyncExt/FinderSyncExt.entitlements" "$OUT_APPEX"
codesign --force --sign "$SIGN_IDENTITY" "$OUT_APP"
codesign --verify --deep --strict "$OUT_APP"

if [[ "$SKIP_INSTALL" == "1" ]]; then
  echo "==> Built $OUT_APP (SKIP_INSTALL=1)"
  exit 0
fi

echo "==> Installing to $INSTALL_PATH..."
pkill -x FinderAgent 2>/dev/null || true
pkill -x FinderAgentSync 2>/dev/null || true
rm -rf "$INSTALL_PATH"
cp -R "$OUT_APP" "$INSTALL_PATH"

echo "==> Registering LaunchServices & FinderSync..."
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$INSTALL_PATH"
pluginkit -a "$INSTALL_PATH/Contents/PlugIns/FinderAgentSync.appex"
pluginkit -e use -i com.finderagent.app.FinderSync

echo "==> Registered FinderSync plugin:"
pluginkit -m -v -p com.apple.FinderSync | grep -i finderagent || true
echo "==> Done! Installed $INSTALL_PATH"
