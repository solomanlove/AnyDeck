#!/bin/bash
# 将对应架构的更新 helper 嵌入并签名，用户机器无需 Xcode 或其他运行时。
set -euo pipefail
updater_dir="${TARGET_BUILD_DIR:?}/${WRAPPER_NAME:?}/Contents/Helpers"
mkdir -p "$updater_dir"
updater_archs=()
for updater_arch in ${ARCHS:-$(uname -m)}; do
  updater_archs+=(-arch "$updater_arch")
done
xcrun clang -fobjc-arc -Os -Wall -Werror "${updater_archs[@]}" \
  -mmacosx-version-min=12.0 -framework Foundation -framework CoreFoundation \
  "$PROJECT_DIR/Updater/main.m" -o "$updater_dir/anydeck-updater"
codesign --force --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" "$updater_dir/anydeck-updater"
