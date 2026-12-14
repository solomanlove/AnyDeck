import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Locale;

import 'package:any_deck/core/dlna/dlna_fallback_player.dart';
import 'package:any_deck/core/dlna/dlna_player_bridge.dart';
import 'package:any_deck/core/dlna/dlna_protocol.dart';
import 'package:any_deck/core/dlna/dlna_renderer_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

/// 使用真实 SOAP 和订阅连接，模拟主引擎收到的 AppKit 标题栏操作。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = DlnaPlayerBridge.channel;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late DlnaRendererService service;
  late HttpClient client;
  late _Fallback fallback;
  late Map controls;
  late Map labels;
  late List<MethodCall> calls;
  late bool muted;
  Completer<void>? pauseGate;

  setUp(() async {
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = overrides);
    controls = {};
    labels = {};
    calls = [];
    muted = false;
    pauseGate = null;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'setPlaybackControls':
          controls = call.arguments as Map;
        case 'setPinLabels':
          labels = call.arguments as Map;
        case 'getVolume':
          return 0.35;
        case 'setMute':
          muted = call.arguments as bool;
        case 'getMute':
          return muted;
        case 'pause':
          await pauseGate?.future;
      }
      return null;
    });
    fallback = _Fallback();
    service = DlnaRendererService.forTest(fallback: fallback);
    client = HttpClient();
    await service.start();
  });

  tearDown(() async {
    client.close(force: true);
    await service.stop();
    messenger.setMockMethodCallHandler(channel, null);
  });

  Uri endpoint(String path) => Uri.http('127.0.0.1:${service.httpPort}', path);

  Future<String> soap(String action, [String body = '']) async {
    final rendering = action.endsWith('Mute') || action.endsWith('Volume');
    final type = rendering
        ? DlnaProtocol.renderingType
        : DlnaProtocol.transportType;
    final path = rendering ? 'rendering' : 'avtransport';
    final request = await client.postUrl(endpoint('/$path/control'));
    request.headers.set('SOAPACTION', '"$type#$action"');
    request.write(
      '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/">'
      '<s:Body><u:$action xmlns:u="$type">$body</u:$action></s:Body></s:Envelope>',
    );
    final response = await request.close();
    expect(response.statusCode, HttpStatus.ok, reason: action);
    return utf8.decoder.bind(response).join();
  }

  Future<void> play(String file) async {
    await soap(
      'SetAVTransportURI',
      '<CurrentURI>http://127.0.0.1/$file</CurrentURI>',
    );
    await soap('Play');
  }

  Future<void> tap(String action, {Map? snapshot}) async {
    final state = snapshot ?? controls;
    await messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        MethodCall('playbackAction', {
          'action': action,
          'generation': state['generation'],
          'fallback': state['fallback'],
        }),
      ),
      (_) {},
    );
  }

  test('标题栏与手机交替暂停和继续，不重复打开媒体，忽略过期和未知操作', () async {
    await play('first.mp4');
    final first = controls;
    expect(first['enabled'], isTrue);
    expect(first['fallback'], isFalse);
    await tap('pause');
    expect(await soap('GetTransportInfo'), contains('PAUSED_PLAYBACK'));
    expect(controls['paused'], isTrue);
    await soap('Play');
    expect(controls['paused'], isFalse);
    await soap('Pause');
    await tap('play');
    await tap('play');
    expect(await soap('GetTransportInfo'), contains('PLAYING'));
    expect(calls.where((c) => c.method == 'playUrl'), hasLength(1));
    expect(calls.where((c) => c.method == 'play'), hasLength(2));

    await play('second.mp4');
    await tap('pause', snapshot: first);
    await tap('pause', snapshot: {...controls, 'fallback': true});
    await tap('stop');
    expect(await soap('GetTransportInfo'), contains('PLAYING'));
    await soap('Stop');
    expect(controls['enabled'], isFalse);
    await tap('play');
    expect(await soap('GetTransportInfo'), contains('STOPPED'));
  });

  test('标题栏静音发送 RenderingControl 事件，手机取消静音后保留播放音量', () async {
    await play('movie.mp4');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final events = StreamController<String>();
    addTearDown(events.close);
    server.listen((request) async {
      final event = XmlDocument.parse(await utf8.decoder.bind(request).join());
      events.add(event.findAllElements('LastChange').single.innerText);
      await request.response.close();
    });
    final subscription = StreamIterator(events.stream);
    addTearDown(subscription.cancel);
    final request = await client.openUrl(
      'SUBSCRIBE',
      endpoint('/rendering/event'),
    );
    request.headers.set('CALLBACK', '<http://127.0.0.1:${server.port}/event>');
    request.headers.set('NT', 'upnp:event');
    final response = await request.close();
    expect(response.statusCode, HttpStatus.ok);
    await response.drain<void>();

    Future<void> expectEvent(int value) async {
      expect(
        await subscription.moveNext().timeout(const Duration(seconds: 3)),
        isTrue,
      );
      expect(
        subscription.current,
        contains('<Mute channel="Master" val="$value"/>'),
      );
      expect(
        subscription.current,
        contains('<Volume channel="Master" val="35"/>'),
      );
    }

    await expectEvent(0);
    await tap('mute');
    await expectEvent(1);
    expect(await soap('GetMute'), contains('<CurrentMute>1</CurrentMute>'));
    await soap('SetMute', '<DesiredMute>0</DesiredMute>');
    await expectEvent(0);
    expect(controls['muted'], isFalse);
    expect(calls.any((c) => c.method == 'setVolume'), isFalse);
  });

  test('libmpv 首帧前禁用标题栏，接收手机暂停和静音后沿用最新状态', () async {
    await play('live.flv');
    await fallback.entered.future;
    expect(controls['enabled'], isFalse);
    await tap('mute');
    expect(muted, isFalse);
    await soap('Pause');
    await soap('SetMute', '<DesiredMute>1</DesiredMute>');
    fallback.ready.complete();
    await fallback.paused.future;
    await Future<void>.delayed(Duration.zero);
    expect(controls['enabled'], isTrue);
    expect(controls['fallback'], isTrue);
    expect(controls['paused'], isTrue);
    expect(controls['muted'], isTrue);
    expect(fallback.muted, isTrue);
    await tap('play');
    await tap('unmute');
    expect(
      fallback.commands,
      containsAllInOrder([
        'dlnaSetMute',
        'dlnaPause',
        'dlnaPlay',
        'dlnaSetMute',
      ]),
    );
    expect(await soap('GetMute'), contains('<CurrentMute>0</CurrentMute>'));
    expect(await soap('GetTransportInfo'), contains('PLAYING'));
    expect(muted, isFalse);
  });

  test('libmpv 等待首帧时切换至 AVPlayer，新媒体立即可控', () async {
    await play('live.flv');
    await fallback.entered.future;
    await play('next.mp4');
    expect(controls['enabled'], isTrue);
    await tap('pause');
    expect(calls.any((c) => c.method == 'pause'), isTrue);
    fallback.ready.complete();
    await Future<void>.delayed(Duration.zero);
    expect(controls['fallback'], isFalse);
    expect(controls['paused'], isTrue);
    await tap('play');
    expect(await soap('GetTransportInfo'), contains('PLAYING'));
  });

  test('暂停等待期间切源，迟到的暂停回调和排队操作均不影响新媒体', () async {
    await play('first.mp4');
    pauseGate = Completer<void>();
    final pause = tap('pause');
    await Future<void>.delayed(Duration.zero);
    expect(calls.last.method, 'pause');
    final mute = tap('mute');
    await soap(
      'SetAVTransportURI',
      '<CurrentURI>http://127.0.0.1/next.mp4</CurrentURI>',
    );
    pauseGate!.complete();
    await Future.wait([pause, mute]);
    expect(muted, isFalse);
    expect(await soap('GetTransportInfo'), contains('STOPPED'));
    await soap('Play');
    expect(controls['paused'], isFalse);
    expect(calls.where((c) => c.method == 'playUrl'), hasLength(2));
  });

  test('播放期间切换中英文，四个操作提示和图钉同步更新', () async {
    await play('first.mp4');
    await service.setWindowLanguage(const Locale('zh'));
    expect(labels['pause'], '暂停播放（空格键）');
    expect(labels['play'], '继续播放（空格键）');
    expect(labels['mute'], '静音（M）');
    expect(labels['unmute'], '取消静音（M）');
    await service.setWindowLanguage(const Locale('en'));
    expect(labels['pause'], 'Pause (Space)');
    expect(labels['play'], 'Resume (Space)');
    expect(labels['mute'], 'Mute (M)');
    expect(labels['unmute'], 'Unmute (M)');
    expect(labels['pin'], 'Pin window');
    expect(controls['enabled'], isTrue);
  }, skip: !Platform.isMacOS);
}

/// 模拟独立播放器等待首帧和主窗口指令的时序。
class _Fallback extends DlnaFallbackPlayer {
  _Fallback() : super(onStopped: () {}, onFailed: (_) {});

  final commands = <String>[];
  final entered = Completer<void>();
  final ready = Completer<void>();
  final paused = Completer<void>();
  bool muted = false;
  bool _active = false;

  @override
  bool get isActive => _active;

  @override
  Future<void> stop() async {
    _active = false;
  }

  @override
  Future<bool> open(
    String url, {
    required String title,
    required String loadingText,
    required double volume,
    required bool muted,
    bool alwaysOnTop = false,
  }) async {
    this.muted = muted;
    entered.complete();
    await ready.future;
    _active = true;
    return true;
  }

  @override
  Future<T?> invoke<T>(String method, [Object? arguments]) async {
    commands.add(method);
    if (method == 'dlnaSetMute') muted = arguments as bool;
    if (method == 'dlnaGetMute') return muted as T;
    if (method == 'dlnaPause') paused.complete();
    return true as T;
  }
}
