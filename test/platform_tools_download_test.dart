import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:any_deck/core/adb/platform_tools_download.dart';
import 'package:any_deck/core/adb/platform_tools_package.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

/// 使用本机 HTTP 服务控制首段返回顺序和整包内容，避免依赖外部网络。
void main() {
  const sources = PlatformToolsSource.values;
  const sample = 65536;
  final bytes = Uint8List(sample * 2)..setAll(0, [80, 75, 3, 4]);
  final corrupt = Uint8List.fromList(bytes)..last = 1;
  late Directory staging;
  late HttpServer server;
  late PlatformToolsPackage package;
  late List<PlatformToolsSource> probes;
  late List<PlatformToolsSource> downloads;
  late List<PlatformToolsProgress> reports;
  late Future<void> Function(PlatformToolsSource, HttpResponse) probe;
  late Future<void> Function(PlatformToolsSource, HttpResponse) full;

  Future<void> segment(HttpResponse response) async {
    response.statusCode = HttpStatus.partialContent;
    response.headers.set('Content-Range', 'bytes 0-65535/${bytes.length}');
    response.add(bytes.sublist(0, sample));
    await response.close();
  }

  Future<File> download({Duration idle = const Duration(seconds: 2)}) =>
      PlatformToolsDownload(
        probeTimeout: const Duration(seconds: 2),
        idleTimeout: idle,
      ).download(staging, package, reports.add);

  setUp(() async {
    staging = await Directory.systemTemp.createTemp('anydeck-adb-test-');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    probes = [];
    downloads = [];
    reports = [];
    package = PlatformToolsPackage(
      sources: {
        for (final source in sources)
          source: Uri.parse('http://127.0.0.1:${server.port}/${source.name}'),
      },
      size: bytes.length,
      sha256: sha256.convert(bytes).toString(),
    );
    probe = (_, response) => segment(response);
    full = (_, response) async {
      response.add(bytes);
      await response.close();
    };
    server.listen((request) async {
      final source = sources.byName(request.uri.pathSegments.single);
      final range = request.headers.value(HttpHeaders.rangeHeader);
      if (range != null) {
        expect(range, 'bytes=0-65535');
        probes.add(source);
        await probe(source, request.response);
      } else {
        downloads.add(source);
        await full(source, request.response);
      }
    });
  });
  tearDown(() async {
    await server.close(force: true);
    await staging.delete(recursive: true);
  });

  test('三平台均使用同版本三条 HTTPS 直链和完整摘要', () {
    for (final (os, suffix) in [
      ('macos', 'darwin'),
      ('windows', 'win'),
      ('linux', 'linux'),
    ]) {
      final asset = PlatformToolsPackage.forSystem(os);
      expect(asset.sources.keys, unorderedEquals(sources));
      expect(asset.sources.values.map((e) => e.host).toSet().length, 3);
      for (final uri in asset.sources.values) {
        expect(uri.scheme, 'https');
        expect(uri.pathSegments.last, 'platform-tools_r37.0.3-$suffix.zip');
      }
      expect(asset.sha256, matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(asset.size, greaterThan(sample));
    }
  });

  test('三个请求并行，首个完成有效采样的源立即下载，无需等待挂起的源', () async {
    final allProbing = Completer<void>();
    probe = (source, response) async {
      if (probes.length == sources.length) allProbing.complete();
      await allProbing.future;
      if (source == PlatformToolsSource.tencent) await segment(response);
    };
    final file = await download();
    expect(probes, unorderedEquals(sources));
    expect(downloads, [PlatformToolsSource.tencent]);
    expect(await file.readAsBytes(), bytes);
    expect(reports.first.source, PlatformToolsSource.tencent);
    expect(reports.last.verifying, isTrue);
  });

  test('排除伪装成成功响应的网页以及错误区间，接受忽略 Range 的有效源', () async {
    probe = (source, response) async {
      switch (source) {
        case PlatformToolsSource.googleChina:
          response.add(Uint8List(sample));
        case PlatformToolsSource.tencent:
          response.statusCode = 206;
          response.headers.set(
            'Content-Range',
            'bytes 1-65536/${bytes.length}',
          );
          response.add(bytes.sublist(0, sample));
        case PlatformToolsSource.googleGlobal:
          await Future<void>.delayed(const Duration(milliseconds: 60));
          response.add(bytes);
      }
      await response.close();
    };
    await download();
    expect(downloads, [PlatformToolsSource.googleGlobal]);
  });

  test('首源 HTTP 失败、次源同长度内容遭篡改，第三源独立重下并校验', () async {
    full = (_, response) async {
      if (downloads.length == 1) {
        response.statusCode = 503;
      } else {
        response.add(downloads.length == 2 ? corrupt : bytes);
      }
      await response.close();
    };
    final file = await download();
    expect(downloads, unorderedEquals(sources));
    expect(await file.readAsBytes(), bytes);
    expect(
      reports.where((p) => p.received == 0).map((p) => p.source),
      downloads,
    );
  });

  test('传输空闲超时、整包截断后均可切源，速度和字节数按源重置', () async {
    full = (_, response) async {
      if (downloads.length == 1) {
        response.bufferOutput = false;
        response.add(bytes.sublist(0, sample));
        await response.flush();
        return;
      }
      response.add(downloads.length == 2 ? bytes.sublist(0, 100) : bytes);
      await response.close();
    };
    final file = await download(idle: const Duration(milliseconds: 650));
    expect(downloads, unorderedEquals(sources));
    expect(
      reports.any((p) => p.received == sample && p.bytesPerSecond > 0),
      isTrue,
    );
    for (final source in downloads) {
      final start = reports.firstWhere((p) => p.source == source);
      expect(start.received, 0);
      expect(start.bytesPerSecond, 0);
    }
    expect(await file.readAsBytes(), bytes);
  });

  test('所有源拒绝 Range 时仍尝试整包，全部校验失败不留下安装包', () async {
    probe = (_, response) async {
      response.statusCode = 416;
      await response.close();
    };
    full = (_, response) async {
      response.add(corrupt);
      await response.close();
    };
    await expectLater(
      download(),
      throwsA(
        isA<HttpException>().having(
          (e) => e.message,
          '校验错误',
          contains('SHA-256'),
        ),
      ),
    );
    expect(downloads, unorderedEquals(sources));
    expect(await staging.list().isEmpty, isTrue);
  });

  test('持续低速且存在更快的备用源时主动切换，不等待空闲超时', () async {
    full = (_, response) async {
      if (downloads.length == 1) {
        response.bufferOutput = false;
        response.add(bytes.sublist(0, 100));
        await response.flush();
        return;
      }
      response.add(bytes);
      await response.close();
    };
    final file = await download(idle: const Duration(seconds: 20))
        .timeout(const Duration(seconds: 12));
    expect(downloads.length, 2);
    expect(await file.readAsBytes(), bytes);
  });
}
