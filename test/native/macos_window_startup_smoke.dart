import 'dart:async';
import 'dart:io';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/widgets.dart';
import 'package:window_manager/window_manager.dart';

/// AnyDeck macOS 原生启动回归。使用真实 Runner，不启动设备服务。
/// 通过 test/native/run_macos_window_startup.sh 同时检查 Flutter CLI 的前台请求。
Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await _checkStartup(args).timeout(const Duration(seconds: 15));
  } catch (error, stack) {
    stderr.writeln('$error\n$stack');
    exit(1);
  }
}

const _channel = WindowMethodChannel(
  'any_deck/window_startup_test',
  mode: ChannelMode.unidirectional,
);

Future<void> _checkStartup(List<String> args) async {
  // 创建其他窗口前必须收到当前引擎注册时的通知，不能用后续广播掩盖丢失。
  await onWindowsChanged.first.timeout(
    const Duration(seconds: 5),
    onTimeout: () => throw TimeoutException('未收到首次 onWindowsChanged'),
  );
  final current = await WindowController.fromCurrentEngine();
  if (args.firstOrNull == 'multi_window') {
    await _channel.invokeMethod<void>('ready', current.windowId);
    return;
  }

  await windowManager.ensureInitialized();
  if ((await WindowController.getAll()).single.windowId != current.windowId) {
    throw StateError('主窗口 ID 不匹配');
  }

  // 模拟 Flutter CLI 在应用首帧之前请求前台，不能提前露出空窗口。
  await _reopen();
  if (await windowManager.isVisible()) throw StateError('主窗口在首帧前显示');

  runApp(const SizedBox.shrink());
  await WidgetsBinding.instance.endOfFrame;
  await windowManager.show();
  await windowManager.focus();
  if (!await windowManager.isVisible()) throw StateError('主窗口未显示');
  await windowManager.hide();
  if (await windowManager.isVisible()) throw StateError('主窗口未隐藏');
  await _reopen();
  while (!await windowManager.isVisible()) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }

  // 子窗口沿用插件启动流程，验证新引擎也能回传它实际获得的动态 ID。
  final ready = Completer<String>();
  await _channel.setMethodCallHandler((call) async {
    if (call.method == 'ready') ready.complete(call.arguments as String);
  });
  final child = await WindowController.create(
    const WindowConfiguration(arguments: 'startup_test'),
  );
  if (await ready.future != child.windowId ||
      child.windowId == current.windowId) {
    throw StateError('子窗口 ID 不匹配');
  }
  stdout.writeln('AnyDeck macOS 窗口启动回归通过');
  exit(0);
}

/// 只打开当前测试包，避免按应用名匹配到已安装的 AnyDeck。
Future<void> _reopen() async {
  final app = File(Platform.resolvedExecutable).parent.parent.parent;
  if (!app.path.endsWith('.app')) throw StateError('请在 macOS Runner 中运行');
  final process = await Process.start('/usr/bin/open', [
    app.path,
  ], mode: ProcessStartMode.inheritStdio);
  final code = await process.exitCode.timeout(
    const Duration(seconds: 5),
    onTimeout: () {
      process.kill();
      throw TimeoutException('open 未返回');
    },
  );
  if (code != 0) throw StateError('open 返回 $code');
}
