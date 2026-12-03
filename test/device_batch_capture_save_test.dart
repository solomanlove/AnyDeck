import 'dart:io';

import 'package:any_deck/app/settings/app_settings_controller.dart';
import 'package:any_deck/core/adb/adb_result.dart';
import 'package:any_deck/core/process/host_platform_service.dart';
import 'package:any_deck/features/dashboard_screen.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/controlled_process.dart';
import 'support/device_context_menu_fixture.dart';
import 'support/host_recording_fakes.dart';

/// 记录原生目录选择请求，避免回归时真正打开系统窗口。
class _DirectoryPicker extends FileSelectorPlatform {
  int calls = 0;

  @override
  Future<String?> getDirectoryPath({
    String? initialDirectory,
    String? confirmButtonText,
  }) async {
    calls++;
    return null;
  }
}

/// 用临时目录代替真实系统默认目录，自定义路径仍经宿主服务解析。
class _TestHost extends HostPlatformService {
  _TestHost(this.fallback);
  final Directory fallback;

  @override
  String getSaveDirectory(String configuredPath) {
    final resolved = super.getSaveDirectory(configuredPath);
    return resolved == super.getSaveDirectory('') ? fallback.path : resolved;
  }
}

/// 一台设备支持 ADB 录屏，另一台走电脑录屏。下载时写入可核对的文件内容。
class _RecordingAdb extends DeviceMenuAdb {
  final process = ControlledProcess();
  final pulls = <String>[];
  String get savedPath => pulls.single.replaceFirst(RegExp(r'\.part$'), '');

  @override
  Future<bool> isScreenRecordSupported(String deviceId) async =>
      deviceId == deviceMenuAndroid.id;

  @override
  Future<Process> startScreenRecord(
    String deviceId,
    String remotePath, {
    int timeLimit = 180,
    int? bitRate,
    String? size,
  }) async => process;

  @override
  Future<AdbResult> stopScreenRecord(String deviceId, {String? remotePath}) async {
    process.finish();
    return const AdbResult(exitCode: 0, stdout: '', stderr: '');
  }

  @override
  Future<AdbResult> run(
    List<String> args, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    if (args.length == 5 && args[2] == 'pull') {
      pulls.add(args.last);
      File(args.last).writeAsStringSync('adb recording');
    }
    return super.run(args, timeout: timeout);
  }
}

/// 模拟电脑录屏后端在收尾成功后发布 MP4。
class _FileRecording extends RecordingTestHost {
  _FileRecording(this.path);
  final String path;

  @override
  Future<void> stop() async {
    await super.stop();
    if (stops == 1) File(path).writeAsStringSync('host recording');
  }
}

final _devices = [
  deviceMenuAndroid.copyWith(isChecked: true),
  deviceMenuTarget.copyWith(model: deviceMenuAndroid.model, isChecked: true),
];

Future<void> _tapAction(WidgetTester tester, String action) async {
  final button = find.byKey(Key('deviceBatch-$action'));
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pump();
}

/// 真文件 IO 与 Flutter 的测试时钟分别推进，录制动画期间不等待所有帧静止。
Future<void> _pumpUntil(WidgetTester tester, bool Function() ready) async {
  for (var i = 0; i < 100; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (ready()) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
  }
  expect(ready(), isTrue);
}

Future<void> _enterBatch(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('deviceBatchManage')));
  await tester.pumpAndSettle();
}

