import 'dart:async';
import 'dart:io';

import '../process/bounded_process.dart';

/// 仅为更新请求读取 macOS 的 HTTPS 代理。每次检查或重试重新取值，
/// 不修改全局 HttpOverrides、设备代理或局域网服务的网络路径。
Future<String Function(Uri)> loadUpdateProxy(Uri uri) async {
  final environment = Platform.environment;
  var settings = '';
  if (Platform.isMacOS &&
      uri.isScheme('https') &&
      environment['https_proxy'] == null &&
      environment['HTTPS_PROXY'] == null) {
    try {
      final result = await runBoundedProcess('/usr/sbin/scutil', const [
        '--proxy',
      ], timeout: const Duration(seconds: 2));
      if (result.exitCode == 0) settings = result.stdout as String;
    } on IOException {
      // 系统工具或管道不可用时沿用 Dart 的环境代理或直连。
    } on TimeoutException {
      // 探测失败不阻止用户继续检查更新。
    }
  }
  return updateProxyResolver(settings, environment);
}

/// 按每个请求的实际域名判断例外，包含 GitHub 跳转后的附件域名。
/// 只读取顶层 HTTPS 配置，避免误用其他网卡、HTTP 或 SOCKS 的端口。
String Function(Uri) updateProxyResolver(
  String settings,
  Map<String, String> environment,
) {
  String fromEnvironment(Uri uri) =>
      HttpClient.findProxyFromEnvironment(uri, environment: environment);
  final bypass = environment['no_proxy'] ?? environment['NO_PROXY'] ?? '';
  if (bypass.split(',').any((value) => value.trim() == '*')) {
    return (_) => 'DIRECT';
  }
  if (settings.isEmpty ||
      environment['https_proxy'] != null ||
      environment['HTTPS_PROXY'] != null) {
    return fromEnvironment;
  }

  final fields = <String, String>{};
  final exceptions = <RegExp>[];
  final field = RegExp(r'^  (\w+) : (.+)$');
  final exception = RegExp(r'^    \d+ : (.+)$');
  var inExceptions = false;
  for (final line in settings.split('\n')) {
    final entry = field.firstMatch(line);
    if (entry != null) {
      fields[entry[1]!] = entry[2]!.trim();
      inExceptions = entry[1] == 'ExceptionsList';
    } else if (line.trim() == '}') {
      inExceptions = false;
    } else if (inExceptions) {
      final value = exception.firstMatch(line)?[1];
      if (value == null) continue;
      final pattern = value.trim().split('*').map(RegExp.escape).join('.*');
      exceptions.add(RegExp('^$pattern\$', caseSensitive: false));
    }
  }
  final host = fields['HTTPSProxy'] ?? '';
  final port = int.tryParse(fields['HTTPSPort'] ?? '') ?? 0;
  if (fields['HTTPSEnable'] != '1' ||
      port < 1 ||
      port > 65535 ||
      !(RegExp(r'^[a-zA-Z0-9._-]+$').hasMatch(host) ||
          InternetAddress.tryParse(host) != null)) {
    return fromEnvironment;
  }
  // 交给 Dart 同时处理 NO_PROXY，不能把环境变量要求直连的域名送到系统代理。
  final merged = {
    ...environment,
    'https_proxy': host.contains(':') ? '[$host]:$port' : '$host:$port',
  };
  return (uri) {
    if (!uri.isScheme('https')) return fromEnvironment(uri);
    if ((fields['ExcludeSimpleHostnames'] == '1' && !uri.host.contains('.')) ||
        exceptions.any((pattern) => pattern.hasMatch(uri.host))) {
      return 'DIRECT';
    }
    return HttpClient.findProxyFromEnvironment(uri, environment: merged);
  };
}

/// Dart 会把 HttpClient 的连接超时转成 SocketException。
bool isUpdateTimeout(Object error) =>
    error is TimeoutException ||
    (error is SocketException &&
        (error.message.toLowerCase().contains('timed out') ||
            (Platform.isMacOS && error.osError?.errorCode == 60)));
