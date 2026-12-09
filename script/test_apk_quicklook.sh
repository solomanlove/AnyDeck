#!/bin/bash
# 用真实 APK、编译过的清单和 Quick Look 控制器验证预览，无需启动 AnyDeck 或连接设备。
set -euo pipefail
cd "$(dirname "$0")/.."
work_dir=$(mktemp -d "${TMPDIR:-/tmp}/anydeck-apk-preview.XXXXXX")
trap 'rm -rf "$work_dir"' EXIT
DERIVED_FILE_DIR="$work_dir" script/build_apk_inspector.sh --preview-library
xcrun swiftc -parse-as-library -target "$(uname -m)-apple-macosx12.0" \
  -import-objc-header macos/AnyDeckAPKPreview/PreviewBridge.h \
  macos/AnyDeckAPKPreview/*.swift test/native/apk_quicklook_test.swift \
  "$work_dir/libanydeck_apk_inspector.a" -o "$work_dir/preview-tests"

cp assets/android/usage_companion.apk "$work_dir/中文 路径.APK"
python3 - "$work_dir" <<'PY'
from pathlib import Path
import sys
from zipfile import ZipFile

root = Path(sys.argv[1])
fixtures = Path('rust/apk_inspector/tests/fixtures')
for name, manifest in [('base', 'base-manifest.axml'), ('split', 'split-manifest.axml')]:
    with ZipFile(root / (name + '.apk'), 'w') as archive:
        archive.write(fixtures / manifest, 'AndroidManifest.xml')
        archive.writestr('lib/arm64-v8a/libfixture.so', b'fixture')
(root / 'broken.apk').write_bytes(b'broken')
PY
"$work_dir/preview-tests" "$work_dir"
