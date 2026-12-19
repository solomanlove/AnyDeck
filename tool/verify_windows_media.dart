// 用隔离的验证程序加载构建输出 DLL，仅使用本机回环和仓库自带的编码测试图案。
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:any_deck/core/scrcpy/host_media_capabilities.dart';
import 'package:any_deck/core/scrcpy/rust_device_bridge.dart';
import 'package:any_deck/core/scrcpy/windows_camera_photo.dart';
import 'package:image/image.dart' as img;

import 'verify_windows_ios.dart';

const _timeout = Duration(seconds: 10);

/// 测试流的每个 IDR 都是独立图像，携带之前的参数集和 SEI。
Iterable<Uint8List> _pictures(Uint8List bytes) sync* {
  var start = 0;
  var picture = false;
  for (var i = 0; i + 4 < bytes.length; i++) {
    if (bytes[i] != 0 || bytes[i + 1] != 0) continue;
    final offset = bytes[i + 2] == 1
        ? 3
        : bytes[i + 2] == 0 && bytes[i + 3] == 1
        ? 4
        : 0;
    if (offset == 0) continue;
    final type = bytes[i + offset] & 31;
    if (picture && (type == 7 || type == 5)) {
      yield Uint8List.sublistView(bytes, start, i);
      start = i;
      picture = false;
    }
    if (type == 5) picture = true;
    i += offset;
  }
  if (picture) yield Uint8List.sublistView(bytes, start);
}

Future<void> main(List<String> args) async {
  if (!Platform.isWindows) throw UnsupportedError('Windows verification only');
  if (Platform.resolvedExecutable.endsWith('anydeck-ios-usb.exe')) {
    final data = await File('rust/device_bridge/src/recording/testdata/video.h264').readAsBytes();
    return emitIosFixture(args, _pictures(data).toList());
  }
  final caps = HostMediaCapabilities.current;
  if (!caps.mirror || !caps.playback || !caps.recording || !caps.capture) {
    throw StateError('Missing Windows media exports');
  }
  final bridge = RustDeviceBridge.instance;
  final frames = _pictures(
    await File('rust/device_bridge/src/recording/testdata/video.h264')
        .readAsBytes(),
  ).toList();
  if (frames.length < 2) throw StateError('Missing test frames');
  final folder = await Directory.systemTemp.createTemp('AnyDeck 视频 ');
  if (args.contains('--usb-fixture')) {
    if (!caps.iosUsb) throw StateError('Missing USB exports');
    await verifyIosFixture(bridge, folder);
  }
  final listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final incoming = StreamIterator(listener);
  final handle = bridge.startMirror('127.0.0.1', listener.port, false);
  final sockets = <Socket>[];
  Future<Socket> accept() async {
    if (!await incoming.moveNext().timeout(_timeout)) {
      throw StateError('Socket closed');
    }
    sockets.add(incoming.current);
    return incoming.current;
  }

  try {
    if (handle == 0) throw StateError('No mirror handle');
    final video = await accept();
    video.add([0]);
    await video.flush();
    final control = await accept();
    video.add(Uint8List(80));
    for (var i = 0; i < frames.length; i++) {
      final header = ByteData(12)
        ..setUint64(0, (1 << 61) | (i * 100000))
        ..setUint32(8, frames[i].length);
      video.add(header.buffer.asUint8List());
      video.add(frames[i]);
    }
    await video.flush();
    final elapsed = Stopwatch()..start();
    while (bridge.status(handle) == 0 && elapsed.elapsed < _timeout) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    if (bridge.status(handle) != 1 ||
        bridge.videoSize(handle) != ((320 << 32) | 240)) {
      throw StateError('No renderable 320x240 image');
    }
    final event = Uint8List.fromList([
      0,
      0,
      0,
      0,
      0,
      4,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
    ]);
    if (!bridge.sendControl(handle, event)) throw StateError('Control failed');
    final received = await control
        .expand((v) => v)
        .take(event.length)
        .toList()
        .timeout(_timeout);
    if (received.join(',') != event.join(',')) {
      throw StateError('Control data changed');
    }
    final path = await saveWindowsCameraPhoto(
      handle,
      folder.path,
      true,
    ).timeout(_timeout);
    final photo = img.decodeJpg(await File(path!).readAsBytes());
    if (photo == null || photo.width != 240 || photo.height != 320) {
      throw StateError('Invalid JPEG');
    }
    stdout.writeln(
      'AnyDeck Windows DLL 回环通过，解码 ${bridge.decodedFrames(handle)} 帧，反控和 JPEG 尺寸正确',
    );
  } finally {
    bridge.stop(handle);
    for (final socket in sockets) {
      socket.destroy();
    }
    await incoming.cancel();
    await listener.close();
    bridge.release(handle);
    await folder.delete(recursive: true);
  }
  if (bridge.sendControl(handle, Uint8List(1))) {
    throw StateError('Handle still active after release');
  }
}
