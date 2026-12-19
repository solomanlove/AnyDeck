// 使用符号替身验证 Linux 的各个功能入口，不访问宿主设备。
import 'package:any_deck/core/scrcpy/host_media_capabilities.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  HostMediaCapabilities host([String? missing]) => HostMediaCapabilities.forHost(
    windows: false,
    linux: true,
    hasSymbol: (name) => !name.startsWith('anydeck_windows_') && name != missing,
  );

  test('Linux 本机组件完整时支持投屏、手机采集、音频和录屏', () {
    final ready = host();
    expect(ready.mirrorBlockReason(ios: false), isNull);
    expect(ready.iosUsb, isFalse);
    expect(ready.capture && ready.playback && ready.recording, isTrue);
  });

  test('Linux 缺少纹理租约时禁止采集与投屏，其他服务独立检查', () {
    for (final name in ['anydeck_acquire_rgba', 'anydeck_release_rgba']) {
      final backend = host(name);
      expect(backend.mirror || backend.capture, isFalse);
      expect(backend.playback && backend.recording, isTrue);
    }
    expect(host('anydeck_clipboard').capture, isFalse);
    expect(host('anydeck_send_control').mirror, isFalse);
    expect(host('anydeck_recording_error').recording, isFalse);
    expect(host('anydeck_start').playback, isFalse);
  });
}
