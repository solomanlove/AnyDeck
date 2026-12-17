import 'dart:convert';
import 'dart:io';

import 'package:any_deck/app/window/mirror/debug_mirror_window_startup.dart';
import 'package:flutter_test/flutter_test.dart';

/// 使用本机临时 HTTP 服务模拟 Flutter VM Service，核对实际发出的 RPC。
void main() {
  late HttpServer server;
  late Uri service;
  late List<Uri> calls;
  late List<Map<String, Object?>> views;
  late String pauseKind;

  Map<String, Object?> view(int number, [String? name]) => {
    'isolate': {
      'id': 'isolates/$number',
      'number': number,
      'name': name ?? 'main.dart\$main-$number',
    },
  };

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    service = Uri.parse('http://127.0.0.1:${server.port}/local/');
    calls = [];
    views = [
      view(1),
      view(2, 'console_window_2'),
      view(3),
      {'isolate': null},
    ];
    pauseKind = 'Resume';
    server.listen((request) async {
      calls.add(request.uri);
      final response = request.response;
      response.headers.contentType = ContentType.json;
      response.write(
        jsonEncode({
          'result': request.uri.path.endsWith('_flutter.listViews')
              ? {'views': views}
              : {'kind': pauseKind},
        }),
      );
      await response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
  });

  Future<void> check() =>
      DebugMirrorWindowStartup.checkPauseState(service, 'isolates/1', 'target');

  test('只查询尚未进入 Dart 的子窗口，保留本地服务路径并跳过主窗口', () async {
    await check();
    expect(calls.map((uri) => uri.path), [
      '/local/_flutter.listViews',
      '/local/getIsolatePauseEvent',
    ]);
    expect(calls.last.queryParameters, {'isolateId': 'isolates/3'});
  });

  test('窗口已命名时无需查询其他未就绪的视图', () async {
    views.add(view(4, 'mirror_window_target'));
    await check();
    expect(calls.single.path, '/local/_flutter.listViews');
  });

  test('DLNA 窗口已进入 Dart 时不再查询其他视图', () async {
    views.add(view(4, 'dlna_player_window_target'));
    await check();
    expect(calls.single.path, '/local/_flutter.listViews');
  });

  for (final kind in ['PauseStart', 'PauseBreakpoint']) {
    test('批量投屏遇到 $kind 只读暂停状态，保留调试器控制权', () async {
      pauseKind = kind;
      views.add(view(4));
      await check();
      expect(calls.skip(1).map((uri) => uri.path), [
        '/local/getIsolatePauseEvent',
        '/local/getIsolatePauseEvent',
      ]);
      expect(calls.skip(1).map((uri) => uri.queryParameters['isolateId']), [
        'isolates/3',
        'isolates/4',
      ]);
    });
  }

  test('拒绝非本机 VM Service 地址', () async {
    service = service.replace(host: '192.0.2.1');
    await check();
    expect(calls, isEmpty);
  });
}
