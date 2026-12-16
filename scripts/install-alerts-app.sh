#!/usr/bin/env bash
# Builds ~/Applications/AntigravityAlerts.app on macOS with Antigravity's icon
# so side notification banners show the Antigravity app icon instead of Terminal.
# Never executes the notifier binary from non-GUI/sandboxed shells (to avoid silent macOS denial).

set -euo pipefail

if [ "$(uname -s)" != "Darwin" ]; then
  echo "Error: AntigravityAlerts.app is macOS-only." >&2
  exit 1
fi

# 1. Locate Homebrew terminal-notifier.app
TN_APP=""
if command -v brew >/dev/null 2>&1; then
  TN_PREFIX="$(brew --prefix terminal-notifier 2>/dev/null || true)"
  if [ -n "$TN_PREFIX" ] && [ -d "$TN_PREFIX/terminal-notifier.app" ]; then
    TN_APP="$TN_PREFIX/terminal-notifier.app"
  fi
fi

if [ -z "$TN_APP" ]; then
  TN_BIN="$(command -v terminal-notifier 2>/dev/null || true)"
  if [ -n "$TN_BIN" ]; then
    REAL_BIN="$(python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$TN_BIN" 2>/dev/null || true)"
    case "$REAL_BIN" in
      *.app/Contents/MacOS/*)
        TN_APP="${REAL_BIN%%/Contents/MacOS/*}"
        ;;
    esac
  fi
fi

if [ -z "$TN_APP" ] || [ ! -d "$TN_APP" ]; then
  echo "Error: terminal-notifier.app not found. Install it first:" >&2
  echo "  brew install terminal-notifier" >&2
  exit 1
fi

# 2. Locate Antigravity icon
ICON_SRC=""
if [ -f "/Applications/Antigravity.app/Contents/Resources/icon.icns" ]; then
  ICON_SRC="/Applications/Antigravity.app/Contents/Resources/icon.icns"
elif [ -d "/Applications/Antigravity.app/Contents/Resources" ]; then
  ICON_SRC="$(find /Applications/Antigravity.app/Contents/Resources -maxdepth 1 -name '*.icns' | head -n 1 || true)"
fi

if [ -z "$ICON_SRC" ] || [ ! -f "$ICON_SRC" ]; then
  echo "Error: Antigravity icon (.icns) not found under /Applications/Antigravity.app/Contents/Resources/." >&2
  exit 1
fi

# 3. Copy bundle to ~/Applications/AntigravityAlerts.app
DEST_DIR="$HOME/Applications"
DEST_APP="$DEST_DIR/AntigravityAlerts.app"
PLIST="$DEST_APP/Contents/Info.plist"
PLIST_BUDDY="/usr/libexec/PlistBuddy"

mkdir -p "$DEST_DIR"
rm -rf "$DEST_APP"
cp -R "$TN_APP" "$DEST_APP"

# 4. Install icon and update Info.plist
cp "$ICON_SRC" "$DEST_APP/Contents/Resources/Antigravity.icns"

set_plist() {
  local key="$1"
  local val="$2"
  if "$PLIST_BUDDY" -c "Print :$key" "$PLIST" >/dev/null 2>&1; then
    "$PLIST_BUDDY" -c "Set :$key $val" "$PLIST"
  else
    "$PLIST_BUDDY" -c "Add :$key string $val" "$PLIST"
  fi
}

set_plist "CFBundleIdentifier" "com.local.antigravity-alerts"
set_plist "CFBundleName" "Antigravity Alerts"
set_plist "CFBundleDisplayName" "Antigravity Alerts"
set_plist "CFBundleIconFile" "Antigravity"

# 5. Ad-hoc codesign so macOS treats the customized bundle consistently
codesign --force --deep --sign - "$DEST_APP"

echo "Built: $DEST_APP"
echo ""
echo "IMPORTANT: Run this ONCE in your macOS Terminal.app (GUI session) to grant notification permission:"
echo "  ~/Applications/AntigravityAlerts.app/Contents/MacOS/terminal-notifier -title \"Antigravity\" -message \"Notifications enabled\" -activate com.google.antigravity && ~/Applications/AntigravityAlerts.app/Contents/MacOS/terminal-notifier -diagnose"
