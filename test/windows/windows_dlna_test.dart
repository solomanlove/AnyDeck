// 通过回环 SOAP 驱动 Windows 分支，模拟独立视频窗口，不解码网络媒体。
import 'dart:convert';
import 'dart:io';

import 'package:any_deck/core/dlna/dlna_fallback_player.dart';
import 'package:any_deck/core/dlna/dlna_protocol.dart';
import 'package:any_deck/core/dlna/dlna_renderer_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _Window extends DlnaFallbackPlayer {
  _Window() : super(onStopped: () {}, onFailed: (_) {});

  final commands = <String>[];
  @override
  bool isActive = false;

  @override
  Future<bool> open(
    String url, {
    required String title,
    required String loadingText,
    required double volume,
    required bool muted,
    bool alwaysOnTop = false,
  }) async {
    commands.add('open $url $volume $muted');
    return isActive = true;
  }

  @override
  Future<T?> invoke<T>(String method, [Object? arguments]) async {
    commands.add(method);
    return null;
  }

  @override
  Future<void> prepare() async {
    isActive = false;
  }

  @override
  Future<void> stop() async {
    isActive = false;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Windows 普通 MP4 与控制命令不依赖 macOS AVPlayer 通道', () async {
    final previous = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = previous);
    const channel = MethodChannel('any_deck/dlna_player');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final native = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      native.add(call.method);
      return null;
    });
    final player = _Window();
    final service = DlnaRendererService.forTest(
      nativePlayer: false,
      fallback: player,
    );
    final client = HttpClient();
    addTearDown(() async {
      client.close(force: true);
      await service.stop();
      messenger.setMockMethodCallHandler(channel, null);
    });
    await service.start();
    await service.setLoadingText('加载中');
    Future<String> call(String action, [String body = '']) async {
      final rendering = action.endsWith('Volume') || action.endsWith('Mute');
      final endpoint = rendering ? 'rendering' : 'avtransport';
      final type = rendering
          ? DlnaProtocol.renderingType
          : DlnaProtocol.transportType;
      final request = await client.postUrl(
        Uri.parse('http://127.0.0.1:${service.httpPort}/$endpoint/control'),
      );
      request.headers.set('SOAPACTION', '"$type#$action"');
      request.add(utf8.encode('<u:$action xmlns:u="$type">$body</u:$action>'));
      final response = await request.close();
      expect(response.statusCode, 200);
      return utf8.decoder.bind(response).join();
    }

    await call('SetVolume', '<DesiredVolume>35</DesiredVolume>');
    await call('SetMute', '<DesiredMute>1</DesiredMute>');
    expect(await call('GetVolume'), contains('<CurrentVolume>35'));
    expect(await call('GetMute'), contains('<CurrentMute>1'));
    await call(
      'SetAVTransportURI',
      '<CurrentURI>http://127.0.0.1/test.mp4</CurrentURI>',
    );
    await call('Play');
    await call('Pause');
    await call('Play');
    await call('Seek', '<Target>00:00:10</Target>');
    await call('Stop');
    expect(
      player.commands,
      containsAllInOrder([
        'open http://127.0.0.1/test.mp4 0.35 true',
        'dlnaPause',
        'dlnaPlay',
        'dlnaSeek',
      ]),
    );
    expect(service.playbackError, isNull);
    expect(native, isEmpty);
  });
}
