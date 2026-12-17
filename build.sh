#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="AI用量监控.app"
BUILD_DIR="$ROOT/dist"
APP_DIR="$BUILD_DIR/$APP_NAME"
CONTENTS="$APP_DIR/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS" "$RESOURCES"

# Rebuild icon if missing
if [ ! -f "$ROOT/Resources/AppIcon.icns" ]; then
  echo "Generating AppIcon.icns..."
  clang -fobjc-arc -framework Cocoa "$ROOT/Resources/make_icon.m" -o /tmp/make_icon
  /tmp/make_icon "$ROOT/Resources/AppIcon.iconset"
  iconutil -c icns "$ROOT/Resources/AppIcon.iconset" -o "$ROOT/Resources/AppIcon.icns"
  rm -rf /tmp/make_icon "$ROOT/Resources/AppIcon.iconset"
fi

echo "Compiling AIUsageMonitor..."
clang -fobjc-arc -O2 \
  -framework Cocoa \
  -framework WebKit \
  -I"$ROOT/Sources/AIUsageMonitor" \
  "$ROOT/Sources/AIUsageMonitor/UsageCollector.m" \
  "$ROOT/Sources/AIUsageMonitor/main.m" \
  -o "$MACOS/AIUsageMonitor"

cp "$ROOT/Resources/Info.plist" "$CONTENTS/Info.plist"
cp "$ROOT/Resources/hud.html" "$RESOURCES/hud.html"
cp "$ROOT/Resources/AppIcon.icns" "$RESOURCES/AppIcon.icns"

# Ad-hoc sign so macOS Gatekeeper / LaunchServices runs it smoothly
codesign --force --deep --sign - "$APP_DIR" >/dev/null 2>&1 || true

echo "Built: $APP_DIR"

if [ "${1:-}" = "--install" ] || [ "${1:-}" = "--install-desktop" ]; then
  DEST="/Applications/$APP_NAME"
  pkill -f "AIUsageMonitor" 2>/dev/null || true
  sleep 0.3
  rm -rf "$HOME/Desktop/$APP_NAME" "$DEST"
  cp -R "$APP_DIR" "$DEST"
  echo "Installed to: $DEST"
fi
