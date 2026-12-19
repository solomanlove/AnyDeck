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

# 锁定上游源码，仅启用音频解码、AAC 录屏编码和重采样。不编译网络、容器、播放器或命令行。
cd "$target"
archive=ffmpeg-7.1.6.tar.xz
curl -fsSL --retry 3 "https://ffmpeg.org/releases/$archive" -o "$archive"
echo "d1406dea139dba8b99409d78222272fe25fe30cc5dad7e11c70874f45e4ed17f  $archive" | sha256sum -c -
tar -xf "$archive"
cd ffmpeg-7.1.6
./configure --disable-everything --disable-autodetect --disable-x86asm --disable-doc \
  --disable-debug --disable-programs --disable-network --disable-avdevice --disable-avformat \
  --disable-swscale --disable-avfilter --enable-decoder=aac,alac --enable-encoder=aac --enable-swresample
make -j4 libavcodec/libavcodec.a libavutil/libavutil.a libswresample/libswresample.a
gcc -O2 -I. -shared "$root/rust/device_bridge/native/windows/airplay_audio.c" \
  "$root/rust/device_bridge/native/windows/ios_aac.c" \
  -o "$target/anydeck_airplay_audio.dll" -Wl,--export-all-symbols \
  libavcodec/libavcodec.a libswresample/libswresample.a libavutil/libavutil.a \
  -lbcrypt -lwinpthread -lm -lole32 -luuid
copy_dependencies "$target/anydeck_airplay_audio.dll"
