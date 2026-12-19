import 'dart:async';
import 'dart:convert';
import 'dart:ffi' hide Size;
import 'dart:io';
import 'dart:isolate';
import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/window/multi_window_compat.dart';
import '../scrcpy/rust_device_bridge.dart';
import 'airplay_server_state.dart';
import 'airplay_video_bridge.dart';
import 'airplay_video_player.dart';
import 'airplay_publication.dart';
import '../receiver/receiver_names.dart';
import '../../app/l10n/app_localizations.dart';
import '../../app/settings/app_settings_controller.dart';

part 'airplay_server_notifier.dart';

typedef _AirplayStartNative = Uint64 Function(Pointer<Uint8>, Uint16, Uint16);
typedef _AirplayStartDart = int Function(Pointer<Uint8>, int, int);
typedef _AirplayNamedStartNative = Uint64 Function(
  Pointer<Uint8>, Pointer<Uint8>, Pointer<Uint8>, Pointer<Uint8>, Uint16, Uint16,
);
typedef _AirplayNamedStartDart = int Function(
  Pointer<Uint8>, Pointer<Uint8>, Pointer<Uint8>, Pointer<Uint8>, int, int,
);

typedef _AirplayStopNative = Void Function(Uint64);
typedef _AirplayStopDart = void Function(int);

typedef _AirplayStatusNative = Uint8 Function(Uint64);
typedef _AirplayStatusDart = int Function(int);

typedef _AirplayDimensionsNative =
    Uint8 Function(Uint64, Pointer<Uint32>, Pointer<Uint32>);
typedef _AirplayDimensionsDart = int Function(int, Pointer<Uint32>, Pointer<Uint32>);

typedef _AirplayErrorNative = UintPtr Function(Uint64, Pointer<Uint8>, UintPtr);
typedef _AirplayErrorDart = int Function(int, Pointer<Uint8>, int);

typedef _AirplaySetAudioEnabledNative = Void Function(Uint8);
typedef _AirplaySetAudioEnabledDart = void Function(int);

/// AirPlay 屏幕镜像服务核心单例
/// 负责调度 Rust 内部的 AirPlay 服务端并注册 Flutter External Texture。
class AirPlayServerService {
  AirPlayServerService._() {
    _initFfi();
  }

  static final instance = AirPlayServerService._();

  static const _channel = MethodChannel('anydeck/rust_texture');
  DynamicLibrary? _lib;

  late final _AirplayStatusDart _statusFunc;
  late final _AirplayDimensionsDart _dimFunc;

  _AirplayErrorDart? _errorFunc;
  _AirplayErrorDart? _clientInfoFunc;
  _AirplaySetAudioEnabledDart? _setAudioEnabledFunc;
  _AirplayStatusDart? _publicationStatusFunc;
  _AirplayErrorDart? _publishedNameFunc;
  bool _audioEnabled = true;

  bool _initialized = false;
  bool get isSupported => _initialized && (Platform.isMacOS ||
      (Platform.isWindows && File(
        '${Platform.environment['SystemRoot']}/System32/dnssd.dll',
      ).existsSync()));

