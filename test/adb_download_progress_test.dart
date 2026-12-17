import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/core/adb/adb_environment_service.dart';
import 'package:any_deck/core/adb/platform_tools_package.dart';
import 'package:any_deck/core/environment/connection_environment_service.dart';
import 'package:any_deck/features/devices/widgets/adb_environment_dialog.dart';
import 'package:any_deck/features/devices/widgets/platform_environment_guide_dialog.dart';
import 'package:any_deck/features/devices/widgets/quick_start_guide.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// 直接驱动安装状态，不启动真实下载或外部 CLI。
class _Download extends AdbEnvironmentNotifier {
  @override
  AdbEnvironmentInfo build() =>
      const AdbEnvironmentInfo(status: AdbEnvironmentStatus.downloading);

  void show(PlatformToolsSource source, int received, int speed) {
    state = AdbEnvironmentInfo(
      status: AdbEnvironmentStatus.downloading,
      transfer: PlatformToolsProgress(source, received, 1000, speed),
      downloadProgress: received / 1000,
    );
  }

  void extract() {
    state = const AdbEnvironmentInfo(status: AdbEnvironmentStatus.extracting);
  }
}

class _Tools extends ConnectionEnvironmentNotifier {
  @override
  Future<Map<TargetPlatformType, PlatformEnvironmentInfo>> checkAll() async =>
      state;
}

void main() {
  for (final language in ['zh', 'en']) {
    final zh = language == 'zh';
    final pages = <String, Widget>{
      '安装弹窗': const AdbEnvironmentDialog(),
      '多端引导': const PlatformEnvironmentGuideDialog(
        initialPlatform: TargetPlatformType.android,
      ),
      '快速上手': Scaffold(
        body: SingleChildScrollView(
          child: QuickStartGuide(
            onRefresh: (_) async {},
            onWireless: (_) {},
            onClose: () {},
          ),
        ),
      ),
    };
    for (final entry in pages.entries) {
      testWidgets('${entry.key}按阶段显示测速、下载源、即时速度及校验（$language）', (tester) async {
        tester.view.physicalSize = const Size(560, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final notifier = _Download();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              adbEnvironmentProvider.overrideWith(() => notifier),
              connectionEnvironmentProvider.overrideWith(_Tools.new),
            ],
            child: MaterialApp(
              locale: Locale(language),
              theme: zh ? ThemeData.light() : ThemeData.dark(),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizationsDelegate(),
                ...GlobalMaterialLocalizations.delegates,
              ],
              home: entry.value,
            ),
          ),
        );
        await tester.pump();
        expect(
          find.textContaining(zh ? '正在选择最快' : 'Finding the fastest'),
          findsOneWidget,
        );
        expect(await notifier.downloadAndInstall(), isFalse);
        notifier.show(PlatformToolsSource.tencent, 500, 2 * 1024 * 1024);
        await tester.pump();
        expect(
          find.textContaining(zh ? '腾讯云镜像' : 'Tencent Cloud'),
          findsOneWidget,
        );
        expect(find.textContaining('2.0 MiB/s'), findsOneWidget);
        expect(find.textContaining('50%'), findsOneWidget);
        notifier.show(PlatformToolsSource.googleChina, 0, 0);
        await tester.pump();
        expect(
          find.textContaining(zh ? 'Google 中国' : 'Google China'),
          findsOneWidget,
        );
        expect(find.textContaining('2.0 MiB/s'), findsNothing);
        notifier.show(PlatformToolsSource.googleGlobal, 1000, 0);
        await tester.pump();
        expect(find.textContaining('SHA-256'), findsOneWidget);
        expect(find.textContaining('B/s'), findsNothing);
        notifier.extract();
        await tester.pump();
        expect(find.textContaining(zh ? '正在解压' : 'Extracting'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
