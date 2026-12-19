import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import '../scrcpy/rust_device_bridge.dart';
import 'device_driver.dart';

typedef _BatchExecuteNative =
    Pointer<Uint8> Function(Uint8, Pointer<Uint8>, Pointer<Uint8>, Uint32);
typedef _BatchExecuteDart =
    Pointer<Uint8> Function(int, Pointer<Uint8>, Pointer<Uint8>, int);

typedef _DalExecuteNative =
    Pointer<Uint8> Function(Uint8, Pointer<Uint8>, Pointer<Uint8>, Uint64);
typedef _DalExecuteDart =
    Pointer<Uint8> Function(int, Pointer<Uint8>, Pointer<Uint8>, int);

typedef _ListDevices = Pointer<Uint8> Function();

typedef _CronAddJobNative =
    Uint8 Function(Pointer<Uint8>, Pointer<Uint8>, Pointer<Uint8>);
typedef _CronAddJobDart =
    int Function(Pointer<Uint8>, Pointer<Uint8>, Pointer<Uint8>);

typedef _CronRemoveJobNative = Uint8 Function(Pointer<Uint8>);
typedef _CronRemoveJobDart = int Function(Pointer<Uint8>);

typedef _CronListJobsNative = Pointer<Uint8> Function();
typedef _CronListJobsDart = Pointer<Uint8> Function();

typedef _FreeStringNative = Void Function(Pointer<Uint8>);
typedef _FreeStringDart = void Function(Pointer<Uint8>);

/// 统一设备抽象层 (DAL) 与批量并发引擎的 Rust FFI 桥接单例
class RustDalBridge {
  RustDalBridge._(this._libraryPath) : _library = _tryOpen(_libraryPath) {
    if (_library != null) {
      try {
        _alloc = _library
            .lookupFunction<
              Pointer<Uint8> Function(UintPtr),
              Pointer<Uint8> Function(int)
            >('anydeck_alloc');
        _free = _library
            .lookupFunction<
              Void Function(Pointer<Uint8>, UintPtr),
              void Function(Pointer<Uint8>, int)
            >('anydeck_free');
        _batchExecute = _library
            .lookupFunction<_BatchExecuteNative, _BatchExecuteDart>(
              'anydeck_batch_execute_shell',
            );
        try {
          _dalExecute = _library
              .lookupFunction<_DalExecuteNative, _DalExecuteDart>(
                'anydeck_dal_execute_shell_with_timeout',
              );
        } catch (_) {
          _dalExecute = null;
        }
        try {
          _listHarmonyDevices = _library
              .lookupFunction<_ListDevices, _ListDevices>(
                'anydeck_harmony_list_devices',
              );
        } catch (_) {
          _listHarmonyDevices = null;
        }
        try {
          _listIosDevices = _library
              .lookupFunction<_ListDevices, _ListDevices>(
                'anydeck_ios_list_devices',
              );
        } catch (_) {
          _listIosDevices = null;
        }
        try {
          _cronAddJob = _library
              .lookupFunction<_CronAddJobNative, _CronAddJobDart>(
                'anydeck_cron_add_job',
              );
          _cronRemoveJob = _library
              .lookupFunction<_CronRemoveJobNative, _CronRemoveJobDart>(
                'anydeck_cron_remove_job',
              );
          _cronListJobs = _library
              .lookupFunction<_CronListJobsNative, _CronListJobsDart>(
                'anydeck_cron_list_jobs',
              );
        } catch (_) {
          _cronAddJob = null;
          _cronRemoveJob = null;
          _cronListJobs = null;
        }
        _freeString = _library
            .lookupFunction<_FreeStringNative, _FreeStringDart>(
              'anydeck_free_string',
            );
        _isInitialized = true;
      } catch (_) {
        _isInitialized = false;
      }
    } else {
      _isInitialized = false;
    }
  }

  /// 使用指定动态库路径，后台 Isolate 按同一路径加载。
  RustDalBridge.open(String libraryPath) : this._(libraryPath);

  final String? _libraryPath;
  final DynamicLibrary? _library;
  bool _isInitialized = false;

  late final Pointer<Uint8> Function(int) _alloc;
  late final void Function(Pointer<Uint8>, int) _free;
  late final _BatchExecuteDart _batchExecute;
  _DalExecuteDart? _dalExecute;
  _ListDevices? _listHarmonyDevices;
  _ListDevices? _listIosDevices;
  _CronAddJobDart? _cronAddJob;
  _CronRemoveJobDart? _cronRemoveJob;
  _CronListJobsDart? _cronListJobs;
  late final _FreeStringDart _freeString;

