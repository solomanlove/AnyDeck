import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:pub_semver/pub_semver.dart';

/// GitHub 最新稳定版及适合当前进程架构的安装包。
class AnyDeckRelease {
  const AnyDeckRelease._(this.version, this.installer);

  static const _repository = '/solomanlove/AnyDeck';
  static final latestPage = Uri.https(
    'github.com',
    '$_repository/releases/latest',
  );
  final Version version;
  final Uri? installer;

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
    final client = HttpClient();
    try {
      return await _fetch(
        client,
        abi ?? Abi.current(),
      ).timeout(const Duration(seconds: 15));
    } finally {
      client.close(force: true);
    }
  }

  static Future<AnyDeckRelease> _fetch(HttpClient client, Abi abi) async {
    final request = await client.getUrl(
      Uri.https('api.github.com', '/repos$_repository/releases/latest'),
    );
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

  /// 只采用当前 Release 已上传、且下载地址属于本仓库的对应架构 DMG。
  factory AnyDeckRelease.fromJson(Map<String, dynamic> data, Abi abi) {
    final tag = data['tag_name'] as String;
    final nameWithoutPrefix = tag.startsWith('v') ? tag.substring(1) : tag;
    final version = Version.parse(nameWithoutPrefix.split('+').first);
    final name = switch (abi) {
      Abi.macosArm64 => 'AnyDeck-macOS-arm64.dmg',
      Abi.macosX64 => 'AnyDeck-macOS-x86_64.dmg',
      _ => null,
    };
    if (name != null) {
      final expected = Uri.https(
        'github.com',
        '$_repository/releases/download/$tag/$name',
      );
      for (final asset in (data['assets'] as List).whereType<Map>()) {
        if (asset['name'] == name &&
            asset['browser_download_url'] == expected.toString()) {
          return AnyDeckRelease._(version, expected);
        }
      }
    }
    return AnyDeckRelease._(version, null);
  }
}
