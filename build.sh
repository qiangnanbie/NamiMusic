#!/bin/bash
# Run with Xcode 16 or newer on a Mac. No Apple account is needed for packaging.
set -euo pipefail
cd "$(dirname "$0")"

target=${1:-all}
case "$target" in
    all|mac|ios|simulator) ;;
    *) echo "Usage: bash build.sh [all|mac|ios|simulator]" >&2; exit 2 ;;
esac
if ! command -v xcodebuild >/dev/null; then
    echo "请在安装了 Xcode 16 或更新版本的 Mac 上构建。" >&2
    exit 1
fi

out="$PWD/dist"
derived="$PWD/.build/DerivedData"
products="$derived/Build/Products"
mkdir -p "$out"
stage=$(mktemp -d "$out/.pack.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT

build_app() {
    local platform=$1
    shift
    xcodebuild -project NamiMusic.xcodeproj -scheme NamiMusic \
        -configuration Release -derivedDataPath "$derived" \
        -destination "generic/platform=$platform" "$@" build
}

check_music() {
    if [[ ! -s "$1/Demo/tracks.json" ]]; then
        echo "缺少试听曲清单 $1/Demo/tracks.json" >&2
        exit 1
    fi
}

if [[ "$target" == mac || "$target" == all ]]; then
    build_app macOS CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=-
    app="$products/Release/NamiMusic.app"
    check_music "$app/Contents/Resources"
    codesign --verify --strict "$app"
    ditto -c -k --keepParent "$app" "$stage/NamiMusic-macOS.zip"
    mv "$stage/NamiMusic-macOS.zip" "$out/"
    echo "$out/NamiMusic-macOS.zip"
fi

if [[ "$target" == ios || "$target" == all ]]; then
    build_app iOS CODE_SIGNING_ALLOWED=NO
    app="$products/Release-iphoneos/NamiMusic.app"
    check_music "$app"
    mkdir "$stage/Payload"
    ditto "$app" "$stage/Payload/NamiMusic.app"
    ditto -c -k --norsrc --keepParent "$stage/Payload" "$stage/NamiMusic-iOS-unsigned.ipa"
    mv "$stage/NamiMusic-iOS-unsigned.ipa" "$out/"
    echo "$out/NamiMusic-iOS-unsigned.ipa"
fi

if [[ "$target" == simulator ]]; then
    build_app "iOS Simulator"
    app="$products/Release-iphonesimulator/NamiMusic.app"
    check_music "$app"
    echo "$app"
fi
