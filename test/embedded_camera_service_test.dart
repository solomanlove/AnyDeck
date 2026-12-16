import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:any_deck/core/adb/adb_result.dart';
import 'package:any_deck/core/adb/adb_service.dart';
import 'package:any_deck/core/scrcpy/embedded_scrcpy_service.dart';
import 'package:any_deck/core/scrcpy/fusion_display_resize.dart';
import 'package:any_deck/core/scrcpy/rust_device_bridge.dart';
import 'package:any_deck/core/scrcpy/scrcpy_camera_options.dart';
import 'package:any_deck/core/scrcpy/mirror_stream_health.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 使用假进程验证会话生命周期，不执行 ADB 或访问手机摄像头。
class CameraServerProcess extends Fake implements Process {
  CameraServerProcess({this.output = const Stream.empty()});

  final done = Completer<int>();
  final Stream<List<int>> output;
  @override
  Stream<List<int>> get stdout => output;
  @override
  Stream<List<int>> get stderr => const Stream.empty();
  @override
  Future<int> get exitCode => done.future;
  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    if (!done.isCompleted) done.complete(0);
    return true;
  }
}

/// 会话测试只校验端口参数，不绑定真实网络端口。
class _ReservedPort extends Fake implements ServerSocket {
  @override
  int get port => 34567;

  @override
  Future<ServerSocket> close() async => this;
}

final class _SessionIoOverrides extends IOOverrides {
  @override
  Future<ServerSocket> serverSocketBind(
    dynamic address,
    int port, {
    int backlog = 0,
    bool v6Only = false,
    bool shared = false,
  }) async => _ReservedPort();
}

class CameraAdbFake extends AdbService {
  final commands = <List<String>>[];
  final launches = <List<String>>[];
  int sdk = 36;
  @override
  Future<AdbResult> run(
    List<String> args, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    commands.add(args);
    return AdbResult(
      exitCode: 0,
      stdout: args.contains('getprop') ? '$sdk' : '',
      stderr: '',
    );
  }

  @override
  Future<Process> start(List<String> args) async {
    launches.add(args);
    return CameraServerProcess();
  }
}

class BridgeFake extends Fake implements RustDeviceBridge {
  BridgeFake({this.isReady});

  final bool Function()? isReady;
  final starts = <(String, int, bool)>[];
  final stops = <int>[];
  final releases = <int>[];
  final mutes = <(int, int)>[];

  @override
  int startMirror(String host, int port, bool audioEnabled) {
    starts.add((host, port, audioEnabled));
    return starts.length;
  }

  @override
  int Function(int) get status =>
      (handle) => (isReady?.call() ?? true) ? 1 : 0;

  @override
  void Function(int) get stop =>
      (handle) => stops.add(handle);

  @override
  void Function(int) get release =>
      (handle) => releases.add(handle);

  @override
  void Function(int, int) get mute =>
      (handle, muted) => mutes.add((handle, muted));

  @override
  int Function(int) get videoSize =>
      (handle) => (1280 << 32) | 720;
}

class AppMirrorAdbFake extends CameraAdbFake {
  bool appPlaced = false;

  @override
  Future<AdbResult> run(
    List<String> args, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    commands.add(args);
    if (args.contains('getprop')) {
      return AdbResult(exitCode: 0, stdout: '$sdk', stderr: '');
    }
    if (args.contains('stack') && args.contains('list')) {
      return const AdbResult(
        exitCode: 0,
        stdout: 'RootTask id=42 bounds=[0,0][1080,1920] displayId=0\n'
            '  taskId=42: com.example.app/.MainActivity bounds=[0,0][1080,1920]\n',
        stderr: '',
      );
    }
    if (args.contains('move-stack')) {
      appPlaced = true;
    }
    return const AdbResult(exitCode: 0, stdout: '', stderr: '');
  }

  @override
  Future<Process> start(List<String> args) async {
    launches.add(args);
    return CameraServerProcess(
      output: Stream.value(
        utf8.encode('[server] INFO: New display: 1080x1920/361 (id=48)\n'),
      ),
    );
  }
}

/// 阻塞一次副屏 DPI 写入，用于验证停止顺序与资源回收。
class DensityAppMirrorAdbFake extends AppMirrorAdbFake {
  final densityStarted = Completer<void>();
  final densityResult = Completer<AdbResult>();

