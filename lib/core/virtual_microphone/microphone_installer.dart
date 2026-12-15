// 使用系统授权框执行固定的 HAL 管理操作，不接收来自 UI 的路径或命令。
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../process/bounded_process.dart';

enum MicAction { install, update, uninstall }

enum MicResult { done, cancelled, failed }

const micBundleName = 'AnyDeckMicrophone.driver';
const installedMic = '/Library/Audio/Plug-Ins/HAL/$micBundleName';
String get embeddedMic =>
    '${File(Platform.resolvedExecutable).parent.parent.path}/Resources/$micBundleName';

/// AppleScript 只引用参数，不把 App 路径拼入脚本源码。取消授权单独返回。
const micAuthorization = r'''
on run argv
  set cmd to "/bin/sh -c " & quoted form of (item 1 of argv) & " anydeck-mic"
  repeat with i from 2 to count of argv
    set cmd to cmd & " " & quoted form of (item i of argv)
  end repeat
  try
    do shell script cmd with administrator privileges
    return "done"
  on error number -128
    return "cancelled"
  end try
end run
''';

/// 只复制驱动需要的三个文件，避免递归复制链接或额外内容。临时目录和目标位于同一卷。
/// 安装前复核摘要、标识及签名，更新替换失败时恢复原目录。
const micTransaction = r'''
set -eu
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
umask 022
hal=/Library/Audio/Plug-Ins/HAL
target="$hal/AnyDeckMicrophone.driver"
[ ! -L "$hal" ] && [ ! -L "$target" ] || exit 1
mkdir -p "$hal"
case "$1" in
  install) [ ! -e "$target" ] ;;
  update|uninstall)
    [ -d "$target" ]
    [ "$(plutil -extract CFBundleIdentifier raw -o - "$target/Contents/Info.plist")" = com.github.anydeck.microphone ]
    ;;
  *) exit 1 ;;
esac
stage=$(mktemp -d "$hal/.AnyDeckMic.XXXXXXXX")
cleanup() {
  if [ -d "$stage/old" ] && [ ! -e "$target" ]; then
    mv "$stage/old" "$target" || return 1
  fi
  rm -rf "$stage"
}
trap cleanup EXIT
if [ "$1" = uninstall ]; then
  mv "$target" "$stage/removed"
  exit 0
fi
new="$stage/AnyDeckMicrophone.driver"
mkdir -p "$new/Contents/MacOS" "$new/Contents/_CodeSignature"
copy_file() {
  [ -f "$source/$1" ] && [ ! -L "$source/$1" ] || exit 1
  /usr/bin/install -m "$2" "$source/$1" "$new/Contents/$1"
  hash=$(shasum -a 256 < "$new/Contents/$1")
  [ "${hash%% *}" = "$3" ]
}
source="$2/Contents"
copy_file Info.plist 644 "$3"
copy_file MacOS/AnyDeckMicrophone 755 "$4"
copy_file _CodeSignature/CodeResources 644 "$5"
codesign --verify --strict --all-architectures -R='identifier "com.github.anydeck.microphone"' "$new"
if [ "$1" = update ]; then
  mv "$target" "$stage/old"
fi
mv "$new" "$target"
''';

/// 使用普通用户权限检查内嵌资源，并绑定授权前的文件内容。
Future<MicResult> manageMicDriver(MicAction action) async {
  if (!Platform.isMacOS) return MicResult.failed;
  final args = ['-e', micAuthorization, micTransaction, action.name];
  if (action != MicAction.uninstall) {
    final check = await runBoundedProcess('/usr/bin/codesign', [
      '--verify',
      '--strict',
      '--all-architectures',
      '-R=identifier "com.github.anydeck.microphone"',
      embeddedMic,
    ]);
    if (check.exitCode != 0) return MicResult.failed;
    args.add(embeddedMic);
    for (final file in const [
      'Info.plist',
      'MacOS/AnyDeckMicrophone',
      '_CodeSignature/CodeResources',
    ]) {
      final bytes = await File('$embeddedMic/Contents/$file').readAsBytes();
      args.add(sha256.convert(bytes).toString());
    }
  }
  final result = await runBoundedProcess(
    '/usr/bin/osascript',
    args,
    timeout: const Duration(minutes: 2),
  );
  if (result.exitCode != 0) return MicResult.failed;
  return switch (result.stdout.toString().trim()) {
    'done' => MicResult.done,
    'cancelled' => MicResult.cancelled,
    _ => MicResult.failed,
  };
}
