// 验证平台能力边界，测试期间不加载设备服务或连接真机。
import 'dart:io';

import 'package:any_deck/app/l10n/tables/app_l10n_service_diagnostics.dart';
import 'package:any_deck/core/diagnostics/service_diagnostic.dart';
import 'package:any_deck/core/scrcpy/host_media_capabilities.dart';
import 'package:any_deck/features/diagnostics/controller/service_diagnostic_checks.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('没有 Windows 媒体组件时诊断和投屏入口一致，外部 CLI 无法覆盖', () async {
    final host = HostMediaCapabilities.forHost(windows: true);
    final result = await checkMirrorHost(host);
    expect(result.status, ServiceDiagnosticStatus.unsupported);
    expect(result.reasonKey, host.mirrorBlockReason(ios: false));
    expect(host.mirrorBlockReason(ios: true), 'iosUsbMacOnly');
    expect(host.playback, isFalse);
    expect(host.recording, isFalse);
    for (final table in [serviceDiagnosticsZh, serviceDiagnosticsEn]) {
      for (final key in [
        result.reasonKey,
        result.adviceKey,
        'audioHostUnavailable',
      ]) {
        expect(table[key], isNotEmpty);
      }
    }
  });

  test('Windows 缺少任意一项纹理或控制导出时仍能独立判断音频', () {
    for (final missing in [
      'anydeck_windows_acquire',
      'anydeck_windows_drop_frame',
      'anydeck_windows_listen',
      'anydeck_send_control',
      'anydeck_start_mirror',
    ]) {
      final host = HostMediaCapabilities.forHost(
        windows: true,
        hasSymbol: (name) => name != missing,
      );
      expect(host.mirror, isFalse);
      expect(host.playback, isTrue);
    }
    final ready = HostMediaCapabilities.forHost(
      windows: true,
      hasSymbol: (_) => true,
    );
    expect(ready.mirrorBlockReason(ios: false), isNull);
    expect(ready.iosUsb, isFalse);
    expect(ready.capture, isTrue);
    expect(ready.recording, isTrue);
    final partial = HostMediaCapabilities.forHost(
      windows: true,
      hasSymbol: (name) =>
          !{'anydeck_start_recording', 'anydeck_clipboard'}.contains(name),
    );
    expect(partial.capture || partial.recording, isFalse);
    expect(partial.mirror, isTrue);
  });

  test('Windows USB 需要采集进程、纹理和完整音视频接口', () {
    for (final missing in [
      'anydeck_windows_ios_start',
      'anydeck_windows_ios_volume',
      'anydeck_windows_ios_record',
      'anydeck_windows_listen',
      null,
    ]) {
      final host = HostMediaCapabilities.forHost(
        windows: true,
        usbHelper: true,
        hasSymbol: (name) => name != missing,
      );
      expect(host.iosUsb, missing == null);
      expect(host.playback, isTrue);
    }
  });

  test('macOS 继续进入原生服务检查', () {
    final host = HostMediaCapabilities.forHost(windows: false);
    expect(host.mirrorBlockReason(ios: false), isNull);
    expect(host.mirrorBlockReason(ios: true), isNull);
    expect(host.recording && host.playback, isTrue);
  });

  test('Windows 托盘资源使用现有多尺寸 ICO，安装在 Flutter 资源复制后', () {
    final icon = File('windows/runner/resources/app_icon.ico')
        .readAsBytesSync();
    expect(icon.take(4), [0, 0, 1, 0]);
    expect(icon[4], greaterThan(1));
    final cmake = File('windows/CMakeLists.txt').readAsStringSync();
    expect(
      cmake.indexOf('runner/resources/app_icon.ico'),
      greaterThan(cmake.indexOf('file(REMOVE_RECURSE')),
    );
    expect(cmake, contains(r'${FLUTTER_ASSET_DIR_NAME}/assets/brand'));
  });
}
