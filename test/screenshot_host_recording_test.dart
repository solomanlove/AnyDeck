import 'dart:async';
import 'dart:io';

import 'package:any_deck/app/settings/app_settings_controller.dart';
import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/app/widget/recording_saved_notifications.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:any_deck/core/scrcpy/host_recording_backend.dart';
import 'package:any_deck/core/scrcpy/screen_record_provider.dart';
import 'package:any_deck/features/screenshot/controller/screenshot_record_runner.dart';
import 'package:any_deck/features/screenshot/model/screenshot_state.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/host_recording_fakes.dart';

void main() {
  late Directory directory;
  late RecordingTestHost host;
  late ProviderContainer container;
  late List<ScreenRecordPhase> phases;
  late Provider<ScreenshotRecordRunner> runnerProvider;

  setUp(() {
    directory = Directory.systemTemp.createTempSync(
      'anydeck-screenshot-record-',
    );
    host = RecordingTestHost();
    phases = [];
    runnerProvider = Provider((ref) {
      final runner = ScreenshotRecordRunner(
        deviceId: 'fixture',
        ref: ref,
        onPhaseChanged: phases.add,
        onDurationChanged: (_) {},
      );
      ref.onDispose(runner.dispose);
      return runner;
    });
    container = ProviderContainer(
      overrides: [
        appSettingsProvider.overrideWith(
          () => RecordingTestSettings(directory.path, true),
        ),
        adbServiceProvider.overrideWithValue(RecordingTestAdb()),
        deviceRegistryProvider.overrideWith(RecordingTestRegistry.new),
        hostRecordingFactoryProvider.overrideWithValue((_, _) => host),
      ],
    );
  });
  tearDown(() {
    container.dispose();
    directory.deleteSync(recursive: true);
  });

  Future<BuildContext> contextFor(WidgetTester tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: const [AppLocalizationsDelegate()],
          builder: (_, child) => RecordingSavedNotifications(child: child!),
          home: Scaffold(
            body: Builder(
              builder: (value) {
                context = value;
                return const SizedBox();
              },
            ),
          ),
        ),
      ),
    );
    return context;
  }

  testWidgets('截图页面等待内置录制收尾后才提示保存成功', (tester) async {
    final context = await contextFor(tester);
    final runner = container.read(runnerProvider);
    await tester.runAsync(() => runner.startRecording(context: context));
    expect(phases, [ScreenRecordPhase.starting, ScreenRecordPhase.recording]);
    await tester.runAsync(() => runner.stopRecording(context: context));
    await tester.pump();
    expect(
      phases,
      containsAllInOrder([
        ScreenRecordPhase.stopping,
        ScreenRecordPhase.saving,
        ScreenRecordPhase.idle,
      ]),
    );
    expect(host.stops, 1);
    expect(find.textContaining('screenrecord_fixture_'), findsOneWidget);
    expect(find.text('Open file'), findsOneWidget);
    expect(find.text('Open folder'), findsOneWidget);
  });

  for (final leavePage in [false, true]) {
    testWidgets(leavePage ? '关闭正在录屏的截图页后窗口仍收到文件' : '电脑录屏自行结束只发布一次文件提示', (
      tester,
    ) async {
      final context = await contextFor(tester);
      final runner = container.read(runnerProvider);
      await tester.runAsync(() => runner.startRecording(context: context));
      await tester.runAsync(() async {
        final saved = Completer<void>();
        final subscription = container.listen(savedRecordingsProvider, (
          _,
          paths,
        ) {
          if (paths.isNotEmpty && !saved.isCompleted) saved.complete();
        });
        try {
          if (leavePage) {
            runner.dispose();
          } else {
            host.exit.complete(null);
          }
          await saved.future.timeout(const Duration(seconds: 3));
        } finally {
          subscription.close();
        }
      });
      await tester.pumpAndSettle();
      expect(host.stops, 1);
      expect(container.read(savedRecordingsProvider), hasLength(1));
      expect(find.text('Open file'), findsOneWidget);
    });
  }

  testWidgets('截图页提示已有设备录屏并保留原会话', (tester) async {
    final context = await contextFor(tester);
    final active = container.read(screenRecordProvider('fixture').notifier);
    await tester.runAsync(active.start);
    await container.read(runnerProvider).startRecording(context: context);
    await tester.pump();
    expect(find.textContaining('already in progress'), findsOneWidget);
    expect(host.starts, 1);
    expect(phases, isEmpty);
    expect(container.read(screenRecordProvider('fixture')).isCapturing, isTrue);
    await tester.runAsync(active.stop);
  });

  testWidgets('MP4 收尾失败提示错误，不显示成功路径', (tester) async {
    host.failStop = true;
    final context = await contextFor(tester);
    final runner = container.read(runnerProvider);
    await tester.runAsync(() => runner.startRecording(context: context));
    await tester.runAsync(() => runner.stopRecording(context: context));
    await tester.pump();
    expect(phases.last, ScreenRecordPhase.idle);
    expect(find.textContaining('MP4 finalize failed'), findsOneWidget);
    expect(find.textContaining('screenrecord_fixture_'), findsNothing);
    expect(find.text('Open file'), findsNothing);
  });

  testWidgets('启动中关闭页面会取消会话，迟到完成不回调 UI', (tester) async {
    final context = await contextFor(tester);
    final runner = container.read(runnerProvider);
    await tester.runAsync(() async {
      host.starting = Completer<void>();
      final starting = runner.startRecording(context: context);
      await host.entered.future.timeout(const Duration(seconds: 3));
      runner.dispose();
      final previous = List<ScreenRecordPhase>.of(phases);
      host.starting!.complete();
      await starting;
      expect(phases, previous);
      expect(host.cancellations, 1);
    });
  });
}
