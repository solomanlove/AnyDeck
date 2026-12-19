// Linux CI 使用真实 GTK 引擎、投屏协议和 Texture，手机端用本机 Socket 模拟。
import 'dart:async';
import 'dart:io';

import 'package:any_deck/core/dal/rust_dal_bridge.dart';
import 'package:any_deck/core/diagnostics/service_diagnostic.dart';
import 'package:any_deck/core/performance/rust_performance_bridge.dart';
import 'package:any_deck/core/scrcpy/embedded_camera_backend.dart';
import 'package:any_deck/core/scrcpy/host_media_capabilities.dart';
import 'package:any_deck/core/scrcpy/rust_device_bridge.dart';
import 'package:any_deck/features/diagnostics/controller/service_diagnostic_checks.dart';
import 'package:media_kit/media_kit.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

const _channel = MethodChannel('anydeck/rust_texture');

void _packet(Socket socket, Uint8List data) {
  final header = ByteData(12)..setUint32(8, data.length);
  socket.add(header.buffer.asUint8List());
  socket.add(data);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final work = Directory(Platform.environment['MIRROR_FIXTURE']!);
  // 在实际安装布局验证 Dart 入口、动态库符号、内置服务和 GTK 注册器。
  final host = HostMediaCapabilities.current;
  final mirror = await checkMirrorHost(host);
  if (!host.capture || !host.playback || !host.recording ||
      mirror.status != ServiceDiagnosticStatus.ready ||
      !RustDalBridge.instance.supportsTimedShell) {
    throw StateError('Linux 媒体诊断或设备桥接不可用：${mirror.status}');
  }
  RustPerformanceBridge.open().dispose();
  MediaKit.ensureInitialized();
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final peers = StreamIterator<Socket>(server);
  final bridge = RustDeviceBridge.instance;
  final id = bridge.startMirror('127.0.0.1', server.port, true);
  final sockets = <Socket>[];
  Future<Socket> accept() async {
    if (!await peers.moveNext()) throw StateError('连接缺失');
    sockets.add(peers.current);
    return peers.current;
  }

  try {
    final video = await accept();
    video.add(Uint8List(81));
    await video.flush();
    final audio = await accept();
    final control = await accept();
    audio.add([0, 114, 97, 119]);
    _packet(audio, Uint8List(3840)..fillRange(0, 3840, 42));
    await audio.flush();
    _packet(video, await File('${work.path}/red.h264').readAsBytes());
    await video.flush();
    while (bridge.status(id) == 0) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    if (bridge.status(id) != 1 || bridge.videoSize(id) != (160 << 32 | 96)) {
      throw StateError('解码尺寸错误');
    }
    if (!bridge.sendControl(id, Uint8List.fromList([4])) ||
        (await control.first).single != 4) {
      throw StateError('控制数据没有送达');
    }

    final args = {'handle': id};
    await _channel.invokeMethod<void>('track', args);
    final texture = await _channel.invokeMethod<int>('register', args);
    runApp(SizedBox.expand(child: Texture(textureId: texture!)));
    await WidgetsBinding.instance.endOfFrame;
    await Future<void>.delayed(const Duration(seconds: 2));
    final shot = await Process.run('scrot', [
      '${work.path}/screen.png',
    ]).timeout(const Duration(seconds: 5));
    if (shot.exitCode != 0) throw StateError('无法采集桌面');
    final photo = await saveCameraPhoto(
      textureId: texture,
      directory: work.path,
      front: false,
    );
    await File(photo).rename('${work.path}/capture.jpg');
    await _channel.invokeMethod<void>('unregister', {'textureId': texture});
    await _channel.invokeMethod<void>('untrack', args);
  } finally {
    bridge.stop(id);
    for (final socket in sockets) {
      socket.destroy();
    }
    await peers.cancel();
    await server.close();
    while (bridge.status(id) < 2) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    bridge.release(id);
  }
  exit(0);
}
