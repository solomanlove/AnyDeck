#!/usr/bin/env bash
# 在 Windows UCRT64 中编译仓库内的 UxPlay 接收核心。仅构建音频所需的 FFmpeg 模块。
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD"
target="$root/build/windows/airplay"
mkdir -p "$target"
cd "$root/rust/device_bridge"
src=vendor/uxplay/lib
# 先验证 Windows 协议层，避免编译音频库后才发现 C ABI 不匹配。
gcc -std=gnu11 -O2 -DWIN32 -D_WIN32_WINNT=0x0A00 -DPLIST_210 -DPLIST_230 \
  -DOPENSSL_API_COMPAT=0x10101000L -Wno-incompatible-pointer-types \
  -I"$src" -I"$src/playfair" -I"$src/llhttp" -Inative/windows \
  $(pkg-config --cflags libplist-2.0 libcrypto) \
  -shared native/uxplay_bridge.c "$src"/*.c "$src"/{playfair,llhttp,dns_sd}/*.c \
  -o "$target/anydeck_uxplay.dll" -Wl,--export-all-symbols \
  $(pkg-config --libs libplist-2.0 libcrypto) -lwinpthread -liphlpapi -lws2_32 -lbcrypt

# 递归携带实际引用的 UCRT64 动态库，系统 DLL 由 Windows 提供。
copy_dependencies() {
  local dependency
  while read -r dependency; do
    if [[ -f /ucrt64/bin/"$dependency" && ! -f "$target/$dependency" ]]; then
      cp /ucrt64/bin/"$dependency" "$target/"
      copy_dependencies "$target/$dependency"
    fi
  done < <(objdump -p "$1" | awk '/DLL Name:/ {print $3}')
}
copy_dependencies "$target/anydeck_uxplay.dll"
