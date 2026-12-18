// 仅由隔离的 Windows Release 验证程序调用，不访问系统 USB、扬声器或摄像头。
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:any_deck/core/scrcpy/rust_device_bridge.dart';
import 'package:ffi/ffi.dart';

const _serial = '123456781234567812345678';

/// CI 在临时目录把验证程序复制为采集子进程，按真实帧协议送入测试图案。
Future<void> emitIosFixture(List<String> args, List<Uint8List> frames) async {
  if (args.length != 1 || args.single != _serial) {
    throw StateError('Invalid test device');
  }
  for (int i = 0; i < 150; i++) {
    final picture = frames[i % frames.length];
    final header = ByteData(5)
      ..setUint8(0, 1)
      ..setUint32(1, picture.length, Endian.little);
    stdout.add(header.buffer.asUint8List());
    stdout.add(picture);
    await stdout.flush();
    await Future<void>.delayed(const Duration(milliseconds: 60));
  }
}

/// 启动、接收首帧、MP4 收尾与停止都经过正式版 DLL 的 C ABI。
Future<void> verifyIosFixture(RustDeviceBridge bridge, Directory folder) async {
  final library = bridge.library;
  final start = library
      .lookupFunction<
        Uint64 Function(Pointer<Utf8>, Bool),
        int Function(Pointer<Utf8>, bool)
      >('anydeck_windows_ios_start');
  final record = library
      .lookupFunction<
        Bool Function(Uint64, Pointer<Utf8>),
        bool Function(int, Pointer<Utf8>)
      >('anydeck_windows_ios_record');
  final file = File('${folder.path}/采集.mp4');
  final path = file.path.toNativeUtf8();
  final serial = _serial.toNativeUtf8();
  final handle = start(serial, false);
  final timer = Stopwatch()..start();
  try {
    if (handle == 0) throw StateError('USB session creation failed');
    while (bridge.decodedFrames(handle) < 2) {
      if (bridge.status(handle) >= 2 || timer.elapsed.inSeconds >= 8) {
        throw StateError('USB first frame timeout');
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    if (bridge.videoSize(handle) != ((320 << 32) | 240) ||
        !record(handle, path)) {
      throw StateError('Invalid USB dimensions or recording failed');
    }
    await Future<void>.delayed(const Duration(milliseconds: 750));
    if (!record(handle, nullptr) || await file.length() < 512) {
      throw StateError('USB MP4 finalization failed');
    }
    bridge.stop(handle);
    while (bridge.status(handle) == 1) {
      if (timer.elapsed.inSeconds >= 12) throw StateError('USB stop timed out');
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    if (bridge.status(handle) != 2) throw StateError('Unexpected USB exit');
    stdout.writeln('AnyDeck USB 模拟回环通过，首帧、MP4 和停止清理正常');
  } finally {
    bridge.release(handle);
    malloc.free(path);
    malloc.free(serial);
  }
}
