import 'dart:io';

/// 用户级 XDG 登录项。仅响应设置开关，不在启动时写入文件。
class LinuxAutostart {
  LinuxAutostart(this.config, this.executable);

  /// AppImage 挂载路径每次变化，需要保存原文件的绝对路径。
  factory LinuxAutostart.current() {
    final env = Platform.environment;
    final xdg = env['XDG_CONFIG_HOME'] ?? '';
    final home = env['HOME'] ?? '';
    final image = env['APPIMAGE'] ?? '';
    return LinuxAutostart(
      xdg.startsWith('/') ? xdg : (home.isEmpty ? '' : '$home/.config'),
      image.startsWith('/') && env.containsKey('APPDIR')
          ? image
          : Platform.resolvedExecutable,
    );
  }

  final String config;
  final String executable;
  File get _entry => File('$config/autostart/anydeck.desktop');
  static const _marker = 'X-AnyDeck-Managed=true';

  /// Exec 依次处理字段代码、双引号内的特殊字符和 Desktop Entry 转义。
  String get _execLine {
    final escaped = executable
        .replaceAll('%', '%%')
        .replaceAllMapped(RegExp(r'["$\\`]'), (m) => '\\${m[0]}')
        .replaceAll('\\', '\\\\');
    return 'Exec="$escaped"';
  }

  String get _content =>
      '[Desktop Entry]\nType=Application\nName=AnyDeck\n'
      '$_execLine\nIcon=anydeck\nTerminal=false\n$_marker\n';

  /// 不覆盖用户维护的同名条目或符号链接，路径有变化时允许重新注册。
  Future<String> status() async {
    if (!config.startsWith('/') ||
        !executable.startsWith('/') ||
        executable.contains(RegExp(r'[\x00-\x1f]'))) {
      return 'unavailable';
    }
    final type = await FileSystemEntity.type(_entry.path, followLinks: false);
    if (type == FileSystemEntityType.notFound) return 'disabled';
    if (type != FileSystemEntityType.file) return 'unavailable';
    final lines = await _entry.readAsLines();
    if (!lines.contains(_marker)) return 'unavailable';
    final enabled =
        lines.contains(_execLine) &&
        !lines.contains('Hidden=true') &&
        !lines.contains('X-GNOME-Autostart-enabled=false');
    return enabled ? 'enabled' : 'disabled';
  }

  /// 临时文件与目标位于同一文件系统，避免桌面读取到未写完的条目。
  Future<bool> setEnabled(bool enabled) async {
    if (await status() == 'unavailable') return false;
    final entry = _entry;
    if (enabled) {
      await entry.parent.create(recursive: true);
      final temp = await entry.parent.createTemp('.anydeck-');
      try {
        final file = File('${temp.path}/anydeck.desktop');
        await file.writeAsString(_content, flush: true);
        await file.rename(entry.path);
      } finally {
        await temp.delete(recursive: true);
      }
    } else if (await entry.exists()) {
      await entry.delete();
    }
    return (await status() == 'enabled') == enabled;
  }
}
