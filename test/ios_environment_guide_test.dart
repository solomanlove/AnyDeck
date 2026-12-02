import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/core/environment/connection_environment_service.dart';
import 'package:any_deck/features/devices/widgets/platform_environment_guide_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// 已下载的 go-ios 可以通过设置接入，首次安装则使用上游提供的 npm 命令。
void main() {
  for (final language in ['zh', 'en']) {
    testWidgets('iOS 环境缺失时展示路径设置入口和官方安装命令（$language）', (tester) async {
      tester.view.physicalSize = const Size(850, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            connectionEnvironmentProvider.overrideWith(_MissingIos.new),
          ],
          child: MaterialApp(
            locale: Locale(language),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizationsDelegate(),
              ...GlobalMaterialLocalizations.delegates,
            ],
            home: const PlatformEnvironmentGuideDialog(
              initialPlatform: TargetPlatformType.ios,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final settingsPath = language == 'zh'
          ? '设置 → 核心依赖 → iOS · go-ios'
          : 'Settings → Core dependencies → iOS · go-ios';
      expect(find.textContaining(settingsPath), findsOneWidget);
      expect(find.text('npm install -g go-ios'), findsOneWidget);
    });
  }
}

/// 让弹窗进入与诊断失败相同的状态，避免测试依赖宿主机的 CLI 安装。
class _MissingIos extends ConnectionEnvironmentNotifier {
  @override
  Future<Map<TargetPlatformType, PlatformEnvironmentInfo>> checkAll() async {
    simulateMissing(TargetPlatformType.ios);
    return state;
  }
}