  @override
  Future<AdbResult> run(
    List<String> args, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    String? output;
    if (args.contains('ro.product.manufacturer')) {
      output = 'HONOR';
    } else if (args.contains('wm')) {
      commands.add(args);
      if (args.contains('help')) {
        output = '  density [reset|DENSITY] [-d DISPLAY_ID] [-r]';
      } else if (args.contains('size')) {
        output = 'Physical size: 1600x924';
      } else if (!args.contains('reset')) {
        densityStarted.complete();
        return densityResult.future;
      } else {
        output = '';
      }
    }
    if (output != null) {
      return AdbResult(exitCode: 0, stdout: output, stderr: '');
    }
    return super.run(args, timeout: timeout);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('anydeck/rust_texture');
  late List<MethodCall> native;
  IOOverrides? originalIoOverrides;
  setUp(() {
    originalIoOverrides = IOOverrides.current;
    IOOverrides.global = _SessionIoOverrides();
    SharedPreferences.setMockInitialValues({
      'settings.mirrorAudioEnabled': true,
    });
    native = [];
    messenger.setMockMessageHandler(
      'flutter/assets',
      (message) async {
        final key = utf8.decode(Uint8List.sublistView(message!));
        if (!key.startsWith('assets/scrcpy/')) return null;
        return ByteData.sublistView(await File(key).readAsBytes());
      },
    );
    messenger.setMockMethodCallHandler(channel, (call) async {
      native.add(call);
      return call.method == 'register' ? native.length : null;
    });
  });
  tearDown(() {
    IOOverrides.global = originalIoOverrides;
    messenger.setMockMessageHandler('flutter/assets', null);
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('提取的 scrcpy-server 与官方 5.1 发布包一致', () async {
    final service = EmbeddedScrcpyService(CameraAdbFake(), BridgeFake());
    final jar = File(await service.extractScrcpyServerJar());
    expect(
      (await sha256.bind(jar.openRead()).first).toString(),
      '7adb82c9634e015df3b34d7eef44a2a0fde4cd2a5d302a886e438e47f15c1739',
    );
  });

  test('摄像头复用 Texture 协议，独立 socket/会话且无音频，不误停屏幕投屏', () async {
    final adb = CameraAdbFake();
    final bridge = BridgeFake();
    final service = EmbeddedScrcpyService(adb, bridge);
    final options = ScrcpyCameraOptions(deviceId: 'phone', front: true);
    addTearDown(() async {
      await service.stop(options.sessionId);
      await service.stop('phone');
    });
    await service.start(deviceId: 'phone');
    await service.start(deviceId: 'phone', camera: options);
    for (final args in adb.launches) {
      final server = args.indexOf('com.genymobile.scrcpy.Server');
      expect(server, isNonNegative);
      expect(args[server + 1], '5.1');
      expect(args, isNot(contains('vd_name=AnyDeck')));
    }
    expect(adb.launches[0], contains('display_id=0'));
    expect(adb.launches[0], contains('audio=true'));
    expect(
      adb.launches[1],
      containsAll([
        'video_source=camera',
        'camera_facing=front',
        'audio=false',
        'video_codec=h264',
        'clipboard_autosync=false',
        'max_size=1280',
      ]),
    );
    expect(adb.launches[1], isNot(contains('display_id=0')));
    expect(adb.launches[1], contains('scid=${options.scid}'));
    expect(options.socketName, isNot('scrcpy_00000000'));
    expect(bridge.starts.length, 2);
    expect(bridge.starts[0].$3, true);
    expect(bridge.starts[1].$3, false);
    final start = native.lastWhere((call) => call.method == 'register');
    expect(start.arguments['handle'], 2);
    await service.stop(options.sessionId);
    expect(service.isActive('phone'), true);
    expect(service.isActive(options.sessionId), false);
    expect(adb.commands.last[1], 'phone');
    expect(bridge.stops, contains(2));
    expect(bridge.releases, contains(2));
  });

  test('Android 11 拒绝摄像头并回收转发，不启动服务', () async {
    final adb = CameraAdbFake()..sdk = 30;
    // 版本校验发生在创建原生会话前，不依赖开发机已构建的 Rust 动态库。
    final bridge = BridgeFake();
    final service = EmbeddedScrcpyService(adb, bridge);
    await expectLater(
      service.start(
        deviceId: 'phone',
        camera: ScrcpyCameraOptions(deviceId: 'phone', front: false),
      ),
      throwsA(isA<CameraPreviewException>()),
    );
    expect(adb.launches, isEmpty);
    expect(adb.commands.last, contains('--remove'));
    expect(bridge.starts, isEmpty);
  });

  test('单 App 投屏迁移已有 Task 再等待首帧，并保留可切换音频通道', () async {
    final adb = AppMirrorAdbFake();
    final bridge = BridgeFake(isReady: () => adb.appPlaced);
    final service = EmbeddedScrcpyService(adb, bridge);
    addTearDown(() => service.stop('phone'));

    final textureId = await service
        .start(
          deviceId: 'phone',
          newDisplay: '1080x1920',
          startApp: 'com.example.app',
          initiallyMuted: true,
        )
        .timeout(const Duration(seconds: 2));

    expect(textureId, greaterThan(0));
    expect(adb.appPlaced, true);
    expect(bridge.starts.single.$3, true);
    expect(bridge.mutes, [(1, 1)]);
    final launch = adb.launches.single;
    expect(launch, contains('audio=true'));
    expect(launch, contains('audio_codec=raw'));
    expect(launch, contains('vd_destroy_content=false'));
    expect(launch, contains('flex_display=true'));
    expect(launch, contains('vd_name=AnyDeck'));
    expect(launch, contains('display_ime_policy=local'));
    expect(launch, contains('max_size=1920'));
    expect(launch, isNot(contains('vd_destroy_content_on_removal=true')));
    final scid = launch
        .singleWhere((argument) => argument.startsWith('scid='))
        .substring(5);
    expect(scid, isNot('0'));
    final forward = adb.commands.firstWhere(
      (command) => command.contains('forward'),
    );
    expect(forward, contains('localabstract:scrcpy_${scid.padLeft(8, '0')}'));
    expect(
      adb.commands.any((command) => command.contains('resolve-activity')),
      false,
    );
    final taskMove = adb.commands.firstWhere(
      (command) => command.contains('move-stack'),
    );
    expect(taskMove, containsAllInOrder(['move-stack', '42', '48']));
    expect(
      adb.commands.any((command) => command.contains('force-stop')),
      false,
    );
    expect(
      adb.commands.any(
        (command) => command.contains('start') && command.contains('--display'),
      ),
      false,
    );
  });

  test('关闭融合会话等待 DPI 写入并还原副屏后再释放 Rust 资源', () async {
    final adb = DensityAppMirrorAdbFake();
    final bridge = BridgeFake(isReady: () => adb.appPlaced);
    final service = EmbeddedScrcpyService(adb, bridge);
    addTearDown(() => service.stop('phone'));
    await service.start(
      deviceId: 'phone',
      newDisplay: '1600x924/114',
      startApp: 'com.example.app',
    );
    final update = service.setFusionDisplayDensity(
      'phone', const FusionDisplayGeometry(1600, 924, 114),
    );
    await adb.densityStarted.future;

    final closing = service.stop('phone');
    expect(bridge.stops, isEmpty);
    adb.densityResult.complete(const AdbResult(exitCode: 0, stdout: '', stderr: ''));

    expect(await update, isTrue);
    await closing;
    final writes = adb.commands.where((args) => args.contains('density')).toList();
    expect(writes, [
      ['-s', 'phone', 'shell', 'wm', 'density', '114', '-d', '48', '-r'],
      ['-s', 'phone', 'shell', 'wm', 'density', 'reset', '-d', '48'],
    ]);
    expect(bridge.stops, [1]);
    expect(bridge.releases, [1]);
  });

  test('弱网参数传入 server，不覆盖用户偏好或提高已有分辨率', () async {
    SharedPreferences.setMockInitialValues({
      'settings.mirrorMaxSize': 720,
      'settings.mirrorVideoBitrate': 8000000,
    });
    final adb = CameraAdbFake();
    final service = EmbeddedScrcpyService(adb, BridgeFake());
    addTearDown(() => service.stop('phone'));
    await service.start(
      deviceId: 'phone',
      quality: const MirrorVideoQuality(maxSize: 1280, bitrate: 4000000),
    );
    expect(adb.launches.single, containsAll(['max_size=720', 'video_bit_rate=4000000', 'audio=true']));
    expect(service.getVideoQuality('phone')?.bitrate, 4000000);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt('settings.mirrorVideoBitrate'), 8000000);
    expect(prefs.getInt('settings.mirrorMaxSize'), 720);
  });

  test('原生首帧等待期间的焦点变化在注册完成时补齐', () async {
    final bridge = BridgeFake();
    final service = EmbeddedScrcpyService(CameraAdbFake(), bridge);
    addTearDown(() => service.stop('phone'));
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'register') {
        service.setMuted('phone', true);
        return 1;
      }
      return null;
    });
    await service.start(deviceId: 'phone');
    expect(service.isMuted('phone'), true);
    expect(bridge.mutes, [(1, 1)]);
  });

  test('取消令牌拒绝迟到启动，每次摄像头会话 ID 独立', () async {
    final a = ScrcpyCameraOptions(deviceId: 'phone', front: false)..cancel();
    final b = ScrcpyCameraOptions(deviceId: 'phone', front: false);
    expect(a.sessionId, isNot(b.sessionId));
    expect(b.serverArguments, contains('camera_facing=back'));
    final adb = CameraAdbFake();
    final bridge = BridgeFake();
    await expectLater(
      EmbeddedScrcpyService(adb, bridge).start(deviceId: 'phone', camera: a),
      throwsA(isA<CameraPreviewException>()),
    );
    expect(adb.commands, isEmpty);
    expect(bridge.starts, isEmpty);
  });
}
