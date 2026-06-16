#!/usr/bin/env bash
# Builds Pendel.app — a self-contained menu-bar agent bundle.
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="Pendel"
APP="${APP_NAME}.app"
BIN_NAME="Pendel"   # internal executable / Swift product name (matches Package.swift)

echo "▸ Compiling (release)…"
swift build -c release

BIN_DIR="$(swift build -c release --show-bin-path)"
BIN_PATH="${BIN_DIR}/${BIN_NAME}"

echo "▸ Assembling ${APP}…"
rm -rf "${APP}"
mkdir -p "${APP}/Contents/MacOS" "${APP}/Contents/Resources"
cp "${BIN_PATH}" "${APP}/Contents/MacOS/${BIN_NAME}"
cp AppIcon.icns "${APP}/Contents/Resources/AppIcon.icns"

# SwiftPM resource bundle (Bundle.module) — copy it next to the executable so
# the bundled assets (e.g. the Buy Me a Coffee button) resolve at runtime.
for bundle in "${BIN_DIR}"/*.bundle; do
  [ -e "${bundle}" ] && cp -R "${bundle}" "${APP}/Contents/Resources/"
done

cat > "${APP}/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>            <string>Pendel</string>
    <key>CFBundleDisplayName</key>     <string>Pendel</string>
    <key>CFBundleIdentifier</key>      <string>app.kierkels.pendel</string>
    <key>CFBundleExecutable</key>      <string>Pendel</string>
    <key>CFBundleIconFile</key>        <string>AppIcon</string>
    <key>CFBundlePackageType</key>     <string>APPL</string>
    <key>CFBundleShortVersionString</key> <string>1.0</string>
    <key>CFBundleVersion</key>         <string>1</string>
    <key>NSHumanReadableCopyright</key> <string>© 2026 Roland Kierkels</string>
    <key>LSMinimumSystemVersion</key>  <string>14.0</string>
    <key>LSUIElement</key>             <true/>
    <key>NSHighResolutionCapable</key> <true/>
    <key>NSLocationWhenInUseUsageDescription</key> <string>Pendel gebruikt je locatie om automatisch het juiste traject te kiezen.</string>
    <key>NSLocationUsageDescription</key>          <string>Pendel gebruikt je locatie om automatisch het juiste traject te kiezen.</string>
</dict>
</plist>
PLIST

# Ad-hoc codesign so Gatekeeper/LaunchServices is happy launching it locally.
codesign --force --deep --sign - "${APP}" >/dev/null 2>&1 || true

# In CI (GitHub Actions sets CI=true) we only want the assembled bundle — the
# release workflow packages it into a DMG. Skip the local install + launch.
if [ -n "${CI:-}" ]; then
  echo "✓ Built ${APP} (CI: skipping install/launch)"
  exit 0
fi

# Install into /Applications, replacing any existing copy (quit it first so the
# running instance doesn't hold onto the old bundle).
echo "▸ Installing to /Applications…"
osascript -e "tell application \"${APP_NAME}\" to quit" >/dev/null 2>&1 || true
pkill -x "${BIN_NAME}" >/dev/null 2>&1 || true
rm -rf "/Applications/${APP}"
cp -R "${APP}" "/Applications/${APP}"

# Relaunch the freshly installed copy.
echo "▸ Launching…"
open "/Applications/${APP}"

echo "✓ Built, installed and launched /Applications/${APP}"
echo "  Autostart:     System Settings → General → Login Items → +  →  ${APP}"
