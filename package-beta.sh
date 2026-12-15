#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"
./build-app.sh
project_switcher_output="$PWD/.build/beta"
mkdir -p "$project_switcher_output"
project_switcher_arch=$(uname -m)
case "$project_switcher_arch" in
    arm64) project_switcher_target=darwin-arm64 ;;
    x86_64) project_switcher_target=darwin-x64 ;;
    *) printf 'Unsupported macOS architecture: %s\n' "$project_switcher_arch" >&2; exit 1 ;;
esac
export npm_config_cache="$PWD/.build/npm-cache"
ditto -c -k --sequesterRsrc --keepParent ".build/VS Code Project Switcher.app" \
    "$project_switcher_output/ProjectSwitcher-$project_switcher_target.zip"
cd extension
mkdir -p resources
cp "$project_switcher_output/ProjectSwitcher-$project_switcher_target.zip" resources/
npm exec --yes --package @vscode/vsce@4.1.1 -- vsce package --no-dependencies --allow-missing-repository \
    --skip-license --target "$project_switcher_target" --out "$project_switcher_output/"