  static final RustDalBridge instance = RustDalBridge._(null);

  /// 底层 Rust 桥接与动态库是否就绪可用
  bool get isAvailable => _isInitialized;

  /// 旧库没有带 timeout 的 ABI 时，调用方直接选择异步 CLI。
  bool get supportsTimedShell => _isInitialized && _dalExecute != null;

  static DynamicLibrary? _tryOpen(String? libraryPath) {
    try {
      final customPath =
          libraryPath ?? Platform.environment['ANYDECK_DEVICE_BRIDGE'];
      if (customPath != null && customPath.isNotEmpty) {
        return DynamicLibrary.open(customPath);
      }
      if (Platform.isWindows || Platform.isLinux) return RustDeviceBridge.instance.library;
      if (!Platform.isMacOS) {
        return null;
      }
      final frameworksPath =
          '${File(Platform.resolvedExecutable).parent.parent.path}/Frameworks/libanydeck_device_bridge.dylib';
      if (File(frameworksPath).existsSync()) {
        return DynamicLibrary.open(frameworksPath);
      }
      final projectLibsPath =
          '${Directory.current.path}/macos/Libs/libanydeck_device_bridge.dylib';
      if (File(projectLibsPath).existsSync()) {
        return DynamicLibrary.open(projectLibsPath);
      }
      return DynamicLibrary.open(frameworksPath);
    } catch (_) {
      return null;
    }
  }

  Pointer<Uint8> _stringToBuffer(String string) {
    final bytes = utf8.encode(string);
    final pointer = _alloc(bytes.length + 1);
    if (pointer == nullptr) throw StateError('Native allocation failed');
    final list = pointer.asTypedList(bytes.length + 1);
    list.setAll(0, bytes);
    list[bytes.length] = 0;
    return pointer;
  }

