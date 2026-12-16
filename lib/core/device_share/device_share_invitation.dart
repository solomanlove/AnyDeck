import 'dart:io';
import 'dart:math';
import 'dart:convert';

/// 分享凭据：包含连接地址、证书 SHA-256、随机令牌和可选的历史重连标识。
class DeviceShareInvitation {
  const DeviceShareInvitation({
    required this.host,
    required this.port,
    required this.fingerprint,
    required this.token,
    required this.name,
    this.isHarmony = false,
    this.resumable = false,
    this.expiresAt,
  });

  final String host;
  final int port;
  final String fingerprint;
  final String token;
  final String name;
  final bool isHarmony;
  final bool resumable;
  final DateTime? expiresAt;

  /// 地址可通过局域网发现更新；身份与访问凭据始终保持固定。
  DeviceShareInvitation at(String host, int port, {DateTime? expiresAt}) =>
      DeviceShareInvitation(
        host: host,
        port: port,
        fingerprint: fingerprint,
        token: token,
        name: name,
        isHarmony: isHarmony,
        resumable: resumable,
        expiresAt: expiresAt ?? this.expiresAt,
      );

  static String createToken() {
    final random = Random.secure();
    return base64Url
        .encode(List.generate(32, (_) => random.nextInt(256)))
        .replaceAll('=', '');
  }

  String encode() => Uri(
    scheme: 'anydeck-share',
    host: host,
    port: port,
    queryParameters: {
      'v': isHarmony ? '2' : '1',
      'fp': fingerprint,
      'key': token,
      'name': name,
      if (resumable) 'resume': '1',
      if (expiresAt != null) 'exp': '${expiresAt!.millisecondsSinceEpoch}',
    },
  ).toString();

  /// 仅接受数值 IPv4，防止分享码被当作 URL 请求、Shell 参数或任意协议执行。
  factory DeviceShareInvitation.parse(String input) {
    if (input.length > 2048) throw const FormatException('Invalid share code');
    final uri = Uri.parse(input.trim());
    final address = InternetAddress.tryParse(uri.host);
    final args = uri.queryParameters;
    if (uri.scheme != 'anydeck-share' ||
        uri.userInfo.isNotEmpty ||
        uri.path.isNotEmpty ||
        uri.fragment.isNotEmpty ||
        !uri.hasPort ||
        uri.port < 1 ||
        uri.port > 65535 ||
        address == null ||
        address.type != InternetAddressType.IPv4 ||
        address.rawAddress[0] == 0 ||
        address.rawAddress[0] >= 224 ||
        (args['v'] != '1' && args['v'] != '2') ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(args['fp'] ?? '') ||
        !RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(args['key'] ?? '') ||
        (args['name']?.length ?? 0) > 120 ||
        (args.containsKey('resume') && args['resume'] != '1') ||
        (args.containsKey('exp') && int.tryParse(args['exp']!) == null) ||
        uri.queryParametersAll.values.any((values) => values.length != 1)) {
      throw const FormatException('Invalid share code');
    }
    return DeviceShareInvitation(
      host: uri.host,
      port: uri.port,
      fingerprint: args['fp']!,
      token: args['key']!,
      isHarmony: args['v'] == '2',
      name: args['name'] ?? (args['v'] == '2' ? 'HarmonyOS' : 'Android'),
      resumable: args['resume'] == '1',
      expiresAt: args['exp'] == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(
              int.parse(args['exp']!),
              isUtc: true,
            ),
    );
  }
}
