import 'dart:async';

import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/app/theme/app_theme.dart';
import 'package:any_deck/app/widget/app_toast.dart';
import 'package:any_deck/app/window/mirror/widget/mirror_app_quick_actions_dialog.dart';
import 'package:any_deck/core/adb/adb_result.dart';
import 'package:any_deck/core/apps/adb_package.dart';
import 'package:any_deck/core/apps/app_data_backup_service.dart';
import 'package:any_deck/core/apps/app_data_progress.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:any_deck/core/scrcpy/fusion_mode_preference.dart';
import 'package:any_deck/features/apps/controller/app_data_action.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_adb_service.dart';

const _package = AdbPackage(name: 'com.example.app', label: 'Fixture');

/// 系统文件框在快捷菜单卸载后才返回，覆盖真实桌面操作的时序。
class _Picker extends FileSelectorPlatform {
  late final directory = Completer<String?>();
  XFile? file;
  List<String>? extensions;

  @override
  Future<String?> getDirectoryPath({
    String? initialDirectory,
    String? confirmButtonText,
  }) => directory.future;

  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async {
    extensions = acceptedTypeGroups?.single.extensions;
    return file;
  }
}

/// 手动发送进度和最终结果，保证 Widget 测试不会执行真实恢复。
class _Service extends AppDataBackupService {
  _Service() : super(FakeAdbService());

  final pending = Completer<AdbResult>();
  late AppDataProgressCallback report;
  final calls = <List<String>>[];

  @override
  Future<AdbResult> backupData(
    String deviceId,
    String packageName,
    String directory, {
    String? displayName,
    String? versionName,
    AppDataProgressCallback? onProgress,
  }) {
    calls.add([deviceId, packageName, directory, displayName!]);
    report = onProgress!;
    return pending.future;
  }

  @override
  Future<AdbResult> restoreData(
    String deviceId,
    String packageName,
    String localPath, {
    AppDataProgressCallback? onProgress,
  }) {
    calls.add([deviceId, packageName, localPath]);
    report = onProgress!;
    return pending.future;
  }
}

/// 挂载实际投屏快捷菜单或窄窗下的共享恢复入口。
Future<_Service> _mount(WidgetTester tester, {bool mirror = false}) async {
  tester.view.physicalSize = Size(mirror ? 1000 : 350, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final service = _Service();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appDataBackupServiceProvider.overrideWithValue(service),
        deviceFusionModeProvider('phone').overrideWith(
          (ref) async => const FusionModeStatus(FusionModeState.disabled),
        ),
      ],
      child: MaterialApp(
        theme: buildAppTheme(mirror ? Brightness.light : Brightness.dark),
        locale: Locale(mirror ? 'zh' : 'en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizationsDelegate(),
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () {
                if (mirror) {
                  showMirrorAppQuickActionsDialog(
                    context: context,
                    ref: ref,
                    deviceId: 'phone',
                    package: _package,
                  );
                } else {
                  runAppDataAction(
                    context,
                    service: service,
                    deviceId: 'phone',
                    package: _package,
                    restore: true,
                  );
                }
              },
              child: const Text('Start'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Start'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  return service;
}

LinearProgressIndicator _bar(WidgetTester tester) => tester
    .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator));

void main() {
  late _Picker picker;

  setUp(() {
    final previous = FileSelectorPlatform.instance;
    picker = _Picker();
    FileSelectorPlatform.instance = picker;
    addTearDown(() {
      AppToast.dismiss();
      FileSelectorPlatform.instance = previous;
    });
  });

  testWidgets('投屏菜单关闭后仍能备份，显示已传字节和结果路径', (tester) async {
    final service = await _mount(tester, mirror: true);
    await tester.tap(find.widgetWithText(ChoiceChip, '扩展工具'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('备份应用数据'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(service.calls, isEmpty);

    picker.directory.complete('/backup');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(service.calls, [
      ['phone', _package.name, '/backup', 'Fixture'],
    ]);
    expect(find.text('正在检查设备…'), findsOneWidget);
    service.report(const AppDataProgress(AppDataStage.legacy));
    await tester.pump();
    expect(find.textContaining('手机端确认'), findsOneWidget);
    service.report(
      const AppDataProgress(AppDataStage.backupStream, transferredBytes: 4096),
    );
    await tester.pump();
    expect(_bar(tester).value, isNull);
    expect(find.text('已传输 4.0 KiB'), findsOneWidget);
    expect(find.textContaining('%'), findsNothing);
    service.pending.complete(
      const AdbResult(exitCode: 0, stdout: '/backup/fixture.tar', stderr: ''),
    );
    await tester.pumpAndSettle();
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.textContaining('/backup/fixture.tar'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('英文暗色窄窗显示真实比例，阻止误关，收尾后才提示成功', (tester) async {
    picker.file = XFile('/data.tar');
    final service = await _mount(tester);
    expect(picker.extensions, ['ab', 'tar']);
    expect(service.calls, [
      ['phone', _package.name, '/data.tar'],
    ]);
    expect(find.text('Restore app data'), findsOneWidget);
    service.report(
      const AppDataProgress(
        AppDataStage.restoreStream,
        transferredBytes: 1024,
        totalBytes: 4096,
      ),
    );
    await tester.pump();
    expect(_bar(tester).value, 0.25);
    expect(find.text('25%  ·  1.0 KiB / 4.0 KiB'), findsOneWidget);
    await tester.tapAt(const Offset(8, 8));
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byType(AlertDialog), findsOneWidget);
    service.report(
      const AppDataProgress(
        AppDataStage.finishing,
        transferredBytes: 4096,
        totalBytes: 4096,
      ),
    );
    await tester.pump();
    expect(_bar(tester).value, isNull);
    expect(find.text('Waiting for the operation to finish…'), findsOneWidget);
    expect(find.text('App data restored'), findsNothing);
    service.pending.complete(
      const AdbResult(exitCode: 0, stdout: '', stderr: ''),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('App data restored'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('取消文件选择时不启动任务或显示进度', (tester) async {
    final service = await _mount(tester);
    expect(service.calls, isEmpty);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('ADB 返回失败时只关闭进度框，保留上层弹窗', (tester) async {
    picker.file = XFile('/data.tar');
    final service = await _mount(tester);
    unawaited(
      showDialog<void>(
        context: tester.element(find.byType(AlertDialog)),
        builder: (_) => const AlertDialog(title: Text('Other dialog')),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    service.pending.complete(
      const AdbResult(exitCode: 1, stdout: '', stderr: 'denied'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Other dialog'), findsOneWidget);
    expect(
      find.textContaining('Failed to restore app data: denied'),
      findsOneWidget,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('回退时清空传输比例，异常后关闭进度框并显示错误', (tester) async {
    picker.file = XFile('/data.tar');
    final service = await _mount(tester);
    service.report(
      const AppDataProgress(
        AppDataStage.restoreStream,
        transferredBytes: 2048,
        totalBytes: 4096,
      ),
    );
    await tester.pump();
    expect(_bar(tester).value, 0.5);
    service.report(const AppDataProgress(AppDataStage.rootUpload));
    await tester.pump();
    expect(find.text('Uploading the backup…'), findsOneWidget);
    expect(_bar(tester).value, isNull);
    service.pending.completeError(StateError('offline'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.textContaining('Failed to restore app data'), findsOneWidget);
    expect(find.textContaining('offline'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });
}
