import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:pub_semver/pub_semver.dart';

import 'update_http_client.dart';

/// GitHub 最新稳定版及适合当前进程架构的安装包。
class AnyDeckRelease {
  const AnyDeckRelease._(
    this.version,
    this.installer,
    this.archive,
    this.notes,
  );

  static const _repository = '/solomanlove/AnyDeck';
  static final latestPage = Uri.https(
    'github.com',
    '$_repository/releases/latest',
  );
  final Version version;
  final String notes;
  final Uri? installer;
  final UpdateArchive? archive;

  static const _setup = 'AnyDeck-Windows-x64-Setup.exe';
  bool get isWindowsSetup => installer?.pathSegments.last == _setup;

  /// 比较用户可见的版本号；同一版本的构建序号不触发更新。
  int? compareToInstalled(String installed) {
    try {
      return version.compareTo(Version.parse(installed.split('+').first));
    } on FormatException {
      return null;
    }
  }

  /// 查询设置页使用的公开 Release。超时或关闭连接后不会留下后台请求。
  static Future<AnyDeckRelease> latest({Abi? abi}) async {
    final uri = Uri.https(
      'api.github.com',
      '/repos$_repository/releases/latest',
    );
    final proxy = await loadUpdateProxy(uri);
    final client = HttpClient()..findProxy = proxy;
    try {
      return await _fetch(
        client,
        uri,
        abi ?? Abi.current(),
      ).timeout(const Duration(seconds: 15));
    } finally {
      client.close(force: true);
    }
  }

  static Future<AnyDeckRelease> _fetch(
    HttpClient client,
    Uri uri,
    Abi abi,
  ) async {
    final request = await client.getUrl(uri);
    request.headers.set(
      HttpHeaders.acceptHeader,
      'application/vnd.github+json',
    );
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('GitHub Releases HTTP ${response.statusCode}');
    }
    final data = jsonDecode(await response.transform(utf8.decoder).join());
    return AnyDeckRelease.fromJson(data as Map<String, dynamic>, abi);
  }

  /// 仅接受本仓库当前 Tag 的附件；自动更新还要求 GitHub 提供大小与 SHA-256。
  factory AnyDeckRelease.fromJson(Map<String, dynamic> data, Abi abi) {
    final tag = data['tag_name'] as String;
    final nameWithoutPrefix = tag.startsWith('v') ? tag.substring(1) : tag;
    final version = Version.parse(nameWithoutPrefix.split('+').first);
    final arch = switch (abi) {
      Abi.macosArm64 => 'arm64',
      Abi.macosX64 => 'x86_64',
      _ => null,
    };
    Uri? installer;
    UpdateArchive? archive;
    // 正式版发布脚本将带构建号的内部产物重命名为固定的 Setup 文件名。
    if (abi == Abi.windowsX64 &&
        tag == 'v$version' &&
        !version.isPreRelease &&
        data['draft'] != true &&
        data['prerelease'] != true) {
      final expected = Uri.https(
        'github.com',
        '$_repository/releases/download/$tag/$_setup',
      );
      for (final asset in (data['assets'] as List).whereType<Map>()) {
        if (asset['name'] != _setup ||
            asset['browser_download_url'] != expected.toString()) {
          continue;
        }
        installer = expected;
        archive = UpdateArchive.verified(expected, asset);
        break;
      }
    } else if (arch != null) {
      final base = 'AnyDeck-macOS-$arch';
      for (final asset in (data['assets'] as List).whereType<Map>()) {
        final name = asset['name'];
        if (name != '$base.dmg' && name != '$base.zip') continue;
        final uri = Uri.https(
          'github.com',
          '$_repository/releases/download/$tag/$name',
        );
        if (asset['browser_download_url'] != uri.toString()) continue;
        if (name == '$base.dmg') {
          installer = uri;
        } else {
          archive = UpdateArchive.verified(uri, asset) ?? archive;
        }
      }
    }
    return AnyDeckRelease._(
      version,
      installer,
      archive,
      (data['body'] as String? ?? '').trim(),
    );
  }
}

/// 来自 GitHub Release 元数据的安装包完整性凭据。
class UpdateArchive {
  const UpdateArchive(this.uri, this.size, this.digest);
  final Uri uri;
  final int size;
  final String digest;

  String get cacheName =>
      uri.pathSegments.last == AnyDeckRelease._setup ? 'update.exe' : 'update.zip';

  static UpdateArchive? verified(Uri uri, Map asset) {
    final digest = asset['digest'];
    final size = asset['size'];
    if (digest is String &&
        RegExp(r'^sha256:[0-9a-f]{64}$').hasMatch(digest) &&
        size is int &&
        size > 0) {
      return UpdateArchive(uri, size, digest.substring(7));
    }
    return null;
  }
}
