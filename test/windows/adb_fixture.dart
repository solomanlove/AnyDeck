// 跨平台 ADB 进程替身，仅识别测试设备和固定命令，永不访问真实 ADB 或设备。
import 'dart:convert';
import 'dart:io';

const serial = 'ANYDECK-TEST-01';
const endpoint = '192.0.2.19:5555';
const remote = '/sdcard/AnyDeck 文档.bin';
const recording = '/sdcard/anydeck_test.mp4';
const png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';

Never reject(List<String> args) {
  stderr.writeln('Unexpected arguments: ${jsonEncode(args)}');
  exit(42);
}

Future<void> main(List<String> args) async {
  // 所有状态跟随临时可执行文件隔离，避免污染工作目录。
  final root = File(Platform.resolvedExecutable).parent.path;
  File state(String name) => File('$root/$name');
  final link = state('connected');
  final transfer = state('payload');
  final video = state('clip');
  stdout.encoding = utf8;
  switch (args) {
    case ['devices', '-l']:
      stdout.write(
        'List of devices attached\r\n'
        '$serial device model:AnyDeck_Test transport_id:3\r\n'
        'untrusted unauthorized transport_id:4\r\n'
        'missing offline transport_id:5\r\n',
      );
    case ['connect', endpoint]:
      link.createSync();
    case ['disconnect', endpoint]:
      link.deleteSync();
    case ['-s', endpoint, 'get-state']:
      stdout.writeln(link.existsSync() ? 'device' : 'offline');
    case ['-s', endpoint, 'shell', 'getprop', 'ro.serialno']:
      stdout.writeln(serial);
    case ['-s', serial, 'install', '-r', final path]:
      if (!File(path).existsSync() ||
          File(path).readAsStringSync() != 'test apk') {
        reject(args);
      }
      state('installed').createSync();
      stdout.writeln('Success');
    case ['-s', serial, 'uninstall', 'org.anydeck.fixture']:
      state('installed').deleteSync();
      stdout.writeln('Success');
    case ['-s', serial, 'push', final local, remote]:
      File(local).copySync(transfer.path);
    case ['-s', serial, 'pull', final source, final local]:
      final file = switch (source) {
        remote => transfer,
        recording => video,
        _ => reject(args),
      };
      file.copySync(local);
    case ['-s', serial, 'shell', 'dumpsys', 'display']:
      stdout.writeln('no display id');
    case ['-s', serial, 'exec-out', 'screencap', '-p']:
      stdout.add(base64Decode(png));
    case ['-s', serial, 'shell', 'which screenrecord']:
      stdout.writeln('/system/bin/screenrecord');
    case [
      '-s',
      serial,
      'shell',
      'screenrecord',
      '--time-limit',
      '12',
      recording,
    ]:
      state('running').createSync();
      for (var i = 0; i < 500 && !state('stop').existsSync(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      if (!state('stop').existsSync()) reject(args);
      video.writeAsBytesSync([0, 1, 2, 255]);
    case ['-s', serial, 'shell', final cmd]
        when cmd.contains("grep -Fxq -- '$recording'") &&
            cmd.contains('kill -2'):
      state('stop').createSync();
    case ['-s', serial, 'shell', 'ps', '-A', '-o', 'PID,NAME']:
      stdout.writeln('312 org.anydeck.fixture');
    case ['-s', serial, 'logcat', '-v', 'threadtime']:
      stdout.write('12-18 12:34:56.789   312   315 I AnyDeck: 日志就绪\r\n');
      await stdout.flush();
      await Future<void>.delayed(const Duration(seconds: 10));
    case ['-s', serial, 'shell', '-tt']:
      await for (final line
          in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
        if (line != 'echo AnyDeck') reject(args);
        stdout.write('AnyDeck 终端回显\r\n');
        await stdout.flush();
      }
    default:
      reject(args);
  }
}
