import 'dart:async';
import 'dart:io';

import 'package:any_deck/core/update/update_http_client.dart';
import 'package:flutter_test/flutter_test.dart';

/// 固定系统代理快照，测试无需修改宿主机网络或访问 GitHub。
const _settings = '''
<dictionary> {
  ExceptionsList : <array> {
    0 : *.example.com
    1 : localhost
  }
  ExcludeSimpleHostnames : 1
  HTTPEnable : 1
  HTTPPort : 8080
  HTTPProxy : 127.0.0.1
  HTTPSEnable : 1
  HTTPSPort : 6152
  HTTPSProxy : 127.0.0.1
  SOCKSEnable : 1
  SOCKSPort : 6153
  SOCKSProxy : 127.0.0.1
  __SCOPED__ : <dictionary> {
    en0 : <dictionary> {
      HTTPSPort : 9999
    }
  }
}
''';

void main() {
  final github = Uri.https('github.com', '/');
  final api = Uri.https('api.github.com', '/');
  final cdn = Uri.https('release-assets.githubusercontent.com', '/');

  test('版本查询、ZIP 和重定向域名均使用顶层 HTTPS 代理', () {
    final resolve = updateProxyResolver(_settings, {});
    for (final uri in [api, github, cdn]) {
      expect(resolve(uri), 'PROXY 127.0.0.1:6152');
    }
    expect(resolve(Uri.http('127.0.0.1', '/')), 'DIRECT');
    expect(resolve(Uri.https('internal', '/')), 'DIRECT');
    expect(resolve(Uri.https('a.example.com', '/')), 'DIRECT');
    expect(
      resolve(Uri.https('a.example.com.org', '/')),
      'PROXY 127.0.0.1:6152',
    );
  });

  test('域名例外只作用于命中该规则的请求', () {
    final resolve = updateProxyResolver(
      _settings.replaceFirst('*.example.com', '*.githubusercontent.com'),
      {'NO_PROXY': 'api.github.com'},
    );
    expect(resolve(api), 'DIRECT');
    expect(resolve(github), 'PROXY 127.0.0.1:6152');
    expect(resolve(cdn), 'DIRECT');
    expect(updateProxyResolver(_settings, {'no_proxy': '*'})(github), 'DIRECT');
  });

  test('显式环境代理优先，保留 NO_PROXY 的直连语义', () {
    for (final key in ['HTTPS_PROXY', 'https_proxy']) {
      final resolve = updateProxyResolver(_settings, {
        key: 'http://proxy.example.org:8888',
        'no_proxy': 'github.com',
      });
      expect(resolve(github), 'DIRECT');
      expect(resolve(cdn), 'PROXY proxy.example.org:8888');
    }
  });

  test('系统代理关闭、不可读或值无效时直连，不混用其他端口', () {
    for (final settings in [
      '',
      _settings.replaceFirst('HTTPSEnable : 1', 'HTTPSEnable : 0'),
      _settings.replaceFirst('6152', '0'),
      _settings.replaceFirst('6152', '65536'),
      _settings.replaceFirst(
        'HTTPSProxy : 127.0.0.1',
        'HTTPSProxy : x; DIRECT',
      ),
    ]) {
      expect(updateProxyResolver(settings, {})(github), 'DIRECT');
    }
  });

  test('连接超时和等待响应超时都标记为超时，拒绝连接不误报', () {
    expect(isUpdateTimeout(TimeoutException('headers')), isTrue);
    expect(
      isUpdateTimeout(
        const SocketException('HTTP connection timed out after 0:00:15'),
      ),
      isTrue,
    );
    expect(
      isUpdateTimeout(const SocketException('Connection refused')),
      isFalse,
    );
  });
}
