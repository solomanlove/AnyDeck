import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';

import '../update/update_http_client.dart';
import 'platform_tools_package.dart';

/// 并行测速、串行下载。调用方提供本轮安装的独立临时目录。
class PlatformToolsDownload {
  const PlatformToolsDownload({
    this.probeTimeout = const Duration(seconds: 3),
    this.connectTimeout = const Duration(seconds: 5),
    this.idleTimeout = const Duration(seconds: 10),
  });

  final Duration probeTimeout;
  final Duration connectTimeout;
  final Duration idleTimeout;
  static const _sampleSize = 64 * 1024;

  Future<File> download(
    Directory staging,
    PlatformToolsPackage package,
    void Function(PlatformToolsProgress) report,
  ) async {
    final proxy = await loadUpdateProxy(package.sources.values.first);
    final file = File('${staging.path}/platform-tools.zip');
    final failures = <String>[];
    final samples = <PlatformToolsSource, int>{};
    final clients = <HttpClient>[];
    try {
      // 首个有效样本到达即可下载，其余结果按到达顺序排队。
      final probes = Stream.fromFutures(
        package.sources.entries.map((entry) async {
          final client = HttpClient()
            ..findProxy = proxy
            ..connectionTimeout = probeTimeout
            ..autoUncompress = false;
          clients.add(client);
          final watch = Stopwatch()..start();
          try {
            if (await _sample(
              client,
              entry.value,
              package.size,
            ).timeout(probeTimeout)) {
              samples[entry.key] = _rate(
                _sampleSize,
                watch.elapsedMicroseconds,
              );
            }
          } on Exception {
            // 网络或代理可能只拒绝 Range，最后仍可尝试一次整包。
          } finally {
            client.close(force: true);
          }
          return entry.key;
        }),
      );

      Stream<PlatformToolsSource> ranked() async* {
        final fallback = <PlatformToolsSource>[];
        await for (final source in probes) {
          if (samples.containsKey(source)) {
            yield source;
          } else {
            fallback.add(source);
          }
        }
        yield* Stream.fromIterable(fallback);
      }

      await for (final source in ranked()) {
        samples.remove(source);
        try {
          await _receive(
            file,
            package,
            source,
            proxy,
            report,
            (speed) => samples.values.any((other) => other > speed),
          );
          // 校验落盘内容，在后台 Isolate 流式读取，避免阻塞界面或整包进内存。
          if (await _digest(file.path) != package.sha256) {
            throw const FormatException('SHA-256');
          }
          return file;
        } on FileSystemException {
          rethrow;
        } on HttpException catch (error) {
          failures.add('${source.name}: ${error.message}');
        } on IOException catch (error) {
          failures.add('${source.name}: ${error.runtimeType}');
        } on TimeoutException {
          failures.add('${source.name}: timeout');
        } on FormatException catch (error) {
          failures.add('${source.name}: ${error.message}');
        }
        if (await file.exists()) await file.delete();
      }
      throw HttpException(failures.join(', '));
    } finally {
      for (final client in clients) {
        client.close(force: true);
      }
    }
  }

  /// 限制探测的读取量，排除错误区间、登录页和截断响应。
  Future<bool> _sample(HttpClient client, Uri uri, int size) async {
    final request = await client.getUrl(uri);
    request.followRedirects = false;
    request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-${_sampleSize - 1}');
    final response = await request.close();
    if (response.statusCode == HttpStatus.partialContent) {
      if (response.headers.value(HttpHeaders.contentRangeHeader) !=
          'bytes 0-${_sampleSize - 1}/$size') {
        return false;
      }
    } else if (response.statusCode != HttpStatus.ok) {
      return false;
    }
    var received = 0;
    const signature = [0x50, 0x4b, 0x03, 0x04];
    await for (final chunk in response) {
      for (
        var i = 0;
        i < chunk.length && received + i < signature.length;
        i++
      ) {
        if (chunk[i] != signature[received + i]) return false;
      }
      received += chunk.length;
      if (received >= _sampleSize) return true;
    }
    return false;
  }

  Future<void> _receive(
    File file,
    PlatformToolsPackage package,
    PlatformToolsSource source,
    String Function(Uri) proxy,
    void Function(PlatformToolsProgress) report,
    bool Function(int) hasFasterSource,
  ) async {
    final client = HttpClient()
      ..findProxy = proxy
      ..connectionTimeout = connectTimeout
      ..autoUncompress = false;
    final size = package.size;
    var received = 0;
    void emit(int speed) =>
        report(PlatformToolsProgress(source, received, size, speed));
    Timer? timer;
    try {
      emit(0);
      final request = await client
          .getUrl(package.sources[source]!)
          .timeout(connectTimeout);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      final response = await request.close().timeout(idleTimeout);
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('HTTP ${response.statusCode}');
      }
      if (response.contentLength >= 0 && response.contentLength != size) {
        throw const FormatException('Content-Length');
      }

      final writer = await file.open(mode: FileMode.write);
      try {
        // 每 250 毫秒基于实际落盘字节更新速度，停顿期间显示零，切源重置采样。
        final watch = Stopwatch()..start();
        var lastTime = 0;
        var lastBytes = 0;
        var slowSince = 0;
        timer = Timer.periodic(const Duration(milliseconds: 250), (_) {
          final now = watch.elapsedMicroseconds;
          final speed = _rate(received - lastBytes, now - lastTime);
          lastTime = now;
          lastBytes = received;
          emit(speed);
          if (speed >= 100 * 1024) slowSince = now;
          if (now - slowSince >= 5000000 &&
              received < size &&
              hasFasterSource(speed)) {
            client.close(force: true);
          }
        });
        await for (final chunk in response.timeout(idleTimeout)) {
          if (received + chunk.length > size) {
            throw const FormatException('size');
          }
          await writer.writeFrom(chunk);
          received += chunk.length;
          // 小包可能在首次定时刷新前完成，尽早给出首个有效速度样本。
          final elapsed = watch.elapsedMicroseconds;
          if (lastTime == 0 && elapsed >= 50000 && received < size) {
            emit(_rate(received, elapsed));
            lastTime = elapsed;
            lastBytes = received;
          }
        }
        if (received != size) throw const FormatException('EOF');
        emit(0);
      } finally {
        timer?.cancel();
        await writer.close();
      }
    } finally {
      client.close(force: true);
    }
  }
}

int _rate(int bytes, int micros) => micros > 0 ? bytes * 1000000 ~/ micros : 0;

Future<String> _digest(String path) => Isolate.run(
  () async => (await sha256.bind(File(path).openRead()).single).toString(),
);
