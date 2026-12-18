import 'dart:io';

/// 为自动挂载指定可写缓存，避免 GUI 从只读目录启动时写入 ./devimages。
class IosDeveloperImageCache {
  IosDeveloperImageCache({this._directory});

  final Directory? _directory;

  Directory get directory => (_directory ?? _defaultDirectory()).absolute;

  Future<List<String>> prepare(List<String> args) async {
    if (args.length < 2 ||
        args[0] != 'image' ||
        args[1] != 'auto' ||
        args.any((arg) => arg == '--basedir' || arg.startsWith('--basedir='))) {
      return args;
    }
    final directory = this.directory;
    await directory.create(recursive: true);
    // go-ios 下载中断后可能留下空版本目录，下一次 mkdir 会直接失败。
    // 仅非递归删除空目录，保留下载中的文件、完整镜像和符号链接。
    await for (final entry in directory.list(followLinks: false)) {
      if (entry is! Directory ||
          !RegExp(r'^\d+\.\d+(?:\.\d+)?$').hasMatch(
            entry.path.split(Platform.pathSeparator).last,
          )) {
        continue;
      }
      try {
        if (await entry.list().isEmpty) await entry.delete();
      } on FileSystemException {
        // 其他进程可能已创建文件或清理目录，交由 go-ios 判断挂载结果。
      }
    }
    return [...args, '--basedir=${directory.path}'];
  }

  static Directory _defaultDirectory() {
    final environment = Platform.environment;
    final userHome = environment['HOME'] ?? environment['USERPROFILE'];
    final cacheRoot = Platform.isMacOS && userHome != null
        ? '$userHome/Library/Caches'
        : Platform.isWindows
        ? environment['LOCALAPPDATA']
        : environment['XDG_CACHE_HOME'] ??
              (userHome == null ? null : '$userHome/.cache');
    return Directory(
      '${cacheRoot ?? Directory.systemTemp.path}/AnyDeck/ios/devimages',
    );
  }
}
