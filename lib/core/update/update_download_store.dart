import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';

import 'anydeck_release.dart';
import 'update_http_client.dart';

/// 传输中断后已落盘且可复用的字节数。
class UpdateDownloadInterrupted implements Exception {
  const UpdateDownloadInterrupted(this.savedBytes, {this.timedOut = false});
  final int savedBytes;
  final bool timedOut;
}

/// 将续传检查点保存在应用私有目录。文件长度就是已提交的字节偏移，
/// URL、大小或发布摘要改变时使用新的目录，避免拼接不同版本或架构。
class UpdateDownloadStore {
  const UpdateDownloadStore(
    this.root, {
    this.responseTimeout = const Duration(seconds: 30),
  });
  final Directory root;
  final Duration responseTimeout;
  static final _active = <String>{};

  Directory _directory(UpdateArchive asset) {
    final key = sha256.convert(
      utf8.encode(jsonEncode([asset.uri.toString(), asset.size, asset.digest])),
    );
    return Directory('${root.path}/$key');
  }

  Future<bool> hasPending(UpdateArchive asset) async {
    final dir = _directory(asset);
    return await File('${dir.path}/update.part').exists() ||
        await File('${dir.path}/${asset.cacheName}').exists();
  }

  Future<File> download(
    UpdateArchive asset,
    void Function(int) progress,
  ) async {
    await root.create(recursive: true);
    final path = await root.resolveSymbolicLinks();
    // Darwin 文件锁按进程持有；同时防止本 Isolate 与其他 App 进程写同一检查点。
    if (!_active.add(path)) throw StateError('Update download in progress');
    RandomAccessFile? lock;
    try {
      lock = await File('$path/.lock').open(mode: FileMode.append);
      await lock.lock(FileLock.exclusive);
      final dir = _directory(asset);
      await dir.create(recursive: true);
      await _pruneOldDownloads(dir);
      return await _downloadLocked(asset, dir, progress);
    } finally {
      try {
        await lock?.close();
      } finally {
        _active.remove(path);
      }
    }
  }

  // 保留当前检查点，清理超过一周未使用的其他版本，避免多轮中断累积大文件。
  Future<void> _pruneOldDownloads(Directory current) async {
    final cutoff = DateTime.now().subtract(const Duration(days: 7));
    await for (final entry in root.list(followLinks: false)) {
      if (entry is! Directory ||
          entry.path == current.path ||
          !RegExp(
            r'^[0-9a-f]{64}$',
          ).hasMatch(entry.uri.pathSegments.where((s) => s.isNotEmpty).last)) {
        continue;
      }
      try {
        if ((await entry.stat()).modified.isBefore(cutoff)) {
          for (final name in ['update.part', 'update.zip', 'update.exe']) {
            final file = File('${entry.path}/$name');
            if (await file.exists()) await file.delete();
          }
          await entry.delete();
        }
      } on FileSystemException {
        // 清理旧包失败不阻断当前更新。
      }
    }
  }

  Future<File> _downloadLocked(
    UpdateArchive asset,
    Directory dir,
    void Function(int) progress,
  ) async {
    final ready = File('${dir.path}/${asset.cacheName}');
    if (await ready.exists()) {
      if (await ready.length() == asset.size &&
          await _hashFile(ready.path) == asset.digest) {
        progress(100);
        return ready;
      }
      await ready.delete();
    }
    final part = await File('${dir.path}/update.part').create();
    var offset = await part.length();
    if (offset > asset.size) {
      await part.writeAsBytes([]);
      offset = 0;
    }
    var percent = -1;
    void report(int bytes) {
      final next = bytes * 100 ~/ asset.size;
      if (percent != next) progress(percent = next);
    }

    // 新下载在首批字节落盘前保持连接状态，续传则立即恢复已保存的进度。
    if (offset > 0) report(offset);
    try {
      // 同一轮的分段请求共用代理快照，已下完整的缓存不需要启动探测。
      late final proxy = loadUpdateProxy(asset.uri);
      while (offset < asset.size) {
        // Range 被拒绝或区间不匹配时，下一轮请求整包。响应有效后才覆盖旧数据。
        offset = await _receive(asset, part, offset, report, await proxy) ?? 0;
      }
    } catch (error) {
      if (error is SocketException ||
          error is HttpException ||
          error is TlsException ||
          error is TimeoutException) {
        throw UpdateDownloadInterrupted(
          await part.length(),
          timedOut: isUpdateTimeout(error),
        );
      }
      rethrow;
    }
    if (await _hashFile(part.path) != asset.digest) {
      await part.delete();
      throw const FormatException('SHA-256');
    }
    return part.rename(ready.path);
  }

  /// 返回这段响应落盘后的绝对偏移。只有发过 Range 的请求可返回 null 请求回退。
  Future<int?> _receive(
    UpdateArchive asset,
    File part,
    int offset,
    void Function(int) report,
    String Function(Uri) proxy,
  ) async {
    final client = HttpClient()
      ..findProxy = proxy
      ..connectionTimeout = const Duration(seconds: 15)
      ..autoUncompress = false;
    try {
      final request = await client
          .getUrl(asset.uri)
          .timeout(const Duration(seconds: 30));
      request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      if (offset > 0) {
        request.headers.set(HttpHeaders.rangeHeader, 'bytes=$offset-');
      }
      final response = await request.close().timeout(responseTimeout);
      var start = offset;
      var end = asset.size;
      if (response.statusCode == HttpStatus.partialContent) {
        final range = RegExp(r'^bytes (\d+)-(\d+)/(\d+)$').firstMatch(
          response.headers.value(HttpHeaders.contentRangeHeader) ?? '',
        );
        final last = int.tryParse(range?[2] ?? '');
        if (range == null ||
            int.tryParse(range[1]!) != offset ||
            last == null ||
            last < offset ||
            last >= asset.size ||
            int.tryParse(range[3]!) != asset.size) {
          if (offset > 0) return null;
          throw const FormatException('Content-Range');
        }
        end = last + 1;
      } else if (response.statusCode == HttpStatus.ok) {
        start = 0;
      } else if (response.statusCode ==
              HttpStatus.requestedRangeNotSatisfiable &&
          offset > 0) {
        return null;
      } else {
        throw HttpException('HTTP ${response.statusCode}');
      }
      final encoding = response.headers.value(
        HttpHeaders.contentEncodingHeader,
      );
      if ((encoding != null && encoding.toLowerCase() != 'identity') ||
          (response.contentLength >= 0 &&
              response.contentLength != end - start)) {
        throw const FormatException('Update response length or encoding');
      }

      final writer = await part.open(
        mode: start == 0 ? FileMode.write : FileMode.append,
      );
      try {
        var received = start;
        await for (final chunk in response.timeout(
          const Duration(seconds: 45),
        )) {
          if (chunk.isEmpty) continue;
          if (received + chunk.length > end) {
            throw const FormatException('Update response exceeds range');
          }
          await writer.writeFrom(chunk);
          received += chunk.length;
          report(received);
        }
        if (received != end) {
          throw const HttpException('Incomplete update response');
        }
        return received;
      } finally {
        await writer.close();
      }
    } finally {
      client.close(force: true);
    }
  }
}

// 仅向后台 Isolate 传递文件路径，不捕获 UI 监听器或网络连接。
Future<String> _hashFile(String path) => Isolate.run(
  () async => (await sha256.bind(File(path).openRead()).single).toString(),
);
