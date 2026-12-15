import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../adb/adb_result.dart';
import 'ios_screenshot_tunnel.dart';

/// 截图恢复流程复用带超时和进程回收的命令执行器。
typedef IosScreenshotCommand =
    Future<AdbResult> Function(List<String> args, {Duration timeout});

/// 按设备合并截图请求；手动截图可恢复镜像，自动预览可禁用下载和挂载。
class IosScreenshotCapture {
  IosScreenshotCapture(this._run, {this.fallback, this.tunnel});

  final IosScreenshotCommand _run;
  final IosScreenshotTunnel? tunnel;
  final _manual = <String>{};
  final Future<Uint8List> Function(String udid)? fallback;
  final _pending = <String, Future<Uint8List>>{};

  Future<Uint8List> capture(String udid, {bool allowDeveloperImageMount = true}) {
    // 手动请求加入正在进行的设备墙预览时，允许同一请求执行恢复。
    if (allowDeveloperImageMount) _manual.add(udid);
    return _pending.putIfAbsent(udid, () async {
      try {
        return await _capture(udid);
      } finally {
        _pending.remove(udid);
        _manual.remove(udid);
      }
    });
  }

  Future<Uint8List> _capture(String udid) async {
    final directory = await Directory.systemTemp.createTemp('anydeck_ios_');
    final file = File('${directory.path}/screenshot.png');
    final args = ['screenshot', '--output=${file.path}', '--udid=$udid'];
    var triedTunnel = false;
    var triedImage = false;

    // Tunnel 和镜像各只恢复一次，重试前清理失败命令留下的图片。
    Future<Uint8List> attempt() async {
      if (await file.exists()) await file.delete();
      final result = await _run(args);
      if (!result.isSuccess && _needsTunnel(result)) {
        final service = tunnel;
        if (triedTunnel || !_manual.contains(udid) || service == null) {
          throw IosTunnelException(_errorDetail(result));
        }
        triedTunnel = true;
        return service.withTunnel(udid, attempt);
      }
      if (!result.isSuccess && !triedImage && _manual.contains(udid) &&
          _needsDeveloperImage(result)) {
        triedImage = true;
        // 首次下载镜像可能较慢；复用 run 的超时终止机制，不启动常驻进程。
        final mounted = await _run([
          'image',
          'auto',
          '--udid=$udid',
        ], timeout: const Duration(minutes: 5));
        if (!mounted.isSuccess) throw Exception(_errorDetail(mounted));
        return attempt();
      }
      if (!result.isSuccess) {
        final detail = _errorDetail(result);
        // Instruments 超时不等于缺少镜像；独立 screenshotr 只回退一次。
        if (fallback != null &&
            detail.contains('TakeScreenshot') &&
            detail.contains('Timed out waiting for response')) {
          try {
            return await fallback!(udid);
          } catch (error) {
            throw Exception('$detail; screenshotr: $error');
          }
        }
        throw Exception(detail);
      }
      if (!await file.exists() || await file.length() == 0) {
        throw Exception('go-ios 未生成截图文件');
      }
      return file.readAsBytes();
    }

    try {
      return await attempt();
    } finally {
      try {
        await directory.delete(recursive: true);
      } catch (_) {}
    }
  }

  /// 新版 go-ios 的同一条错误可能同时带有 InvalidService 和镜像建议。
  static bool _needsTunnel(AdbResult result) {
    final detail = _errorDetail(result).toLowerCase();
    return detail.contains('needs an active tunnel') ||
        detail.contains('requires an active tunnel') ||
        detail.contains('no active tunnel');
  }

  /// 只响应开发服务缺失；普通 tunnel WARN、断连或权限错误不触发挂载。
  static bool _needsDeveloperImage(AdbResult result) {
    final output = '${result.stdout}\n${result.stderr}'.toLowerCase();
    return output.contains('developer disk image must be mounted') ||
        output.contains('have you mounted the developer image') ||
        (output.contains('invalidservice') &&
            (output.contains('dvtsocketproxy') ||
                output.contains('dvtsecuresocketproxy') ||
                output.contains('screenshotr')));
  }

  /// 优先展示 ERROR/FATAL 的 err，避免 stdout 的 tunnel 警告遮蔽 stderr。
  static String _errorDetail(AdbResult result) {
    final lines = const LineSplitter().convert(
      '${result.stdout}\n${result.stderr}',
    );
    for (final line in lines.reversed) {
      try {
        final value = jsonDecode(line);
        if (value is! Map) continue;
        final level = value['level']?.toString().toLowerCase();
        if (level != 'error' && level != 'fatal') continue;
        final detail = value['err'] ?? value['error'] ?? value['msg'];
        if (detail != null && detail.toString().trim().isNotEmpty) {
          return detail.toString();
        }
      } catch (_) {}
    }
    return result.stderr.trim().isNotEmpty
        ? result.stderr.trim()
        : result.message;
  }
}
