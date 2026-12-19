import 'dart:io';

/// IPC 仅传宿主系统绝对路径，Windows 限制在本地盘符，拒绝设备名、ADS 和路径回退。
abstract final class ShareHostPath {
  static bool absolute(String path) =>
      Platform.isWindows ? windowsAbsolute(path) : path.startsWith('/');

  static bool windowsAbsolute(String path) {
    if (!RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(path)) return false;
    final parts = path.substring(3).split(RegExp(r'[\\/]'));
    if (parts.last.isEmpty) parts.removeLast();
    final reserved = RegExp(
      r'^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\.|$)',
      caseSensitive: false,
    );
    return parts.every(
      (part) =>
          part.isNotEmpty &&
          !part.endsWith('.') &&
          !part.endsWith(' ') &&
          !RegExp(r'[:*?"<>|\x00-\x1f]').hasMatch(part) &&
          !reserved.hasMatch(part),
    );
  }

  static String name(String path) => Platform.isWindows
      ? path.split(RegExp(r'[\\/]')).last
      : path.split('/').last;

  static String key(String path) =>
      Platform.isWindows ? path.replaceAll('/', '\\').toLowerCase() : path;
}
