#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="TBTools"
BUNDLE_ID="com.sage.tbtools"
VERSION="1.2.6"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
INSTALL_PATH="/Applications/$APP_NAME.app"

INSTALL=false
RUN=false

for arg in "$@"; do
  case "$arg" in
    --install) INSTALL=true ;;
    --run) RUN=true ;;
    *)
      echo "Ús: $0 [--install] [--run]"
      exit 1
      ;;
  esac
done

echo "==> Compilant $APP_NAME (release)..."
cd "$ROOT_DIR"
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)/$APP_NAME"
if [[ ! -f "$BIN_PATH" ]]; then
  echo "Error: no s'ha trobat el binari a $BIN_PATH"
  exit 1
fi

echo "==> Generant icona d'aplicació..."
swift "$ROOT_DIR/scripts/generate-icon.swift"

echo "==> Empaquetant $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
chmod +x "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"

cat > "$APP_BUNDLE/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>ca</string>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>9</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSLocationUsageDescription</key>
    <string>TBTools necessita accés a la ubicació per mostrar el nom real (SSID) de la xarxa Wi-Fi i detectar la ubicació automàtica del widget de Temps.</string>
    <key>NSLocationWhenInUseUsageDescription</key>
    <string>TBTools necessita accés a la ubicació per mostrar el nom real (SSID) de la xarxa Wi-Fi i detectar la ubicació automàtica del widget de Temps.</string>
</dict>
</plist>
EOF

echo "==> Signant (ad-hoc amb requisit estable per Bundle ID) $APP_BUNDLE..."
codesign --force --deep --sign - --identifier "$BUNDLE_ID" -r="designated => identifier \"$BUNDLE_ID\"" "$APP_BUNDLE"

if $INSTALL; then
  echo "==> Instal·lant a $INSTALL_PATH..."
  pkill -x "$APP_NAME" 2>/dev/null || true
  sleep 0.5
  rm -rf "$INSTALL_PATH"
  cp -R "$APP_BUNDLE" "$INSTALL_PATH"
  codesign --verify --deep --strict "$INSTALL_PATH"
fi

if $RUN; then
  TARGET_APP="$APP_BUNDLE"
  if $INSTALL; then
    TARGET_APP="$INSTALL_PATH"
  fi
  echo "==> Llançant $TARGET_APP..."
  open "$TARGET_APP"
fi

echo "==> Fet!"
