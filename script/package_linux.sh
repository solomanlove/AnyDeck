#!/usr/bin/env bash
# 仅从同一份 Flutter Release 生成三种制品，保持运行库、权限与资源布局一致。
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(awk '/^version: / {print $2}' pubspec.yaml)
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+\+[0-9]+$ ]]
test "$(uname -sm)" = 'Linux x86_64'
desktop-file-validate linux/anydeck.desktop
release="$PWD/build/linux/x64/release"
dist="$release/dist"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir -p "$dist"
test -x "$release/bundle/any_deck"
tar -C "$release" -czf "$dist/AnyDeck-linux-x64.tar.gz" bundle

# DEB 按桌面规范注册启动器，系统负责管理原生运行库。
deb="$stage/deb"
install -d "$deb/DEBIAN" "$deb/opt" "$deb/usr/bin"
cp -a "$release/bundle" "$deb/opt/anydeck"
ln -s /opt/anydeck/any_deck "$deb/usr/bin/anydeck"
install -Dm644 linux/anydeck.desktop "$deb/usr/share/applications/anydeck.desktop"
install -Dm644 assets/brand/app_logo.png "$deb/usr/share/icons/hicolor/1024x1024/apps/anydeck.png"
cat > "$deb/DEBIAN/control" <<CONTROL
Package: anydeck
Version: $version
Section: devel
Priority: optional
Architecture: amd64
Maintainer: AnyDeck <solomanlove@users.noreply.github.com>
Homepage: https://github.com/solomanlove/AnyDeck
Depends: libgtk-3-0t64, libayatana-appindicator3-1, libsqlite3-0, libstdc++6, libgl1, libegl1, libegl-mesa0, libgles2, libepoxy0, libmpv2, libavcodec60, libavutil58, libswscale7, libasound2t64
Recommends: adb, libasound2-plugins
Description: AnyDeck desktop toolbox for mobile devices
CONTROL
dpkg-deb --root-owner-group --build "$deb" "$dist/AnyDeck-linux-x64.deb"

# Type 2 AppImage 由固定版本的官方 ELF runtime 和 SquashFS 组成。
app="$stage/AppDir"
mkdir "$app"
cp -a "$release/bundle" "$app/bundle"
install -m644 assets/brand/app_logo.png "$app/anydeck.png"
ln -s anydeck.png "$app/.DirIcon"
sed 's/^Exec=anydeck$/Exec=AppRun/' linux/anydeck.desktop > "$app/anydeck.desktop"
desktop-file-validate "$app/anydeck.desktop"
cat > "$app/AppRun" <<'RUN'
#!/bin/sh
# 同时兼容 FUSE 挂载与 --appimage-extract 后的本地启动。
exec "$(dirname "$0")/bundle/any_deck" "$@"
RUN
chmod 755 "$app/AppRun"
curl -fsSL --retry 3 --max-time 120 -o "$stage/runtime" \
  https://github.com/AppImage/type2-runtime/releases/download/20251108/runtime-x86_64
echo "2fca8b443c92510f1483a883f60061ad09b46b978b2631c807cd873a47ec260d  $stage/runtime" | sha256sum -c -
mksquashfs "$app" "$stage/app.squashfs" -noappend -all-root -comp gzip -no-progress
cd "$dist"
cat "$stage/runtime" "$stage/app.squashfs" > AnyDeck-linux-x64.AppImage
chmod 755 AnyDeck-linux-x64.AppImage
cp "$OLDPWD/agent/distribution/INSTALL-Linux.md" .
sha256sum AnyDeck-linux-x64.{tar.gz,AppImage,deb} INSTALL-Linux.md > SHA256SUMS
