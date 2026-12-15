#!/bin/bash
# 在 macOS 图形会话中验证 AnyDeck 的 Debug 启动。可传 --use-application-binary 指定同一测试入口的预构建包。
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."

# flutter run 在测试进程异常退出时也可能返回 0。必须同时检查 CLI 日志和 Dart 成功标记。
script/flutter.sh run -d macos --debug --no-pub --no-hot \
  -t test/native/macos_window_startup_smoke.dart "$@" 2>&1 | awk '
    { print }
    /Invalid engine handle|Failed to send message to Flutter engine|Failed to foreground app/ { failed = 1 }
    /AnyDeck macOS 窗口启动回归通过/ { passed = 1 }
    END { exit (failed || !passed) }
  '
