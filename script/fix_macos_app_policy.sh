#!/bin/bash
# 清理 macOS 调试/本地构建产物的来源策略属性，并重新进行本地签名。

set -e

APP_PATH="${1:-}"

if [ -z "$APP_PATH" ]; then
  echo "Usage: $0 <path-to-app>"
  exit 1
fi

if [ ! -d "$APP_PATH" ]; then
  echo "Skip macOS app policy fix: app not found at $APP_PATH"
  exit 0
fi

# Xcode 已签名的主应用和内嵌系统扩展必须保留原团队身份。验签失败交给构建者处理。
signature=$(codesign -d --verbose=4 "$APP_PATH" 2>&1) || signature=""
team=$(sed -n 's/^TeamIdentifier=//p' <<< "$signature")
if [[ -n "$team" && "$team" != "not set" ]]; then
  codesign --verify --deep --strict "$APP_PATH"
  echo "已验证并保留团队签名：$APP_PATH"
  exit 0
fi

echo "Fixing macOS app policy attributes: $APP_PATH"

# com.apple.provenance / quarantine 可能导致 dyld 拒绝加载 adhoc 签名 framework。
xattr -dr com.apple.provenance "$APP_PATH" 2>/dev/null || true
xattr -dr com.apple.quarantine "$APP_PATH" 2>/dev/null || true

# 清理扩展属性后重新签名，确保 FlutterMacOS.framework 与动态库仍满足本地调试签名要求。
codesign --force --deep --sign - \
  --preserve-metadata=entitlements,requirements,flags,runtime "$APP_PATH"
