#!/bin/bash
# 将通用 HAL 驱动封装为独立安装包。构建过程不写系统目录，也不重启音频服务。
set -euo pipefail
source_dir="$(cd "$(dirname "$0")/../macos/Microphone" && pwd)"
dest="${1:-$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH}"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
bundle="$stage/root/AnyDeckMicrophone.driver"
mkdir -p "$bundle/Contents/MacOS" "$dest"
cp "$source_dir/Info.plist" "$bundle/Contents/"
xcrun clang -arch arm64 -arch x86_64 -mmacosx-version-min=11.0 -O2 -Wall -Werror \
  -bundle "$source_dir/Driver.c" -framework CoreAudio -framework CoreFoundation \
  -o "$bundle/Contents/MacOS/AnyDeckMicrophone"
codesign --force --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" "$bundle"
sign=()
if [[ -n "${ANYDECK_INSTALLER_IDENTITY:-}" ]]; then
  sign=(--sign "$ANYDECK_INSTALLER_IDENTITY")
fi
pkgbuild --root "$stage/root" --install-location /Library/Audio/Plug-Ins/HAL \
  --identifier com.github.anydeck.microphone.pkg --version 1 \
  ${sign[@]+"${sign[@]}"} "$dest/AnyDeckMicrophone.pkg"

# 校验安装包中的实际负载，避免只有安装器入口而缺失可加载的驱动。
pkgutil --expand-full "$dest/AnyDeckMicrophone.pkg" "$stage/expanded"
payload="$stage/expanded/Payload/AnyDeckMicrophone.driver"
codesign --verify --strict --all-architectures "$payload"
archs="$(lipo -archs "$payload/Contents/MacOS/AnyDeckMicrophone")"
[[ " $archs " == *" arm64 "* && " $archs " == *" x86_64 "* ]]
