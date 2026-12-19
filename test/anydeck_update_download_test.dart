import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:any_deck/core/update/anydeck_release.dart';
import 'package:any_deck/core/update/update_download.dart';
import 'package:any_deck/core/update/update_download_store.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

/// 使用真实 HTTP 和独立缓存目录，以请求区间和磁盘字节验证续传。
void main() {
  final bytes = utf8.encode('AnyDeck update fixture');
  const saved = 8;
  late Directory root;
  late HttpServer server;
  late UpdateArchive asset;
  late UpdateDownloadStore store;
  late Future<void> Function(HttpResponse) respond;
  late List<String?> ranges;

  Future<void> whole(HttpResponse res) async {
    res.contentLength = bytes.length;
    res.add(bytes);
    await res.close();
  }

  Future<void> segment(HttpResponse res, int start, int end) async {
    res.statusCode = HttpStatus.partialContent;
    res.headers.set(
      HttpHeaders.contentRangeHeader,
      'bytes $start-${end - 1}/${bytes.length}',
    );
    res.contentLength = end - start;
    res.add(bytes.sublist(start, end));
    await res.close();
  }

  Future<void> interrupt() async {
    respond = (res) async {
      res.bufferOutput = false;
      res.add(bytes.sublist(0, saved));
      await res.close();
    };
    await expectLater(
      store.download(asset, (_) {}),
      throwsA(
        isA<UpdateDownloadInterrupted>().having(
          (error) => error.savedBytes,
          'savedBytes',
          saved,
        ),
      ),
    );
    expect(await store.hasPending(asset), isTrue);
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('anydeck-update-test-');
    store = UpdateDownloadStore(root);
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    asset = UpdateArchive(
      Uri.parse('http://127.0.0.1:${server.port}/release.zip'),
      bytes.length,
      sha256.convert(bytes).toString(),
    );
    ranges = [];
    respond = whole;
    server.listen((request) async {
      ranges.add(request.headers.value(HttpHeaders.rangeHeader));
      await respond(request.response);
    });
  });
  tearDown(() async {
    await server.close(force: true);
    await root.delete(recursive: true);
  });

  test('Windows 下载完成保留 EXE 后缀，重用时校验摘要', () async {
    asset = UpdateArchive(
      asset.uri.resolve('AnyDeck-Windows-x64-Setup.exe'),
      bytes.length,
      asset.digest,
    );
    final file = await store.download(asset, (_) {});
    expect(file.uri.pathSegments.last, 'update.exe');
    expect(await store.hasPending(asset), isTrue);
    expect((await store.download(asset, (_) {})).path, file.path);
    expect(ranges, hasLength(1));
    await file.writeAsBytes(bytes.reversed.toList());
    await store.download(asset, (_) {});
    expect(ranges, hasLength(2));
  });

  test('首包超时不报告虚假进度，保留零字节检查点并允许重试', () async {
    final stalled = UpdateDownloadStore(
      root,
      responseTimeout: const Duration(milliseconds: 250),
    );
    final progress = <int>[];
    respond = (_) async {};
    await expectLater(
      stalled.download(asset, progress.add),
      throwsA(
        isA<UpdateDownloadInterrupted>()
            .having((error) => error.timedOut, 'timedOut', isTrue)
            .having((error) => error.savedBytes, 'savedBytes', 0),
      ),
    );
    expect(progress, isEmpty);
    expect(await store.hasPending(asset), isTrue);
    respond = whole;
    expect(
      await (await store.download(asset, progress.add)).readAsBytes(),
      bytes,
    );
    expect(progress.last, 100);
    expect(ranges, [null, null]);
  });

  test('断线重开后只请求剩余字节，校验过的整包可跨启动复用', () async {
    await interrupt();
    respond = (res) => segment(res, saved, bytes.length);
    final progress = <int>[];
    final reopened = UpdateDownloadStore(root);
    final file = await reopened.download(asset, progress.add);
    expect(await file.readAsBytes(), bytes);
    expect(progress.first, saved * 100 ~/ bytes.length);
    expect(progress.last, 100);
    expect((await reopened.download(asset, (_) {})).path, file.path);
    expect(ranges, [null, 'bytes=$saved-']);
    await discardUpdate(file);
    expect(await reopened.hasPending(asset), isFalse);
  });

  test('Range 被忽略时以完整响应覆盖半包', () async {
    await interrupt();
    respond = whole;
    final file = await store.download(asset, (_) {});
    expect(await file.readAsBytes(), bytes);
    expect(ranges, [null, 'bytes=$saved-']);
  });

  for (final status in [416, 206]) {
    test('服务器返回 $status 且区间无效时改为请求整包', () async {
      await interrupt();
      respond = (res) async {
        if (ranges.last == null) return whole(res);
        res.statusCode = status;
        if (status == 206) {
          res.headers.set(HttpHeaders.contentRangeHeader, 'bytes 0-2/3');
          res.add([1, 2, 3]);
        }
        await res.close();
      };
      expect(await (await store.download(asset, (_) {})).readAsBytes(), bytes);
      expect(ranges, [null, 'bytes=$saved-', null]);
    });
  }

  test('服务器分多次返回合法的剩余区间时按顺序拼接', () async {
    await interrupt();
    respond = (res) => ranges.length == 2
        ? segment(res, saved, saved + 2)
        : segment(res, saved + 2, bytes.length);
    expect(await (await store.download(asset, (_) {})).readAsBytes(), bytes);
    expect(ranges, [null, 'bytes=$saved-', 'bytes=${saved + 2}-']);
  });

  test('检查点隔离附件 URL、长度和摘要；等长错误摘要清理半包', () async {
    await interrupt();
    final replaced = UpdateArchive(asset.uri, asset.size, '0' * 64);
    for (final other in [
      replaced,
      UpdateArchive(asset.uri, asset.size + 1, asset.digest),
      UpdateArchive(asset.uri.resolve('next.zip'), asset.size, asset.digest),
    ]) {
      expect(await store.hasPending(other), isFalse);
    }
    respond = whole;
    await expectLater(store.download(replaced, (_) {}), throwsFormatException);
    expect(ranges, [null, null]);
    expect(await store.hasPending(replaced), isFalse);
    expect(await store.hasPending(asset), isTrue);
  });

  test('已验证的缓存被修改后重新下载并再次校验', () async {
    final file = await store.download(asset, (_) {});
    await file.writeAsBytes(bytes.reversed.toList());
    expect(await (await store.download(asset, (_) {})).readAsBytes(), bytes);
    expect(ranges, [null, null]);
  });

  test('同目录并发下载只有一个写入者', () async {
    final started = Completer<void>();
    final finish = Completer<void>();
    respond = (res) async {
      started.complete();
      await finish.future;
      await whole(res);
    };
    final first = store.download(asset, (_) {});
    await started.future;
    try {
      await expectLater(
        UpdateDownloadStore(root).download(asset, (_) {}),
        throwsStateError,
      );
    } finally {
      finish.complete();
    }
    expect(await (await first).readAsBytes(), bytes);
    expect(ranges, [null]);
  });
}
