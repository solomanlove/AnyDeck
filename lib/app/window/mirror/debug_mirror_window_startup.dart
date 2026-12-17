import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:isolate';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/foundation.dart';

/// macOS Debug 下，调试器在 PauseStart 期间并发读取脚本并恢复子 Isolate 时，
/// VM 可能已报告 Resume，但 Flutter 仍未调度 Dart main。只读查询暂停状态可
/// 让该 Isolate 再处理一次消息，真实的断点或启动暂停仍由调试器控制。
abstract final class DebugMirrorWindowStartup {
  static const _timeout = Duration(seconds: 1);

  /// 仅处理 Flutter CLI 传入启动暂停参数的 macOS 调试进程。
  static bool get enabled =>
      kDebugMode &&
      Platform.isMacOS &&
      Platform.environment.entries.any(
        (entry) =>
            entry.key.startsWith('FLUTTER_ENGINE_SWITCH_') &&
            entry.value == 'start-paused=true',
      );

  static final _pending = <String>{};

  /// 复用同一窗口的在途检查，连续点击不会重复访问调试服务。
  static void watch(WindowController window) {
    if (!enabled || !_pending.add(window.windowId)) return;
    unawaited(
      _check(window).whenComplete(() => _pending.remove(window.windowId)),
    );
  }

  static Future<void> _check(WindowController window) async {
    // 正常窗口会在首帧附近注册通道，避免在正常启动路径上访问 VM Service。
    await Future<void>.delayed(const Duration(seconds: 1));
    try {
      final ready = await window
          .invokeMethod<bool>('isFlutterReady')
          .timeout(const Duration(milliseconds: 300));
      if (ready == true) return;
    } catch (_) {
      // Dart 入口尚未执行时，desktop_multi_window 没有注册此窗口的通道。
    }

    try {
      final windows = await WindowController.getAll().timeout(_timeout);
      if (!windows.any((item) => item.windowId == window.windowId)) return;
      final parent = developer.Service.getIsolateId(Isolate.current);
      final uri = (await developer.Service.getInfo().timeout(_timeout))
          .serverUri;
      if (uri == null || parent == null) return;
      await checkPauseState(uri, parent, window.windowId);
    } catch (error) {
      // 不能把包含 VM Service 鉴权路径的异常原文写入业务日志。
      debugPrint('[Mirror] 子窗口调试状态查询失败 ${error.runtimeType}');
    }
  }

  /// 只访问当前进程的本地 VM Service，跳过主窗口和已由 main.dart 命名的子窗口。
  @visibleForTesting
  static Future<void> checkPauseState(
    Uri service,
    String parentId,
    String windowId,
  ) async {
    if (service.scheme != 'http' ||
        InternetAddress.tryParse(service.host)?.isLoopback != true) {
      return;
    }
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    Future<Map<String, dynamic>> read(
      String method, {
      String? isolateId,
    }) async {
      final uri = service
          .resolve(method)
          .replace(
            queryParameters: isolateId == null
                ? null
                : {'isolateId': isolateId},
          );
      final request = await client.getUrl(uri);
      request.followRedirects = false;
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('VM Service HTTP ${response.statusCode}');
      }
      final json = jsonDecode(await response.transform(utf8.decoder).join());
      return json['result'] as Map<String, dynamic>;
    }

    try {
      final result = await read('_flutter.listViews').timeout(_timeout);
      final isolates = (result['views'] as List)
          .map((view) => view['isolate'])
          .whereType<Map<String, dynamic>>();
      if (isolates.any((item) =>
          item['name'] == 'mirror_window_$windowId' ||
          item['name'] == 'dlna_player_window_$windowId')) {
        return;
      }
      // Flutter 在入口执行前用 main.dart$main-<port> 标识窗口。批量投屏时
      // 可能同时有多个待启动视图，逐个读取，不能根据视图顺序猜测窗口 ID。
      for (final isolate in isolates) {
        final id = isolate['id'];
        if (id is! String ||
            id == parentId ||
            isolate['name'] != 'main.dart\$main-${isolate['number']}') {
          continue;
        }
        final event = await read(
          'getIsolatePauseEvent',
          isolateId: id,
        ).timeout(_timeout);
        debugPrint('[Mirror] 等待子窗口 Dart 入口，调试状态 ${event['kind']}');
      }
    } finally {
      client.close(force: true);
    }
  }
}
