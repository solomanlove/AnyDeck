// 隔离的 go-ios 与 iproxy 模拟程序。只监听回环接口，不转发至真实设备。
import 'dart:convert';
import 'dart:io';

Future<void> main(List<String> args) async {
  final root = File(Platform.resolvedExecutable).parent;
  if (args.first == 'apps') {
    stdout.writeln(
      jsonEncode([
        {
          'CFBundleIdentifier': 'com.anydeck.WebDriverAgentRunner.xctrunner',
          'CFBundleName': 'WDA',
        },
      ]),
    );
    return;
  }
  if (args.first == 'image') {
    stdout.writeln('{}');
    return;
  }
  if (args.length != 6 ||
      args.take(5).join(' ') != '--source 127.0.0.1 --local --udid phone' ||
      !args.last.endsWith(':8100')) {
    exitCode = 1;
    return;
  }
  final port = int.parse(args.last.split(':').first);
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
  await for (final req in server) {
    final path = req.uri.path;
    final body = await utf8.decoder.bind(req).join();
    await File('${root.path}/requests').writeAsString(
      '${jsonEncode([path, body])}\n',
      mode: FileMode.append,
      flush: true,
    );
    final value = switch (path) {
      '/status' => {'ready': true},
      '/session' => {'sessionId': 'phone'},
      '/session/phone/window/size' => {'width': 375, 'height': 667},
      '/session/phone/orientation' => 'PORTRAIT',
      '/session/phone/source' => '<App/>',
      _ => null,
    };
    req.response.headers.contentType = ContentType.json;
    req.response.write(jsonEncode({'value': value}));
    await req.response.close();
  }
}