  String _cStringToString(Pointer<Uint8> ptr) {
    final bytes = <int>[];
    var offset = 0;
    while (true) {
      final b = (ptr + offset).value;
      if (b == 0) break;
      bytes.add(b);
      offset++;
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  /// 批量并发执行控制台 Shell 指令 (受 Tokio 与信号量硬限流保护)
  Future<List<BatchDeviceResult>> executeBatchShell(
    List<String> serials,
    String command, {
    int maxConcurrency = 4,
    DevicePlatform platform = DevicePlatform.android,
  }) async {
    if (!_isInitialized || serials.isEmpty) {
      return [];
    }

    final serialsJson = jsonEncode(serials);
    final serialsBytesLen = utf8.encode(serialsJson).length + 1;
    final cmdBytesLen = utf8.encode(command).length + 1;

    final serialsPtr = _stringToBuffer(serialsJson);
    final cmdPtr = _stringToBuffer(command);

    Pointer<Uint8> resultPtr = nullptr;
    try {
      resultPtr = _batchExecute(
        platform.value,
        serialsPtr,
        cmdPtr,
        maxConcurrency,
      );
      if (resultPtr == nullptr) {
        return [];
      }

      final jsonString = _cStringToString(resultPtr);
      final decoded = jsonDecode(jsonString);
      if (decoded is List) {
        return decoded
            .whereType<Map<String, dynamic>>()
            .map(BatchDeviceResult.fromJson)
            .toList();
      }
      return [];
    } catch (_) {
      return [];
    } finally {
      if (resultPtr != nullptr) {
        _freeString(resultPtr);
      }
      _free(serialsPtr, serialsBytesLen);
      _free(cmdPtr, cmdBytesLen);
    }
  }

  /// 获取已连接的鸿蒙设备列表。
  Future<List<Map<String, dynamic>>> listHarmonyDevices() =>
      _listDevicesAsync(_libraryPath, DevicePlatform.harmony);

  /// 获取已连接的 iOS 设备列表。
  Future<List<Map<String, dynamic>>> listIosDevices() =>
      _listDevicesAsync(_libraryPath, DevicePlatform.ios);

  // 闭包只捕获路径和平台。动态库和指针由执行 FFI 的 Isolate 持有。
  static Future<List<Map<String, dynamic>>> _listDevicesAsync(
    String? libraryPath,
    DevicePlatform platform,
  ) => Isolate.run(() {
    final bridge = libraryPath == null
        ? instance
        : RustDalBridge.open(libraryPath);
    final query = platform == DevicePlatform.harmony
        ? bridge._listHarmonyDevices
        : bridge._listIosDevices;
    return bridge._readDevices(query);
  });

  /// 统一设备抽象层单设备执行 Shell 指令
  Future<String> executeShell(
    String serial,
    String command, {
    DevicePlatform platform = DevicePlatform.android,
    Duration timeout = const Duration(seconds: 30),
  }) => _executeShellAsync(_libraryPath, platform, serial, command, timeout);

  static Future<String> _executeShellAsync(
    String? libraryPath,
    DevicePlatform platform,
    String serial,
    String command,
    Duration timeout,
  ) => Isolate.run(() {
    final bridge = libraryPath == null
        ? instance
        : RustDalBridge.open(libraryPath);
    return bridge._executeShell(platform, serial, command, timeout);
  });

  String _executeShell(
    DevicePlatform platform,
    String serial,
    String command,
    Duration timeout,
  ) {
    if (!supportsTimedShell) {
      throw UnsupportedError('Rust DAL shell with timeout is unavailable');
    }
    if (timeout <= Duration.zero) {
      throw TimeoutException('Rust DAL shell timeout expired', timeout);
    }

    final serialBytesLen = utf8.encode(serial).length + 1;
    final cmdBytesLen = utf8.encode(command).length + 1;

    final serialPtr = _stringToBuffer(serial);
    Pointer<Uint8> cmdPtr = nullptr;
    Pointer<Uint8> resultPtr = nullptr;
    try {
      cmdPtr = _stringToBuffer(command);
      resultPtr = _dalExecute!(
        platform.value,
        serialPtr,
        cmdPtr,
        timeout.inMicroseconds,
      );
      if (resultPtr == nullptr) {
        throw StateError('Null response from DAL execute shell');
      }

      final jsonString = _cStringToString(resultPtr);
      final map = jsonDecode(jsonString) as Map<String, dynamic>;
      final success = map['success'] as bool? ?? false;
      final payload = map['payload'] as String? ?? '';

      if (success) {
        return payload;
      } else {
        throw Exception(payload);
      }
    } finally {
      if (resultPtr != nullptr) {
        _freeString(resultPtr);
      }
      _free(serialPtr, serialBytesLen);
      if (cmdPtr != nullptr) _free(cmdPtr, cmdBytesLen);
    }
  }

  List<Map<String, dynamic>> _readDevices(_ListDevices? query) {
    if (!_isInitialized || query == null) {
      return [];
    }

    Pointer<Uint8> resultPtr = nullptr;
    try {
      resultPtr = query();
      if (resultPtr == nullptr) {
        return [];
      }

      final jsonString = _cStringToString(resultPtr);
      final decoded = jsonDecode(jsonString);
      if (decoded is List) {
        return decoded.whereType<Map<String, dynamic>>().toList();
      }
      return [];
    } catch (_) {
      return [];
    } finally {
      if (resultPtr != nullptr) {
        _freeString(resultPtr);
      }
    }
  }

  /// 注册或更新 Cron 定时调度任务
  bool cronAddJob({
    required String id,
    required String name,
    required String expression,
  }) {
    if (!_isInitialized || _cronAddJob == null) return false;

    final idLen = utf8.encode(id).length + 1;
    final nameLen = utf8.encode(name).length + 1;
    final exprLen = utf8.encode(expression).length + 1;

    final idPtr = _stringToBuffer(id);
    final namePtr = _stringToBuffer(name);
    final exprPtr = _stringToBuffer(expression);

    try {
      return _cronAddJob!(idPtr, namePtr, exprPtr) != 0;
    } finally {
      _free(idPtr, idLen);
      _free(namePtr, nameLen);
      _free(exprPtr, exprLen);
    }
  }

  /// 移除 Cron 定时调度任务
  bool cronRemoveJob(String id) {
    if (!_isInitialized || _cronRemoveJob == null) return false;

    final idLen = utf8.encode(id).length + 1;
    final idPtr = _stringToBuffer(id);
    try {
      return _cronRemoveJob!(idPtr) != 0;
    } finally {
      _free(idPtr, idLen);
    }
  }

  /// 查询 Cron 定时调度任务清单
  List<Map<String, dynamic>> cronListJobs() {
    if (!_isInitialized || _cronListJobs == null) return [];

    Pointer<Uint8> resultPtr = nullptr;
    try {
      resultPtr = _cronListJobs!();
      if (resultPtr == nullptr) return [];

      final jsonString = _cStringToString(resultPtr);
      final decoded = jsonDecode(jsonString);
      if (decoded is List) {
        return decoded.whereType<Map<String, dynamic>>().toList();
      }
      return [];
    } catch (_) {
      return [];
    } finally {
      if (resultPtr != nullptr) {
        _freeString(resultPtr);
      }
    }
  }
}
