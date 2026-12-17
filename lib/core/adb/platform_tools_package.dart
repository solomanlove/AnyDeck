/// 仅使用固定的 HTTPS 入口，下载源名称由界面按语言显示。
enum PlatformToolsSource {
  googleChina('https://googledownloads.cn/android/repository'),
  tencent('https://mirrors.cloud.tencent.com/AndroidSDK'),
  googleGlobal('https://dl.google.com/android/repository');

  const PlatformToolsSource(this.root);
  final String root;
}

/// 同一平台的三个地址共享一份可信摘要，禁止从下载镜像临时获取校验值。
class PlatformToolsPackage {
  const PlatformToolsPackage({
    required this.sources,
    required this.size,
    required this.sha256,
  });

  final Map<PlatformToolsSource, Uri> sources;
  final int size;
  final String sha256;

  /// 按 Google repository2-3.xml 的 channel-0 确认稳定版，SHA-256 取自官方原包。
  factory PlatformToolsPackage.forSystem(String os) {
    const version = '37.0.3';
    final (suffix, size, digest) = switch (os) {
      'macos' => (
        'darwin',
        16597626,
        'df21339b9371fef9b19264404338dc686f59a88a1dce634b963da344909001d6',
      ),
      'windows' => (
        'win',
        8188601,
        '89d108360a3bf2924d3bea837239edaccc22fd6ff5befd3787c4348a9fe4f09d',
      ),
      'linux' => (
        'linux',
        9571024,
        '214548146cadb2ca3508143d8a1d4be4c59de5bb837253e3ede89ed74cf450d1',
      ),
      _ => throw UnsupportedError(os),
    };
    return PlatformToolsPackage(
      sources: {
        for (final source in PlatformToolsSource.values)
          source: Uri.parse(
            '${source.root}/platform-tools_r$version-$suffix.zip',
          ),
      },
      size: size,
      sha256: digest,
    );
  }
}

/// 单个下载源的即时快照。切源后重新计量，校验期间不沿用下载速度。
class PlatformToolsProgress {
  const PlatformToolsProgress(
    this.source,
    this.received,
    this.total,
    this.bytesPerSecond,
  );

  final PlatformToolsSource source;
  final int received;
  final int total;
  final int bytesPerSecond;
  bool get verifying => received == total;
}
