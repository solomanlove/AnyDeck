import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';

import 'anydeck_release.dart';

/// 每次下载独占一个临时目录，流式落盘，在独立 Isolate 校验实际文件。
Future<File> downloadUpdate(
  UpdateArchive asset,
  void Function(int) progress,
) async {
  final dir = await Directory.systemTemp.createTemp('anydeck-update-');
  final file = File('${dir.path}/update.zip');
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final request = await client
        .getUrl(asset.uri)
        .timeout(const Duration(seconds: 30));
    // 首次 CDN 重定向与握手可能较慢，收到首包后按流量空闲时间计时。
    final response = await request.close().timeout(const Duration(seconds: 90));
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('HTTP ${response.statusCode}');
    }
    var received = 0;
    var percent = -1;
    final sink = file.openWrite();
    try {
      await sink.addStream(
        response.timeout(const Duration(seconds: 45)).map((chunk) {
          received += chunk.length;
          if (received > asset.size) throw const FormatException('size');
          final next = received * 100 ~/ asset.size;
          if (next != percent) progress(percent = next);
          return chunk;
        }),
      );
    } finally {
      await sink.close();
    }
    if (received != asset.size) throw const FormatException('size');
    final hash = await _hashFile(file.path);
    if (hash != asset.digest) throw const FormatException('SHA-256');
    return file;
  } catch (_) {
    await dir.delete(recursive: true);
    rethrow;
  } finally {
    client.close(force: true);
  }
}

// 单独的调用作用域只向校验 Isolate 传递路径，避免捕获进度监听器或 HttpClient。
Future<String> _hashFile(String path) => Isolate.run(
  () async => (await sha256.bind(File(path).openRead()).single).toString(),
);

/// 只回收本次下载文件及空目录，不递归删除外部内容。
Future<void> discardUpdate(File archive) async {
  if (await archive.exists()) await archive.delete();
  if (await archive.parent.exists()) await archive.parent.delete();
}
