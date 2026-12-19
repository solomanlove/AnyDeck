// Windows 系统蓝牙发送不依赖私有互传核心，设备查询和文件传输均离开 UI 线程。
import 'dart:convert';
import 'dart:ffi';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';

import '../scrcpy/rust_device_bridge.dart';
import 'share_send_selection.dart';

class WindowsBluetooth {
  static Future<List<Object?>> devices() async {
    try {
      return await Isolate.run(() {
        final dll = RustDeviceBridge.instance.library;
        final list = dll
            .lookupFunction<Pointer<Utf8> Function(), Pointer<Utf8> Function()>(
              'anydeck_windows_bluetooth_list',
            );
        final free = dll
            .lookupFunction<
              Void Function(Pointer<Utf8>),
              void Function(Pointer<Utf8>)
            >('anydeck_free_string');
        final json = list();
        if (json == nullptr) throw StateError('Bluetooth unavailable');
        try {
          return jsonDecode(json.toDartString()) as List<Object?>;
        } finally {
          free(json);
        }
      });
    } catch (_) {
      throw PlatformException(code: 'shareBluetoothUnavailable');
    }
  }

  static Future<void> send(String id, ShareSendFile selected) async {
    await selected.verifyUnchanged();
    final path = selected.file.path;
    final size = selected.bytes;
    if (size > 0xffffffff) throw const FormatException('OBEX length');
    try {
      final ok = await Isolate.run(() {
        final call = RustDeviceBridge.instance.library
            .lookupFunction<
              Bool Function(Uint64, Pointer<Utf8>, Uint64),
              bool Function(int, Pointer<Utf8>, int)
            >('anydeck_windows_bluetooth_send');
        final name = path.toNativeUtf8();
        try {
          return call(int.parse(id), name, size);
        } finally {
          malloc.free(name);
        }
      });
      if (!ok) throw StateError('OBEX transfer failed');
    } catch (_) {
      throw PlatformException(code: 'shareBluetoothUnavailable');
    }
  }
}
