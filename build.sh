#!/bin/zsh
# Compila e instala "Contas IA.app" em /Applications (assinatura local, só para este Mac).
# Uso: ./build.sh            → compila e instala
#      ./build.sh --zip      → também gera build/ContasIA-macOS.zip (para os Releases)
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
APP="build/Contas IA.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/ContasIA "$APP/Contents/MacOS/ContasIA"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"   # gerado por: swift scripts/icone.swift
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>io.github.chaconlucas.contas-ia</string>
  <key>CFBundleName</key><string>Contas IA</string>
  <key>CFBundleDisplayName</key><string>Contas IA</string>
  <key>CFBundleExecutable</key><string>ContasIA</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleShortVersionString</key><string>1.4</string>
  <key>CFBundleVersion</key><string>5</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>CFBundleDevelopmentRegion</key><string>pt-BR</string>
</dict></plist>
PLIST
codesign --force --deep -s - "$APP"
if [[ "${1:-}" == "--zip" ]]; then
  (cd build && rm -f ContasIA-macOS.zip && ditto -c -k --keepParent "Contas IA.app" ContasIA-macOS.zip)
  echo "Zip: build/ContasIA-macOS.zip"
fi
osascript -e 'quit app "Contas IA"' 2>/dev/null || true
rm -rf "/Applications/Contas IA.app"
cp -R "$APP" /Applications/
echo "Instalado: /Applications/Contas IA.app"
