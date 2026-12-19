import 'dart:io';

import 'rust_device_bridge.dart';

/// 各窗口使用相同的宿主能力边界。外部 scrcpy 不能替代内嵌纹理和音频会话。
class HostMediaCapabilities {
  const HostMediaCapabilities({
    required this.mirror,
    required this.iosUsb,
    required this.playback,
    required this.recording,
    required this.capture,
  });

  final bool mirror;
  final bool iosUsb;
  final bool playback;
  final bool recording;
  final bool capture;

  static final current = HostMediaCapabilities.forHost(
    windows: Platform.isWindows,
    linux: Platform.isLinux,
    usbHelper: Platform.isWindows && File(
      '${File(Platform.resolvedExecutable).parent.path}/anydeck-ios-usb.exe',
    ).existsSync(),
    hasSymbol: _hasMediaSymbol,
  );

  /// 设置、诊断和采集会话必须使用同一套宿主能力判断。
  static bool get supportsDeviceCapture =>
      Platform.isMacOS || ((Platform.isWindows || Platform.isLinux) && current.capture);

  static bool _hasMediaSymbol(String name) {
    try {
      return RustDeviceBridge.instance.library.providesSymbol(name);
    } catch (_) {
      // 缺少动态库或系统媒体组件时仍允许打开其他设备工具。
      return false;
    }
  }

  /// Linux 和 Windows 检查随包动态库，macOS 保留原生服务的二次检查。
  factory HostMediaCapabilities.forHost({
    required bool windows,
    bool linux = false,
    bool usbHelper = false,
    bool Function(String)? hasSymbol,
  }) {
    bool all(List<String> names) => hasSymbol != null && names.every(hasSymbol);
    final bundled = windows || linux;
    final lifecycle =
        bundled &&
        all(const [
          'anydeck_status',
          'anydeck_stop',
          'anydeck_release',
          'anydeck_alloc',
          'anydeck_free',
          'anydeck_mute',
        ]);
    final textures =
        lifecycle &&
        all([
          if (linux) ...[
            'anydeck_acquire_rgba',
            'anydeck_release_rgba',
          ] else ...[
            'anydeck_windows_acquire',
            'anydeck_windows_drop_frame',
            'anydeck_windows_listen',
          ],
          'anydeck_decoded_frames',
          'anydeck_video_size',
        ]);
    return HostMediaCapabilities(
      mirror:
          !bundled ||
          (textures &&
              all(const [
                'anydeck_start_mirror',
                'anydeck_send_control',
                'anydeck_mirror_health',
              ])),
      iosUsb: !bundled ||
          (windows && usbHelper && textures && all(const [
            'anydeck_windows_ios_start',
            'anydeck_windows_ios_volume',
            'anydeck_windows_ios_record',
          ])),
      playback: !bundled || (lifecycle && all(const ['anydeck_start'])),
      recording:
          !bundled ||
          (lifecycle &&
              all(const [
                'anydeck_start_recording',
                'anydeck_recording_error',
              ])),
      capture:
          !bundled ||
          (textures &&
              all(const [
                'anydeck_start',
                'anydeck_revision',
                'anydeck_refresh',
                'anydeck_clipboard',
              ])),
    );
  }

  String? mirrorBlockReason({required bool ios}) {
    if (ios) return iosUsb ? null : 'iosUsbMacOnly';
    return mirror ? null : 'mirrorHostUnavailable';
  }
}
