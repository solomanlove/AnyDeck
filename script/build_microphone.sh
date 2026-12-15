#!/bin/bash
# 直接内嵌双架构 HAL 驱动。构建过程不写系统目录，也不重启音频服务。
set -euo pipefail
source_dir="$(cd "$(dirname "$0")/../macos/Microphone" && pwd)"
dest="${1:-$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH}"
mkdir -p "$dest"
stage="$(mktemp -d "$dest/.anydeck-mic.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
bundle="$stage/AnyDeckMicrophone.driver"
mkdir -p "$bundle/Contents/MacOS"
cp "$source_dir/Info.plist" "$bundle/Contents/"
xcrun clang -arch arm64 -arch x86_64 -mmacosx-version-min=11.0 -O2 -Wall -Werror \
  -bundle "$source_dir/Driver.c" -framework CoreAudio -framework CoreFoundation \
  -o "$bundle/Contents/MacOS/AnyDeckMicrophone"
codesign --force --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" "$bundle"
codesign --verify --strict --all-architectures "$bundle"
archs="$(lipo -archs "$bundle/Contents/MacOS/AnyDeckMicrophone")"
[[ " $archs " == *" arm64 "* && " $archs " == *" x86_64 "* ]]

# 清理旧版构建残留，校验通过后才更新 App 资源。
rm -f "$dest/AnyDeckMicrophone.pkg"
rm -rf "$dest/AnyDeckMicrophone.driver"
mv "$bundle" "$dest/AnyDeckMicrophone.driver"