  void _initFfi() {
    try {
      _lib = RustDeviceBridge.instance.library;
      _lib!.lookupFunction<_AirplayStartNative, _AirplayStartDart>(
        'anydeck_airplay_start',
      );
      _lib!.lookupFunction<_AirplayStopNative, _AirplayStopDart>(
        'anydeck_airplay_stop',
      );
      _statusFunc = _lib!.lookupFunction<_AirplayStatusNative, _AirplayStatusDart>(
        'anydeck_airplay_get_status',
      );
      _dimFunc = _lib!.lookupFunction<
        _AirplayDimensionsNative,
        _AirplayDimensionsDart
      >('anydeck_airplay_get_dimensions');
      try {
        _lib!.lookupFunction<_AirplayNamedStartNative, _AirplayNamedStartDart>(
          'anydeck_airplay_start_with_fallbacks',
        );
        _publicationStatusFunc = _lib!.lookupFunction<_AirplayStatusNative, _AirplayStatusDart>(
          'anydeck_airplay_publication_status',
        );
        _publishedNameFunc = _lib!.lookupFunction<_AirplayErrorNative, _AirplayErrorDart>(
          'anydeck_airplay_copy_published_name',
        );
      } catch (_) {}
      // 兼容尚未重新构建、没有诊断符号的旧动态库。
      try {
        _errorFunc = _lib!.lookupFunction<_AirplayErrorNative, _AirplayErrorDart>(
          'anydeck_airplay_copy_last_error',
        );
      } catch (_) {}
      try {
        _clientInfoFunc = _lib!.lookupFunction<_AirplayErrorNative, _AirplayErrorDart>(
          'anydeck_airplay_copy_client_info',
        );
      } catch (_) {}
      try {
        _setAudioEnabledFunc = _lib!
            .lookupFunction<_AirplaySetAudioEnabledNative, _AirplaySetAudioEnabledDart>(
              'anydeck_airplay_set_audio_enabled',
            );
      } catch (_) {}
      _initialized = true;
    } catch (_) {
      _initialized = false;
    }
  }

  /// 动态切换 AirPlay 音频转发开关（实时静音/恢复 AudioQueue 输出）
  void setAudioEnabled(bool enabled) {
    _audioEnabled = enabled;
    _setAudioEnabledFunc?.call(enabled ? 1 : 0);
    if (Platform.isWindows) {
      unawaited(AirPlayVideoPlayer.windowsPlayer.invoke('setMute', !enabled));
      return;
    }
    unawaited(AirPlayVideoPlayer.channel.invokeMethod<void>(
      'setMute', !enabled,
    ).catchError((_) {}));
  }

  /// 启动 AirPlay 屏幕镜像服务广播与接收
  /// - [name]: 在 iOS 控制中心屏幕镜像列表中展示的名称
  /// - [rtspPort]: RTSP 信令端口，默认 7000
  /// - [videoPort]: 视频数据流接收端口，默认 7100
  Future<AirPlaySessionData> start({
    String name = 'AnyDeck-AirPlay',
    List<String> fallbackNames = const [],
    int rtspPort = 7000,
    int videoPort = 7100,
  }) async {
    if (!isSupported) {
      throw UnsupportedError('AirPlay 接收组件不可用');
    }
    if (_publicationStatusFunc == null || _publishedNameFunc == null) {
      throw UnsupportedError('AirPlay 接收端名称确认需要更新 AnyDeck Rust 动态库');
    }
    _setAudioEnabledFunc?.call(_audioEnabled ? 1 : 0);

    // native 启动包含密钥文件、Bonjour 和监听初始化，放到后台 Isolate。
    final handle = await _startNativeAirPlayAsync(name, fallbackNames, rtspPort, videoPort);
    if (handle == 0) {
      throw StateError('启动 AirPlay Server 失败');
    }
    String publishedName = name;
    if (videoPort != 0) {
      try {
        publishedName = await waitForAirplayPublication(
          readStatus: () => getPublicationStatus(handle),
          readName: () => getPublishedName(handle),
        );
      } catch (_) {
        await _stopNativeAirPlayAsync(handle);
        rethrow;
      }
    }

    // 注册至当前引擎 Texture Registry 获取纹理 ID
    int? textureId;
    try {
      await _channel.invokeMethod<void>('track', {'handle': handle});
      textureId = await _channel.invokeMethod<int>('register', {
        'handle': handle,
      });
    } catch (_) {}

    return AirPlaySessionData(
      id: handle,
      serverName: publishedName,
      isPublished: videoPort != 0,
      rtspPort: rtspPort,
      videoPort: videoPort,
      status: AirPlayServerStatus.idle,
      textureId: textureId,
    );
  }

  /// 注册状态独立于媒体状态；冲突重新广播不打断正在镜像的客户端。
  int getPublicationStatus(int handle) => _publicationStatusFunc?.call(handle) ?? 2;

