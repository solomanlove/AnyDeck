#!/usr/bin/env bash
# 仅用于一次性 Ubuntu Runner，在安装前后比对三个制品并分别启动。
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
version=$(awk '/^version: / {print $2}' pubspec.yaml)
cd build/linux/dist
sha256sum -c SHA256SUMS
tar -xzf AnyDeck-linux-x64.tar.gz
chmod +x AnyDeck-linux-x64.AppImage
./AnyDeck-linux-x64.AppImage --appimage-extract > /dev/null
diff -qr bundle squashfs-root/bundle
test -x squashfs-root/AppRun
test "$(dpkg-deb -f AnyDeck-linux-x64.deb Package)" = anydeck
test "$(dpkg-deb -f AnyDeck-linux-x64.deb Version)" = "$version"
test "$(dpkg-deb -f AnyDeck-linux-x64.deb Architecture)" = amd64
if dpkg-query -W anydeck 2>/dev/null || test -e /opt/anydeck || test -e /usr/bin/anydeck; then
  echo '拒绝覆盖已有 AnyDeck 安装' >&2
  exit 1
fi
# 仅回收本轮安装的软件包，保留用户数据。
trap 'sudo dpkg --purge anydeck' EXIT
sudo apt-get install -y --no-install-recommends ./AnyDeck-linux-x64.deb
diff -qr bundle /opt/anydeck
test -f /usr/share/applications/anydeck.desktop
test -f /usr/share/icons/hicolor/1024x1024/apps/anydeck.png
test "$(readlink -f /usr/bin/anydeck)" = /opt/anydeck/any_deck
verify_window() {
  dbus-run-session -- xvfb-run -a -s '-screen 0 1440x960x24' \
    /usr/bin/python3 "$root/script/verify_linux.py" "$1" "logs/$2" "$3"
}
verify_window bundle portable bundle/any_deck
verify_window squashfs-root/bundle appimage squashfs-root/AppRun
verify_window /opt/anydeck deb /usr/bin/anydeck
sudo dpkg --purge anydeck
trap - EXIT
test ! -e /opt/anydeck
test ! -L /usr/bin/anydeck
test ! -e /usr/share/applications/anydeck.desktop
test ! -e /usr/share/icons/hicolor/1024x1024/apps/anydeck.png
