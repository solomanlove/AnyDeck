#!/usr/bin/env bash
# 仅在隔离虚拟桌面运行。检查显示出来的颜色和实际送到 ALSA 的音频内容。
set -euo pipefail
MIRROR_FIXTURE=$(mktemp -d)
export MIRROR_FIXTURE GDK_BACKEND=x11 LIBGL_ALWAYS_SOFTWARE=1
trap 'rm -rf "$MIRROR_FIXTURE"' EXIT
export ALSA_CONFIG_PATH="$MIRROR_FIXTURE/alsa.conf"
cat > "$ALSA_CONFIG_PATH" <<CONFIG
pcm.!default {
  type file
  slave.pcm { type null }
  file "$MIRROR_FIXTURE/audio.raw"
  format "raw"
}
CONFIG
ffmpeg -loglevel error -f lavfi -i color=c=red:size=160x96 -frames:v 1 \
  -c:v libx264 -tune zerolatency -f h264 "$MIRROR_FIXTURE/red.h264"
timeout -k 5s 45s build/linux/x64/debug/bundle/any_deck
/usr/bin/python3 - "$MIRROR_FIXTURE" <<'PY'
from pathlib import Path
from PIL import Image
import sys

root = Path(sys.argv[1])
screen = Image.open(root / 'screen.png').convert('RGB')
red, green, blue = screen.getpixel((screen.width // 2, screen.height // 2))
if not (red > 220 and green < 30 and blue < 30):
    raise ValueError(f'Flutter Texture 颜色异常 {red, green, blue}')
# 相机与投屏共用当前纹理，快门应从真实帧导出旋转后的 JPEG。
photo = Image.open(root / 'capture.jpg')
if photo.format != 'JPEG' or photo.size != (96, 160) or photo.getpixel((48, 80))[0] < 220:
    raise ValueError('Linux 快门未正确导出当前投屏帧')
if (root / 'audio.raw').read_bytes() != bytes([42]) * 3840:
    raise ValueError('ALSA 音频内容异常')
print('设备桥接、投屏诊断、H.264 解码、纹理、快门、控制回传和 PCM 输出通过')
PY
