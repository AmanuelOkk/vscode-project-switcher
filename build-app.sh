#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"
export CLANG_MODULE_CACHE_PATH="$PWD/.build/ModuleCache"
swift build --disable-sandbox -c release

app=".build/VS Code Project Switcher.app"
mkdir -p "$app/Contents/MacOS"
install -m 755 "$(swift build --disable-sandbox -c release --show-bin-path)/ProjectSwitcher" "$app/Contents/MacOS/ProjectSwitcher"
install -m 644 Info.plist "$app/Contents/Info.plist"
codesign --force --sign - "$app"
printf '%s\n' "$PWD/$app"
