import 'dart:io';

import 'package:crypto/crypto.dart';

/// 私有制品仅允许来自安装目录并匹配编译时锁定的 SHA-256。
/// 缺少锁定值时不可运行，避免意外执行同名文件。
abstract final class WindowsShareCore {
  static const digest = String.fromEnvironment(
    'ANYDECK_WINDOWS_SHARE_CORE_SHA256',
  );

  static Future<bool> check(File file, {String expected = digest}) async {
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(expected)) return false;
    try {
      if (await FileSystemEntity.type(file.path, followLinks: false) !=
          FileSystemEntityType.file) {
        return false;
      }
      final hash = await sha256.bind(file.openRead()).single;
      return hash.toString() == expected;
    } on FileSystemException {
      return false;
    }
  }
}