  String? getPublishedName(int handle) {
    final read = _publishedNameFunc;
    if (read == null) return null;
    final buffer = calloc<Uint8>(256);
    try {
      final length = read(handle, buffer, 256);
      return length > 0 && length <= 256
          ? utf8.decode(buffer.asTypedList(length), allowMalformed: true)
          : null;
    } finally {
      calloc.free(buffer);
    }
  }

  /// 获取当前投屏分辨率
  Size? getDimensions(int handle) {
    if (!_initialized) return null;
    final wPtr = calloc<Uint32>();
    final hPtr = calloc<Uint32>();
    try {
      final ok = _dimFunc(handle, wPtr, hPtr);
      if (ok != 0 && wPtr.value > 0 && hPtr.value > 0) {
        return Size(wPtr.value.toDouble(), hPtr.value.toDouble());
      }
      return null;
    } finally {
      calloc.free(wPtr);
      calloc.free(hPtr);
    }
  }

  /// 读取有界原生错误，让现有本地日志导出包含协议失败原因。
  String? getLastError(int handle) {
    final readError = _errorFunc;
    if (readError == null) return null;
    final buffer = calloc<Uint8>(2048);
    try {
      final length = readError(handle, buffer, 2048);
      if (length <= 0 || length > 2048) return null;
      return utf8.decode(buffer.asTypedList(length), allowMalformed: true);
    } finally {
      calloc.free(buffer);
    }
  }

  /// 读取当前连接的 AirPlay 客户端设备标识、内部型号与名称。
  ({String? deviceId, String? model, String? name})? getClientInfo(int handle) {
    final readClient = _clientInfoFunc;
    if (readClient == null) return null;
    final buffer = calloc<Uint8>(1024);
    try {
      final length = readClient(handle, buffer, 1024);
      if (length <= 0 || length > 1024) return null;
      final raw = utf8.decode(buffer.asTypedList(length), allowMalformed: true);
      final parts = raw.split('\t');
      if (parts.length < 3) return null;
      final devId = parts[0].trim();
      final model = parts[1].trim();
      final name = parts[2].trim();
      return (
        deviceId: devId.isEmpty ? null : devId,
        model: model.isEmpty ? null : model,
        name: name.isEmpty ? null : name,
      );
    } finally {
      calloc.free(buffer);
    }
  }

  /// 获取当前服务运行状态
  AirPlayServerStatus getStatus(int handle) {
    if (!_initialized) return AirPlayServerStatus.stopped;
    final code = _statusFunc(handle);
    return AirPlayServerStatus.fromRaw(code);
  }

  /// 仅断开单个客户端槽位的 AirPlay 投屏连接，保留主广播与纹理槽位供后续连接复用
  Future<void> disconnect(int handle) async {
    if (!_initialized) return;
    await Isolate.run(() => _disconnectNativeAirPlay(handle));
  }

  /// 停止 AirPlay 服务并注销纹理
  Future<void> stop(AirPlaySessionData session) async {
    if (!_initialized) return;
    if (session.textureId != null) {
      try {
        await _channel.invokeMethod<void>('unregister', {
          'textureId': session.textureId,
        });
      } catch (_) {}
    }
    try {
      await _channel.invokeMethod<void>('untrack', {'handle': session.id});
    } catch (_) {}
    final handle = session.id;
    // UxPlay stop 会 join 协议线程，不能阻塞 Flutter UI 线程。
    await Isolate.run(() => _stopNativeAirPlay(handle));
  }
}

