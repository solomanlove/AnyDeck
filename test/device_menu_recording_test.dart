// 从设备管理的真实菜单启停录屏。采集后端使用替身，文件仅写入测试目录。
import 'dart:async';
import 'dart:io';

import 'package:any_deck/app/settings/app_settings_controller.dart';
import 'package:any_deck/app/theme/app_theme.dart';
import 'package:any_deck/core/adb/adb_result.dart';
import 'package:any_deck/core/process/host_platform_service.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:any_deck/core/scrcpy/screen_record_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/controlled_process.dart';
import 'support/device_context_menu_fixture.dart';
import 'support/host_recording_fakes.dart';

const _ok = AdbResult(exitCode: 0, stdout: '', stderr: '');

class _Adb extends DeviceMenuAdb {
  final starts = <(String, String)>[];
  final stops = <(String, String?)>[];
  final pulls = <List<String>>[];
  final deletes = <String>[];
  final processes = <String, ControlledProcess>{};
  Completer<void>? pullGate;
  bool failPull = false;

  @override
  Future<bool> isScreenRecordSupported(String deviceId) async => true;

  @override
  Future<Process> startScreenRecord(
    String deviceId,
    String remotePath, {
    int timeLimit = 180,
    int? bitRate,
    String? size,
  }) async {
    starts.add((deviceId, remotePath));
    return processes[deviceId] = ControlledProcess();
  }

  @override
  Future<AdbResult> stopScreenRecord(
    String deviceId, {
    String? remotePath,
  }) async {
    stops.add((deviceId, remotePath));
    processes[deviceId]!.finish();
    return _ok;
  }

  @override
  Future<AdbResult> run(
    List<String> args, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    if (args.length == 5 && args[2] == 'pull') {
      pulls.add(args);
      File(args.last).writeAsStringSync('recording ${args[1]}');
      await pullGate?.future;
      if (failPull) {
        return const AdbResult(
          exitCode: 1,
          stdout: '',
          stderr: 'transfer failed',
        );
      }
    }
    return super.run(args, timeout: timeout);
  }

  @override
  Future<AdbResult> shellArgs(
    String deviceId,
    List<String> args, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    if (args.firstOrNull == 'rm') deletes.add(args.last);
    return super.shellArgs(deviceId, args, timeout: timeout);
  }
}

class _Hdc extends DeviceMenuHdc {
  final starts = <(String, String)>[];
  final stops = <String>[];
  final receives = <(String, String)>[];

  @override
  Future<AdbResult> startScreenRecord(String deviceId, String fileName) async {
    starts.add((deviceId, fileName));
    return _ok;
  }

  @override
  Future<AdbResult> stopScreenRecord(String deviceId) async {
    stops.add(deviceId);
    return _ok;
  }

  @override
  Future<void> receiveScreenRecord(
    String deviceId,
    String fileName,
    String localPath,
  ) async {
    receives.add((deviceId, fileName));
    File(localPath).writeAsStringSync('HarmonyOS recording');
  }
}

/// 自定义路径仍由实际宿主服务解析，系统下载目录替换为测试目录。
class _Host extends HostPlatformService {
  _Host(this.downloads);
  final Directory downloads;

  @override
  String getSaveDirectory(String configuredPath) {
    final path = super.getSaveDirectory(configuredPath);
    return path == super.getSaveDirectory('') ? downloads.path : path;
  }
}

/// 模拟电脑录屏引擎，只有完成收尾后目标 MP4 才可见。
class _SavingRecording extends RecordingTestHost {
  _SavingRecording(this.path);
  final String path;

  @override
  Future<void> stop() async {
    await super.stop();
    await File(path).writeAsString('host recording');
  }
}

Finder get _button => find.byKey(const Key('deviceMenu-record'));

Future<void> _until(WidgetTester tester, bool Function() ready) async {
  for (var i = 0; i < 120; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (ready()) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
  }
  expect(ready(), isTrue);
}

