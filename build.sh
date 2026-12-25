#!/bin/bash
# Сборка .app: ./build.sh            → dist/WebP Конвертер.app
#              ./build.sh install    → ещё и копирует в /Applications
#              ./build.sh dmg        → dist/WebP Конвертер.dmg и открывает его (как `pnpm ship`)
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="WebP Конвертер"
WEBP_PREFIX="${WEBP_PREFIX:-$(brew --prefix webp 2>/dev/null || echo /opt/homebrew/opt/webp)}"
export WEBP_PREFIX
if [[ ! -f "$WEBP_PREFIX/lib/libwebp.a" ]]; then
  echo "Нужен libwebp: brew install webp" >&2
  exit 1
fi

if [[ ! -f Resources/AppIcon.icns ]]; then
  swift scripts/make-icon.swift
  iconutil -c icns Resources/AppIcon.iconset -o Resources/AppIcon.icns
  rm -rf Resources/AppIcon.iconset
fi

swift build -c release --product WebPConverter
BIN="$(swift build -c release --show-bin-path)/WebPConverter"

APP="dist/$APP_NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
codesign --force --sign - "$APP"
echo "Собрано: $APP ($(du -sh "$APP" | cut -f1))"

if [[ "${1:-}" == "install" ]]; then
  rm -rf "/Applications/$APP_NAME.app"
  cp -R "$APP" /Applications/
  echo "Установлено в /Applications/$APP_NAME.app"
fi

if [[ "${1:-}" == "dmg" ]]; then
  DMG="dist/$APP_NAME.dmg"
  STAGE="$(mktemp -d)"
  cp -R "$APP" "$STAGE/"
  ln -s /Applications "$STAGE/Applications"
  rm -f "$DMG"
  hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
  rm -rf "$STAGE"
  echo "Собрано: $DMG ($(du -sh "$DMG" | cut -f1))"
  open "$DMG"
fi
