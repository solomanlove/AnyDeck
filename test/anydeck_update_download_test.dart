import 'dart:convert';
import 'dart:io';

import 'package:any_deck/core/update/anydeck_release.dart';
import 'package:any_deck/core/update/update_download.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

/// 本地 HTTP 提供真实字节流，以磁盘内容而非进度回调判断是否校验成功。
void main() {
  final bytes = utf8.encode('AnyDeck update fixture');
  late HttpServer server;
  late Uri uri;
  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    uri = Uri.parse('http://127.0.0.1:${server.port}/release.zip');
    server.listen((request) async {
      request.response.add(bytes);
      await request.response.close();
    });
  });
  tearDown(() => server.close(force: true));

  test('下载实际字节并与 Release SHA-256 比对', () async {
    final progress = <int>[];
    final file = await downloadUpdate(
      UpdateArchive(uri, bytes.length, sha256.convert(bytes).toString()),
      progress.add,
    );
    addTearDown(() => file.parent.delete(recursive: true));
    expect(await file.readAsBytes(), bytes);
    expect(progress.last, 100);
  });

  test('等长但摘要不同的下载被拒绝', () async {
    await expectLater(
      downloadUpdate(UpdateArchive(uri, bytes.length, '0' * 64), (_) {}),
      throwsFormatException,
    );
  });

  test('服务器提前结束不能视为成功', () async {
    await expectLater(
      downloadUpdate(
        UpdateArchive(uri, bytes.length + 1, sha256.convert(bytes).toString()),
        (_) {},
      ),
      throwsFormatException,
    );
  });
}