Future<void> _start(
  WidgetTester tester,
  DeviceMenuFixture fixture,
  RegisteredDevice device,
) async {
  await fixture.openMenu(tester, device);
  await tester.tap(_button);
  await _until(
    tester,
    () => fixture.container.read(screenRecordProvider(device.id)).isCapturing,
  );
  await tester.pump();
}

void main() {
  testWidgets('设备墙原位显示红色计时，切换列表后停止同一设备并自动保存', (tester) async {
    final adb = _Adb();
    final target = deviceMenuTarget;
    await withDeviceMenu(
      tester,
      (fixture) async {
        await _start(tester, fixture, target);
        expect(adb.starts.single.$1, target.id);
        await tester.pump(const Duration(seconds: 2));
        final elapsed = find.text('录屏 00:02');
        expect(elapsed, findsOneWidget);
        final red = buildAppTheme(Brightness.light).colorScheme.error;
        expect(tester.widget<Text>(elapsed).style?.color, red);
        final badge = find.text('录屏中');
        expect(tester.widget<Text>(badge).style?.color, red);
        expect(
          find.descendant(
            of: find.byKey(ValueKey('device-wall-${target.id}')),
            matching: badge,
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(ValueKey('device-wall-${deviceMenuAndroid.id}')),
            matching: badge,
          ),
          findsNothing,
        );

        await fixture.closeMenu(tester);
        await tester.tap(find.byKey(const Key('deviceView-list')));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(ValueKey('device-row-${target.id}')),
            matching: badge,
          ),
          findsOneWidget,
        );
        await fixture.openMenu(tester, target);
        expect(find.byTooltip('停止录屏'), findsOneWidget);
        adb.pullGate = Completer<void>();
        await tester.tap(_button);
        await _until(tester, () => adb.pulls.isNotEmpty);
        await tester.pump();
        expect(tester.getSemantics(_button), isSemantics(isEnabled: false));
        expect(find.text('正在保存录屏…'), findsOneWidget);
        expect(badge, findsNothing);
        // 在下载完成前关闭菜单，仍应在后台发布文件并提示最终位置。
        await fixture.closeMenu(tester);
        adb.pullGate!.complete();
        await _until(
          tester,
          () => find.textContaining('录屏已保存到').evaluate().isNotEmpty,
        );
        final saved = fixture.host.directory
            .listSync()
            .whereType<File>()
            .single;
        expect(saved.path, endsWith('.mp4'));
        expect(saved.readAsStringSync(), 'recording ${target.id}');
        expect(find.textContaining(saved.path), findsOneWidget);
        expect(find.text('打开文件'), findsOneWidget);
        expect(find.text('打开文件夹'), findsOneWidget);
        expect(adb.stops.single, adb.starts.single);
        expect(adb.deletes, [adb.starts.single.$2]);
      },
      devices: [deviceMenuAndroid, target],
      adbService: adb,
    );
  });

  testWidgets('HarmonyOS 英文暗色菜单经 HDC 结束录制并回退到默认目录', (tester) async {
    final hdc = _Hdc();
    final adb = _Adb();
    final downloads = Directory.systemTemp.createTempSync(
      'anydeck-record-downloads-',
    );
    addTearDown(() => downloads.deleteSync(recursive: true));
    await withDeviceMenu(
      tester,
      (fixture) async {
        await fixture.container
            .read(appSettingsProvider.notifier)
            .setScreenshotSavePath(
              '${downloads.path}/missing',
              broadcast: false,
            );
        await _start(tester, fixture, deviceMenuHarmony);
        await tester.pump(const Duration(seconds: 1));
        final elapsed = find.text('Recording 00:01');
        expect(
          tester.widget<Text>(elapsed).style?.color,
          buildAppTheme(Brightness.dark).colorScheme.error,
        );
        await tester.tap(_button);
        await _until(
          tester,
          () => find
              .textContaining('Screen record saved to')
              .evaluate()
              .isNotEmpty,
        );
        expect(hdc.stops, [deviceMenuHarmony.id]);
        expect(hdc.receives, hdc.starts);
        expect(hdc.starts.single.$1, deviceMenuHarmony.id);
        expect(adb.starts, isEmpty);
        final saved = downloads.listSync().whereType<File>().single;
        expect(saved.path, endsWith('.mp4'));
        expect(saved.readAsStringSync(), 'HarmonyOS recording');
        expect(find.text('Record Screen'), findsOneWidget);
        expect(find.text('Open file'), findsOneWidget);
        expect(find.text('Open folder'), findsOneWidget);
      },
      devices: [deviceMenuHarmony],
      hdcService: hdc,
      adbService: adb,
      hostPlatform: _Host(downloads),
      language: 'en',
      brightness: Brightness.dark,
    );
  });

  testWidgets('Android 到达系统录制时限自行退出后仍自动保存一次', (tester) async {
    final adb = _Adb();
    await withDeviceMenu(
      tester,
      (fixture) async {
        await _start(tester, fixture, deviceMenuAndroid);
        await fixture.closeMenu(tester);
        fixture.router.go('/devices/${deviceMenuAndroid.id}/apps');
        await tester.pumpAndSettle();
        adb.processes[deviceMenuAndroid.id]!.finish();
        await _until(
          tester,
          () => find.textContaining('录屏已保存到').evaluate().isNotEmpty,
        );
        final file = fixture.host.directory.listSync().whereType<File>().single;
        expect(file.readAsStringSync(), 'recording ${deviceMenuAndroid.id}');
        expect(adb.pulls, hasLength(1));
        expect(adb.stops, isEmpty);
        expect(find.text('录屏中'), findsNothing);
        expect(find.text('打开文件'), findsOneWidget);
      },
      devices: [deviceMenuAndroid],
      adbService: adb,
    );
  });

  testWidgets('Android 电脑录屏在后端写完默认目录的 MP4 后才提示保存', (tester) async {
    final downloads = Directory.systemTemp.createTempSync(
      'anydeck-host-downloads-',
    );
    addTearDown(() => downloads.deleteSync(recursive: true));
    late _SavingRecording host;
    await withDeviceMenu(
      tester,
      (fixture) async {
        await fixture.container
            .read(appSettingsProvider.notifier)
            .setScreenshotSavePath('', broadcast: false);
        await _start(tester, fixture, deviceMenuAndroid);
        host.stopping = Completer<void>();
        await tester.tap(_button);
        await _until(tester, () => find.text('正在保存录屏…').evaluate().isNotEmpty);
        expect(find.textContaining('录屏已保存到'), findsNothing);
        expect(find.text('打开文件'), findsNothing);
        host.stopping!.complete();
        await _until(
          tester,
          () => find.textContaining(host.path).evaluate().isNotEmpty,
        );
        final saved = File(host.path);
        expect(saved.parent.path, downloads.path);
        expect(saved.readAsStringSync(), 'host recording');
      },
      devices: [deviceMenuAndroid],
      hostPlatform: _Host(downloads),
      hostRecordingFactory: (_, path) => host = _SavingRecording(path),
    );
  });

  testWidgets('两台 Android 同时录制，停止其中一台不影响另一台', (tester) async {
    final adb = _Adb();
    await withDeviceMenu(
      tester,
      (fixture) async {
        await _start(tester, fixture, deviceMenuAndroid);
        await fixture.closeMenu(tester);
        await _start(tester, fixture, deviceMenuTarget);
        expect(find.text('录屏中'), findsNWidgets(2));
        await tester.tap(_button);
        await _until(
          tester,
          () => find.textContaining('录屏已保存到').evaluate().isNotEmpty,
        );
        final first = fixture.container.read(
          screenRecordProvider(deviceMenuAndroid.id),
        );
        expect(first.isCapturing, isTrue);
        expect(adb.stops.map((s) => s.$1), [deviceMenuTarget.id]);
        expect(find.text('录屏中'), findsOneWidget);
        await fixture.closeMenu(tester);
        await fixture.openMenu(tester, deviceMenuAndroid);
        await tester.tap(_button);
        await _until(
          tester,
          () =>
              fixture.host.directory
                  .listSync()
                  .where((f) => f.path.endsWith('.mp4'))
                  .length ==
              2,
        );
      },
      devices: [deviceMenuAndroid, deviceMenuTarget],
      adbService: adb,
    );
  });

  testWidgets('批量录屏跳过已有的单设备会话', (tester) async {
    final adb = _Adb();
    await withDeviceMenu(
      tester,
      (fixture) async {
        await _start(tester, fixture, deviceMenuAndroid);
        await fixture.closeMenu(tester);
        await tester.tap(find.byKey(const Key('deviceBatchManage')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('deviceBatch-record')));
        await tester.pumpAndSettle();
        expect(find.text('设备已有录屏任务'), findsOneWidget);
        expect(adb.starts, hasLength(1));
        expect(adb.stops, isEmpty);
        expect(
          fixture.container
              .read(screenRecordProvider(deviceMenuAndroid.id))
              .isCapturing,
          isTrue,
        );
      },
      devices: [deviceMenuAndroid.copyWith(isChecked: true)],
      adbService: adb,
    );
  });

  testWidgets('拉取失败时保留设备原片、清理本地半成品并恢复录屏入口', (tester) async {
    final adb = _Adb()..failPull = true;
    await withDeviceMenu(
      tester,
      (fixture) async {
        await _start(tester, fixture, deviceMenuAndroid);
        await tester.tap(_button);
        await _until(
          tester,
          () => find.textContaining('transfer failed').evaluate().isNotEmpty,
        );
        expect(adb.deletes, isEmpty);
        expect(fixture.host.directory.listSync(), isEmpty);
        expect(find.text('录屏中'), findsNothing);
        expect(find.text('录屏'), findsOneWidget);
        expect(tester.getSemantics(_button), isSemantics(isEnabled: true));
      },
      devices: [deviceMenuAndroid],
      adbService: adb,
    );
  });

  testWidgets('电脑录屏后台断线后清除标识并反馈错误', (tester) async {
    final host = RecordingTestHost()..starting = Completer<void>();
    await withDeviceMenu(
      tester,
      (fixture) async {
        await fixture.openMenu(tester, deviceMenuAndroid);
        await tester.tap(_button);
        await _until(tester, () => host.starts == 1);
        expect(find.text('正在启动录屏…'), findsOneWidget);
        expect(tester.getSemantics(_button), isSemantics(isEnabled: false));
        host.starting!.complete();
        await _until(tester, () => find.text('录屏中').evaluate().isNotEmpty);
        host.exit.complete('device disconnected');
        await _until(
          tester,
          () =>
              find.textContaining('device disconnected').evaluate().isNotEmpty,
        );
        expect(find.text('录屏中'), findsNothing);
        expect(find.text('录屏'), findsOneWidget);
      },
      devices: [deviceMenuAndroid],
      hostRecordingFactory: (_, _) => host,
    );
  });

  testWidgets('已展开的录屏菜单会随设备断线禁用启动', (tester) async {
    final adb = _Adb();
    await withDeviceMenu(
      tester,
      (fixture) async {
        await fixture.openMenu(tester, deviceMenuAndroid);
        fixture.registry.disconnect(deviceMenuAndroid.id);
        await tester.pumpAndSettle();
        expect(tester.getSemantics(_button), isSemantics(isEnabled: false));
        expect(adb.starts, isEmpty);
      },
      devices: [deviceMenuAndroid],
      adbService: adb,
    );
  });
}