/// 在通用 iOS 投屏窗口中显示 AirPlay，不再创建专用 AirPlay 窗口。
///
/// [deviceId] 可关联已打开的 USB 投屏窗口；缺失时使用会话级稳定标识。
Future<bool> openAirPlayMirrorWindow(
  AirPlaySessionData session, {
  String? deviceId,
  String? deviceName,
}) async {
  final double aspect = (session.width > 0 && session.height > 0)
      ? (session.width / session.height)
      : (9.0 / 19.5);
  final resolvedDeviceId = deviceId ?? 'airplay-${session.id}';
  final resolvedDeviceName = deviceName ?? session.clientName ?? 'iPhone';
  final initialSize = resolveMirrorInitialWindowSize(null, ratio: aspect);

  try {
    final window = await createAdbManageWindow(
      arguments: {
        'type': 'mirror',
        'deviceId': resolvedDeviceId,
        'deviceName': resolvedDeviceName,
        'isIos': true,
        'airplayHandle': session.id,
        'airplayAspectRatio': aspect,
      },
      frame: Offset.zero & initialSize,
      title: '$resolvedDeviceName · AirPlay',
    );
    // create 返回不代表子 Engine 已完成初始化；确认通道就绪后再显示。
    for (var attempt = 0; attempt < 8; attempt++) {
      try {
        if (await window.invokeMethod<bool>('isFlutterReady')
                .timeout(const Duration(milliseconds: 500)) == true) {
          // 已有 USB 窗口初始化中时 create 的复用可能尚未切源，需确认实际接收了句柄。
          final switched = await window.invokeMethod<bool>('switchIosMirrorSource', {
            'airplayHandle': session.id,
            'airplayAspectRatio': aspect,
          }).timeout(const Duration(seconds: 2));
          if (switched != true) continue;
          await window.show();
          debugPrint('[AirPlay Mirror] window ready session=${session.id}');
          return true;
        }
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    debugPrint('[AirPlay Mirror] window not ready session=${session.id}; retry pending');
  } catch (e) {
    debugPrint('[AirPlay] Failed to open mirror window: $e');
  }
  return false;
}

/// 后台 Isolate 独立加载同一路径的动态库，复用进程内 Rust 会话表。
/// 独立闭包作用域防止与名称轮询闭包一起捕获不可跨 Isolate 的 DynamicLibrary。
Future<int> _startNativeAirPlayAsync(String name, List<String> fallbackNames, int rtspPort, int videoPort) =>
    Isolate.run(() => _startNativeAirPlay(name, fallbackNames, rtspPort, videoPort));

Future<void> _stopNativeAirPlayAsync(int handle) =>
    Isolate.run(() => _stopNativeAirPlay(handle));

int _startNativeAirPlay(String name, List<String> fallbackNames, int rtspPort, int videoPort) {
  final start = RustDeviceBridge.instance.library
      .lookupFunction<_AirplayNamedStartNative, _AirplayNamedStartDart>('anydeck_airplay_start_with_fallbacks');
  final cName = utf8.encode('$name\x00');
  final fallbacks = List.generate(3, (index) =>
      utf8.encode('${index < fallbackNames.length ? fallbackNames[index] : name}\x00'));
  final namePtr = calloc<Uint8>(cName.length);
  final fallbackPointers = fallbacks.map((value) => calloc<Uint8>(value.length)).toList();
  try {
    namePtr.asTypedList(cName.length).setAll(0, cName);
    for (var i = 0; i < fallbacks.length; i++) {
      fallbackPointers[i].asTypedList(fallbacks[i].length).setAll(0, fallbacks[i]);
    }
    return start(namePtr, fallbackPointers[0], fallbackPointers[1], fallbackPointers[2], rtspPort, videoPort);
  } finally {
    calloc.free(namePtr);
    for (final pointer in fallbackPointers) {
      calloc.free(pointer);
    }
  }
}

/// 断开指定客户端槽位的活跃连接。
void _disconnectNativeAirPlay(int handle) {
  try {
    final disconnect = RustDeviceBridge.instance.library
        .lookupFunction<_AirplayStopNative, _AirplayStopDart>(
          'anydeck_airplay_disconnect',
        );
    disconnect(handle);
  } catch (_) {}
}

/// 等 native 线程退出后才完成 Future，支持顺序停止并重启服务。
void _stopNativeAirPlay(int handle) {
  final stop = RustDeviceBridge.instance.library
      .lookupFunction<_AirplayStopNative, _AirplayStopDart>('anydeck_airplay_stop');
  stop(handle);
}
