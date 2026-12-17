#!/usr/bin/env zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${1:-$(tr -d '[:space:]' < "$ROOT_DIR/VERSION")}"
BUILD_DIR="${TMPDIR:-/tmp}/FinderAgentBuild"
DMG_STAGE="$BUILD_DIR/dmg_stage"
TMP_DMG="$BUILD_DIR/FinderAgent-${VERSION}-arm64.dmg"
OUT_DIR="$ROOT_DIR/dist"
DMG_PATH="$OUT_DIR/FinderAgent-${VERSION}-arm64.dmg"

APP_VERSION="$VERSION" SKIP_INSTALL=1 "$ROOT_DIR/scripts/build_local.sh"

rm -rf "$DMG_STAGE" "$TMP_DMG"
mkdir -p "$DMG_STAGE" "$OUT_DIR"
cp -R "$BUILD_DIR/FinderAgent.app" "$DMG_STAGE/"
ln -s /Applications "$DMG_STAGE/Applications"

hdiutil create \
  -volname "FinderAgent ${VERSION}" \
  -srcfolder "$DMG_STAGE" \
  -ov \
  -format UDZO \
  "$TMP_DMG"

cp -f "$TMP_DMG" "$DMG_PATH"
(cd "$OUT_DIR" && shasum -a 256 "$(basename "$DMG_PATH")" > "$(basename "$DMG_PATH").sha256")
ls -lh "$DMG_PATH" "${DMG_PATH}.sha256"
cat "${DMG_PATH}.sha256"
