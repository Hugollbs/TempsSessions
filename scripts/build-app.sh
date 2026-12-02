#!/bin/bash
# Compile en release et assemble build/TempsSessions.app.
# N'installe rien : copie l'app où tu veux (ex. /Applications) quand tu es satisfait.
set -euo pipefail

cd "$(dirname "$0")/.."

APP_NAME="TempsSessions"
APP_DIR="build/${APP_NAME}.app"

swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"

# On repart d'un dossier propre pour ne pas garder d'anciens fichiers dans le bundle.
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS"
cp "$BIN_DIR/$APP_NAME" "$APP_DIR/Contents/MacOS/$APP_NAME"
cp Resources/Info.plist "$APP_DIR/Contents/Info.plist"

# Signature « ad hoc » (sans compte développeur) : suffisante pour lancer l'app en local.
codesign --force --sign - "$APP_DIR"

echo "App prête : $APP_DIR"
