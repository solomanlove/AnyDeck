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
    usbHelper: Platform.isWindows && File(
      '${File(Platform.resolvedExecutable).parent.path}/anydeck-ios-usb.exe',
    ).existsSync(),
    hasSymbol: _hasWindowsSymbol,
  );

  static bool _hasWindowsSymbol(String name) {
    try {
      return RustDeviceBridge.instance.library.providesSymbol(name);
    } catch (_) {
      // 缺少 DLL 或系统媒体组件时仍允许打开其他设备工具。
      return false;
    }
  }

  /// 非 Windows 平台保留各原生服务已有的二次检查。
  factory HostMediaCapabilities.forHost({
    required bool windows,
    bool usbHelper = false,
    bool Function(String)? hasSymbol,
  }) {
    bool all(List<String> names) => hasSymbol != null && names.every(hasSymbol);
    final lifecycle =
        windows &&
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
        all(const [
          'anydeck_windows_acquire',
          'anydeck_windows_drop_frame',
          'anydeck_windows_listen',
          'anydeck_decoded_frames',
          'anydeck_video_size',
        ]);
    return HostMediaCapabilities(
      mirror:
          !windows ||
          (textures &&
              all(const [
                'anydeck_start_mirror',
                'anydeck_send_control',
                'anydeck_mirror_health',
              ])),
      iosUsb: !windows ||
          (usbHelper && textures && all(const [
            'anydeck_windows_ios_start',
            'anydeck_windows_ios_volume',
            'anydeck_windows_ios_record',
          ])),
      playback: !windows || (lifecycle && all(const ['anydeck_start'])),
      recording:
          !windows ||
          (lifecycle &&
              all(const [
                'anydeck_start_recording',
                'anydeck_recording_error',
              ])),
      capture:
          !windows ||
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
