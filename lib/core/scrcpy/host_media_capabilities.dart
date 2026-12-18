import 'dart:io';

/// 各窗口使用相同的宿主能力边界。外部 scrcpy 不能替代内嵌纹理和音频会话。
class HostMediaCapabilities {
  const HostMediaCapabilities({
    required this.mirror,
    required this.iosUsb,
    required this.playback,
    required this.recording,
  });

  final bool mirror;
  final bool iosUsb;
  final bool playback;
  final bool recording;

  static final current = HostMediaCapabilities.forHost(
    windows: Platform.isWindows,
  );

  /// 非 Windows 平台保留各原生服务已有的二次检查。
  factory HostMediaCapabilities.forHost({required bool windows}) {
    return HostMediaCapabilities(
      mirror: !windows,
      iosUsb: !windows,
      playback: !windows,
      recording: !windows,
    );
  }

  String? mirrorBlockReason({required bool ios}) {
    if (ios) return iosUsb ? null : 'iosUsbMacOnly';
    return mirror ? null : 'mirrorHostUnavailable';
  }
}