void main() {
  late _DirectoryPicker picker;
  late Directory temporary;
  late Directory custom;
  late Directory fallback;

  setUp(() {
    final previous = FileSelectorPlatform.instance;
    picker = _DirectoryPicker();
    FileSelectorPlatform.instance = picker;
    temporary = Directory.systemTemp.createTempSync('anydeck-batch-capture-');
    custom = Directory('${temporary.path}/自定义 目录')..createSync();
    fallback = Directory('${temporary.path}/Downloads')..createSync();
    addTearDown(() {
      FileSelectorPlatform.instance = previous;
      temporary.deleteSync(recursive: true);
    });
  });

  testWidgets('连续批量截图跟随当前保存设置，未设置或目录失效时自动回退', (tester) async {
    await withDeviceMenu(
      tester,
      (fixture) async {
        final settings = fixture.container.read(appSettingsProvider.notifier);
        await _enterBatch(tester);
        for (final (path, destination) in [
          (custom.path, custom),
          ('', fallback),
          ('${temporary.path}/已删除', fallback),
        ]) {
          await settings.setScreenshotSavePath(path, broadcast: false);
          await _tapAction(tester, 'screenshot');
          expect(picker.calls, 0);
          await _pumpUntil(
            tester,
            () => find.textContaining(destination.path).evaluate().length == 2,
          );
          for (final device in _devices) {
            final match = find.textContaining('screenshot_${device.id}_');
            final message = tester.widget<Text>(match).data!;
            final file = File(
              message.substring(message.indexOf(destination.path)),
            );
            expect(file.parent.path, destination.path);
            expect(file.readAsBytesSync(), deviceMenuImage);
          }
          await tester.tap(find.text('关闭'));
          await tester.pumpAndSettle();
        }
        expect(custom.listSync(), hasLength(2));
        expect(fallback.listSync(), hasLength(4));
      },
      devices: _devices,
      hostPlatform: _TestHost(fallback),
    );
  });

  for (final (description, useDefault, failHost) in [
    ('混合批量录屏使用自定义目录，关闭弹窗后保留视频', false, false),
    ('未设置路径时两种批量录屏都使用默认目录', true, false),
    ('电脑录屏收尾失败时仍保存同批的设备录屏', false, true),
  ]) {
    testWidgets(description, (tester) async {
      final adb = _RecordingAdb();
      late _FileRecording host;
      final destination = useDefault ? fallback : custom;
      await withDeviceMenu(
        tester,
        (fixture) async {
          await fixture.container
              .read(appSettingsProvider.notifier)
              .setScreenshotSavePath(
                useDefault ? '' : custom.path,
                broadcast: false,
              );
          await _enterBatch(tester);
          await _tapAction(tester, 'record');
          await _pumpUntil(
            tester,
            () => find.text('正在录制...').evaluate().length == 2,
          );
          await tester.tap(find.text('停止录屏并保存'));
          await _pumpUntil(
            tester,
            () => find.text('录屏已结束').evaluate().isNotEmpty,
          );
          expect(picker.calls, 0);
          expect(File(host.path).parent.path, destination.path);
          expect(File(adb.savedPath).parent.path, destination.path);
          expect(File(adb.pulls.single).existsSync(), isFalse);
          // 弹窗保留每台设备的结果，顶部给每个成功文件提供独立操作。
          expect(find.textContaining(adb.savedPath), findsNWidgets(2));
          expect(find.text('打开文件'), findsNWidgets(failHost ? 1 : 2));
          expect(find.text('打开文件夹'), findsNWidgets(failHost ? 1 : 2));
          if (failHost) {
            expect(find.textContaining('MP4 finalize failed'), findsOneWidget);
            expect(find.textContaining(host.path), findsNothing);
          } else {
            expect(find.textContaining(host.path), findsNWidgets(2));
          }
          await tester.tap(find.text('关闭'));
          await tester.pumpAndSettle();
          expect(find.textContaining(adb.savedPath), findsOneWidget);
          expect(find.text('打开文件'), findsNWidgets(failHost ? 1 : 2));
          expect(File(adb.savedPath).readAsStringSync(), 'adb recording');
          if (failHost) {
            expect(File(host.path).existsSync(), isFalse);
          } else {
            expect(File(host.path).readAsStringSync(), 'host recording');
          }
        },
        devices: _devices,
        adbService: adb,
        hostPlatform: _TestHost(fallback),
        hostRecordingFactory: (_, path) =>
            host = _FileRecording(path)..failStop = failHost,
      );
    });
  }

  testWidgets('批量设备先结束就能打开文件，弹窗关闭时另一台继续保存', (tester) async {
    final adb = _RecordingAdb();
    late _FileRecording host;
    await withDeviceMenu(
      tester,
      (fixture) async {
        await fixture.container.read(appSettingsProvider.notifier)
            .setScreenshotSavePath(custom.path, broadcast: false);
        await _enterBatch(tester);
        await _tapAction(tester, 'record');
        await _pumpUntil(tester, () => find.text('正在录制...').evaluate().length == 2);
        adb.process.finish();
        await _pumpUntil(tester, () => find.text('打开文件').evaluate().isNotEmpty);
        expect(find.textContaining(adb.savedPath), findsNWidgets(2));
        expect(host.stops, 0);
        // 收起批量页时另一台尚在录制，完成写盘后仍向同一窗口发布 MP4。
        final dialog = find.text('停止录屏并保存');
        Navigator.of(tester.element(dialog)).pop();
        await _pumpUntil(tester, () => find.text('打开文件夹').evaluate().length == 2);
        expect(find.textContaining(host.path), findsOneWidget);
        expect(find.textContaining(adb.savedPath), findsOneWidget);
        expect(File(host.path).readAsStringSync(), 'host recording');
        expect(host.stops, 1);
      },
      devices: _devices,
      adbService: adb,
      hostPlatform: _TestHost(fallback),
      hostRecordingFactory: (_, path) => host = _FileRecording(path),
    );
  });

  testWidgets('定时批量截图在弹窗关闭后读取执行时的保存目录', (tester) async {
    await withDeviceMenu(
      tester,
      (fixture) async {
        await _enterBatch(tester);
        await _tapAction(tester, 'schedule');
        await tester.pumpAndSettle();
        await tester.tap(find.text('创建并启动计划'));
        await tester.pumpAndSettle();
        expect(find.text('创建并启动计划'), findsNothing);
        final container = fixture.container;
        expect(
          container.read(scheduledDeviceTasksProvider).single.status,
          'pending',
        );
        await container
            .read(appSettingsProvider.notifier)
            .setScreenshotSavePath(custom.path, broadcast: false);
        await tester.pump(const Duration(minutes: 1, seconds: 1));
        await _pumpUntil(
          tester,
          () =>
              container.read(scheduledDeviceTasksProvider).single.status ==
              'completed',
        );
        expect(picker.calls, 0);
        expect(
          container.read(scheduledDeviceTasksProvider).single.result,
          contains(custom.path),
        );
        final files = custom.listSync().whereType<File>();
        expect(files, hasLength(2));
        for (final file in files) {
          expect(file.readAsBytesSync(), deviceMenuImage);
        }
      },
      devices: _devices,
      hostPlatform: _TestHost(fallback),
    );
  });
}
