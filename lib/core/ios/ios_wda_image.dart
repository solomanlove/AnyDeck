import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../adb/adb_result.dart';
import 'ios_command_service.dart';

/// iOS 15.8.x 会卸载 go-ios 自动选择的 15.7 镜像，即使 CLI 返回成功。
/// 仅此系统分支使用真机验证过的 15.5 镜像，不覆盖其他系统的缓存。
class IosWdaImage {
  IosWdaImage(this.commands, {this.resolve = _resolve});

  final IosCommandService commands;
  final Future<File> Function(Directory) resolve;

  Future<void> prepare(String udid, void Function() checkCancelled) async {
    final target = '--udid=$udid';
    final info = await commands.run(['info', target]);
    checkCancelled();
    if (!info.isSuccess || !_needsCompatibility(info.stdout)) {
      final result = await commands.run([
        'image',
        'auto',
        target,
      ], timeout: const Duration(seconds: 60));
      checkCancelled();
      if (!result.isSuccess) throw StateError('iosWdaImageFailed');
      return;
    }

    Future<bool> mounted() async {
      final list = await commands.run(['image', 'list', target]);
      checkCancelled();
      return hasSignature(list);
    }

    if (await mounted()) return;
    late final File image;
    try {
      image = await resolve(commands.developerImageDirectory);
    } on IOException {
      throw StateError('iosWdaImageFailed');
    } on TimeoutException {
      throw StateError('iosWdaImageFailed');
    }
    checkCancelled();
    final result = await commands.run([
      'image',
      'mount',
      '--path=${image.path}',
      target,
    ]);
    checkCancelled();
    if (!result.isSuccess || !await mounted()) {
      throw StateError('iosWdaImageFailed');
    }
  }

  static bool _needsCompatibility(String output) {
    try {
      final info = jsonDecode(output);
      return info is Map &&
          RegExp(r'^15\.8(?:\.\d+)?$').hasMatch('${info['ProductVersion']}');
    } on FormatException {
      return false;
    }
  }

  // go-ios 1.2 将 image list 的结果写在 stderr，不能仅判断退出码。
  static bool hasSignature(AdbResult result) =>
      result.isSuccess &&
      RegExp(r'"signature"\s*:\s*"[0-9a-fA-F]+"')
          .hasMatch('${result.stdout}\n${result.stderr}');

  static const _hashes = {
    'DeveloperDiskImage.dmg':
        'ce681dc880df4ca94d52f7baecedeff04a26e770a01f53bd93952ef4e8688eeb',
    'DeveloperDiskImage.dmg.signature':
        'ab8f34b290af7a244b50d40a9a349b9c2b18b907d0e34ebf3a8ddb6a0644d3a9',
  };

  // 下载源与 go-ios 一致。先在临时目录校验两份文件，避免中断留下半份镜像。
  static Future<File> _resolve(Directory root) async {
    final directory = Directory('${root.path}/15.5');
    final image = File('${directory.path}/DeveloperDiskImage.dmg');
    if (await _valid(directory)) return image;
    await root.create(recursive: true);
    final staging = await root.createTemp('wda-');
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    // 即使服务端持续缓慢返回数据，也为整个下载设置上限。
    final deadline = Timer(
      const Duration(seconds: 60),
      () => client.close(force: true),
    );
    try {
      for (final name in _hashes.keys) {
        final file = File('${staging.path}/$name');
        final url = Uri.https(
          'raw.githubusercontent.com',
          '/mspvirajpatel/Xcode_Developer_Disk_Images/master/Developer Disk Image/15.5/$name',
        );
        final request = await client.getUrl(url);
        final response = await request.close().timeout(
          const Duration(seconds: 15),
        );
        if (response.statusCode != 200) {
          throw HttpException('HTTP ${response.statusCode}');
        }
        var size = 0;
        final limit = name.endsWith('.signature') ? 128 : 9099610;
        await response
            .timeout(const Duration(seconds: 15))
            .map((chunk) {
              size += chunk.length;
              if (size > limit) {
                throw const HttpException('Unexpected image size');
              }
              return chunk;
            })
            .pipe(file.openWrite());
      }
      if (!await _valid(staging)) {
        throw const HttpException('Invalid developer image');
      }
      await directory.create(recursive: true);
      for (final name in _hashes.keys) {
        await File('${staging.path}/$name').rename('${directory.path}/$name');
      }
      return image;
    } finally {
      deadline.cancel();
      client.close(force: true);
      await staging.delete(recursive: true);
    }
  }

  static Future<bool> _valid(Directory directory) async {
    for (final entry in _hashes.entries) {
      final file = File('${directory.path}/${entry.key}');
      if (!await file.exists() ||
          (await sha256.bind(file.openRead()).single).toString() !=
              entry.value) {
        return false;
      }
    }
    return true;
  }
}
