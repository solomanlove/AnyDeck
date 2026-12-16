import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/features/overview/model/android_version_distribution_data.dart';
import 'package:any_deck/features/overview/model/harmony_version_distribution_data.dart';
import 'package:any_deck/features/overview/model/ios_version_distribution_data.dart';
import 'package:any_deck/features/overview/model/platform_distribution_type.dart';
import 'package:any_deck/features/overview/widget/android_distribution_details_pane.dart';
import 'package:any_deck/features/overview/widget/harmony_distribution_details_pane.dart';
import 'package:any_deck/features/overview/widget/ios_distribution_details_pane.dart';
import 'package:any_deck/features/overview/widget/platform_version_distribution_shell_view.dart';
import 'package:any_deck/features/overview/widget/platform_version_switcher.dart';

void main() {
  group('PlatformVersionDistribution Model Tests', () {
    test('PlatformDistributionType extension returns correct properties', () {
      expect(PlatformDistributionType.android.id, equals('android'));
      expect(PlatformDistributionType.harmony.id, equals('harmony'));
      expect(PlatformDistributionType.ios.id, equals('ios'));

      expect(PlatformDistributionType.android.displayName, equals('Android'));
      expect(PlatformDistributionType.harmony.displayName, equals('HarmonyOS'));
      expect(PlatformDistributionType.ios.displayName, equals('iOS'));

      expect(PlatformDistributionType.android.lastUpdatedDate, isNotEmpty);
      expect(PlatformDistributionType.harmony.lastUpdatedDate, equals('2026-12-01'));
      expect(PlatformDistributionType.ios.lastUpdatedDate, equals('2026-11-30'));

      expect(
        PlatformDistributionType.harmony.localizedFlagNotice('zh'),
        contains('华为官网存量 API 占比'),
      );
      expect(
        PlatformDistributionType.ios.localizedFlagNotice('en'),
        contains('TelemetryDeck'),
      );
    });

    test('HarmonyVersionDistributionData contains full range down to 1.0', () {
      expect(HarmonyVersionDistributionData.items.isNotEmpty, isTrue);
      final latest = HarmonyVersionDistributionData.items.first;
      expect(latest.version, 'SDK 26.0.1');
      expect(latest.api, '26.0.1');
      expect(latest.release, '2026-11-30');
      expect(latest.share, '—');
      expect(latest.cover, '—');
      expect(latest.apiNum, equals(26));
      expect(latest.muteFlag, equals('NEW'));
      expect(latest.buildProfileConfig, contains('"runtimeOS": "HarmonyOS"'));
      expect(latest.buildProfileConfig, contains('"targetSdkVersion": "26.0.1"'));

      // 验证历史版本覆盖到 1.0
      expect(HarmonyVersionDistributionData.historyItems.isNotEmpty, isTrue);
      final firstHist = HarmonyVersionDistributionData.historyItems.last;
      expect(firstHist.version, equals('HarmonyOS 1.0'));
      expect(firstHist.shareStatus, equals('已归零'));
    });

    test('华为存量样本按 API 分组累计，未单列的 SDK 不分摊占比', () {
      final devices = HarmonyVersionDistributionData.items.skip(1);
      expect(devices.first.version, '7.0.0');
      expect(devices.first.api, '26.0.0');
      expect(devices.first.target, '26.0.0');
      expect(devices.first.share, '89.20%');
      var total = 0.0;
      for (final item in devices) {
        total += double.parse(item.share.replaceAll('%', ''));
        expect(item.cover, '${total.toStringAsFixed(2)}%');
      }
      expect(total, closeTo(100, 0.001));
    });

    test('IosVersionDistributionData contains full range down to 1.0', () {
      expect(IosVersionDistributionData.items.isNotEmpty, isTrue);
      final latest = IosVersionDistributionData.items.first;
      expect(latest.version, equals('27'));
      expect(latest.badgeText, equals('最新'));
      expect(latest.minor, '27.3');
      expect(latest.date, '2026-12-14');
      final matrix = {for (final entry in latest.matrix) entry.key: entry.value};
      expect(matrix['Xcode'], '27.3 (27C47)');
      expect(matrix['SDK'], 'iOS 27.3');
      expect(matrix['Beta'], contains('27.4 Beta'));
      expect(latest.sampleDate, '2026-11-30');
      expect(latest.populationKey, 'iosSamplePhonesAndTablets');
      expect(latest.share, '60.67%');
      final official = IosVersionDistributionData.items.skip(1);
      expect(official.map((item) => item.share), ['79%', '14%', '7%']);
      for (final item in official) {
        expect(item.populationKey, 'iosSampleAllIphones');
        expect(item.sampleDate, '2026-06-07');
      }

      // 验证历史版本覆盖到 1.0
      expect(IosVersionDistributionData.historyItems.isNotEmpty, isTrue);
      final firstHist = IosVersionDistributionData.historyItems.last;
      expect(firstHist.version, equals('1.0'));
      expect(firstHist.status, equals('已 EOL'));
    });
  });

  group('PlatformVersionSwitcher Widget Tests', () {
    testWidgets('PlatformVersionSwitcher renders 3 platforms and fires callback',
        (tester) async {
      PlatformDistributionType selected = PlatformDistributionType.android;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                return PlatformVersionSwitcher(
                  selectedPlatform: selected,
                  onPlatformChanged: (newPlat) {
                    setState(() => selected = newPlat);
                  },
                );
              },
            ),
          ),
        ),
      );

      // 应当渲染三大平台名称
      expect(find.text('Android'), findsOneWidget);
      expect(find.text('HarmonyOS'), findsOneWidget);
      expect(find.text('iOS'), findsOneWidget);

      // 点击 HarmonyOS
      await tester.tap(find.text('HarmonyOS'));
      await tester.pumpAndSettle();
      expect(selected, equals(PlatformDistributionType.harmony));

      // 点击 iOS
      await tester.tap(find.text('iOS'));
      await tester.pumpAndSettle();
      expect(selected, equals(PlatformDistributionType.ios));
    });

    testWidgets('PlatformVersionDistributionShellView renders and switches tabs',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        const MaterialApp(
          locale: Locale('zh'),
          localizationsDelegates: [
            AppLocalizationsDelegate(),
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SizedBox(
              width: 980,
              height: 640,
              child: PlatformVersionDistributionShellView(
                initialPlatform: PlatformDistributionType.harmony,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 检查当前显示 HarmonyOS
      expect(find.text('HarmonyOS SDK 26.0.1（当前最新）'), findsOneWidget);

      // 点击 iOS 切换到 iOS 视图
      await tester.tap(find.text('iOS'));
      await tester.pumpAndSettle();

      // 检查当前显示 iOS 27
      expect(find.text('iOS 27'), findsWidgets);
    });
  });

  group('Details Pane Copy & Selection Tests', () {
    testWidgets('AndroidDistributionDetailsPane supports SelectionArea and copy buttons',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      String? copiedText;
      String? openedUrl;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copiedText = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      final item = AndroidVersionDistributionData.findItem('12');

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: const [
            AppLocalizationsDelegate(),
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SizedBox(
              width: 600,
              height: 700,
              child: AndroidDistributionDetailsPane(
                item: item,
                onOpenUrl: (url) => openedUrl = url,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // 验证外层包裹了 SelectionArea
      expect(find.byType(SelectionArea), findsOneWidget);

      // 验证存在“复制适配要求”按钮
      final copyImpactBtn = find.byTooltip('复制适配要求');
      expect(copyImpactBtn, findsOneWidget);

      await tester.tap(copyImpactBtn);
      await tester.pump();

      expect(copiedText, contains('【Android 12 开发影响与适配要求】'));
      expect(copiedText, contains('SplashScreen'));

      // 验证存在“复制 URL 地址”按钮
      final copyUrlBtn = find.byTooltip('复制 URL 地址');
      expect(copyUrlBtn, findsOneWidget);

      await tester.tap(copyUrlBtn, warnIfMissed: false);
      await tester.pump();

      expect(copiedText, equals(item.summaryUrl));
      await _tapOfficialLink(tester, item.summaryUrl!);
      expect(openedUrl, item.summaryUrl);
    });

    testWidgets('HarmonyDistributionDetailsPane supports SelectionArea and copy buttons',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      String? copiedText;
      String? openedUrl;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copiedText = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      final item = HarmonyVersionDistributionData.items.first;

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: const [
            AppLocalizationsDelegate(),
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SizedBox(
              width: 600,
              height: 700,
              child: HarmonyDistributionDetailsPane(
                item: item,
                onOpenUrl: (url) => openedUrl = url,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // 验证包裹了 SelectionArea
      expect(find.byType(SelectionArea), findsOneWidget);

      // 验证存在“复制开发影响与适配要求”按钮
      final copyImpactBtn = find.byTooltip('复制开发影响与适配要求');
      expect(copyImpactBtn, findsOneWidget);

      await tester.tap(copyImpactBtn);
      await tester.pump();

      expect(copiedText, contains('【HarmonyOS SDK 26.0.1 开发影响与适配要求】'));
      expect(copiedText, contains('增量开发套件'));

      // 验证存在“复制 URL 地址”按钮
      final copyUrlBtn = find.byTooltip('复制 URL 地址');
      await tester.scrollUntilVisible(
        copyUrlBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(copyUrlBtn, findsOneWidget);

      await tester.tap(copyUrlBtn);
      await tester.pump();

      expect(copiedText, equals(item.link));
      await _tapOfficialLink(tester, item.link);
      expect(openedUrl, item.link);
    });

    testWidgets('IosDistributionDetailsPane supports SelectionArea and copy buttons',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      String? copiedText;
      String? openedUrl;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copiedText = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      final item = IosVersionDistributionData.items.first;

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: const [
            AppLocalizationsDelegate(),
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SizedBox(
              width: 600,
              height: 700,
              child: IosDistributionDetailsPane(
                item: item,
                onOpenUrl: (url) => openedUrl = url,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // 验证包裹了 SelectionArea
      expect(find.byType(SelectionArea), findsOneWidget);

      // 验证存在“复制编译与适配要求”按钮
      final copyImpactBtn = find.byTooltip('复制编译与适配要求');
      expect(copyImpactBtn, findsOneWidget);

      await tester.tap(copyImpactBtn);
      await tester.pump();

      expect(copiedText, contains('【iOS 27 编译与适配要求】'));
      expect(copiedText, contains('Xcode 27.3'));

      // 验证存在“复制 URL 地址”按钮
      final copyUrlBtn = find.byTooltip('复制 URL 地址');
      await tester.scrollUntilVisible(
        copyUrlBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(copyUrlBtn, findsOneWidget);

      await tester.tap(copyUrlBtn);
      await tester.pump();

      expect(copiedText, equals(item.link));
      await _tapOfficialLink(tester, item.link);
      expect(openedUrl, item.link);
    });
  });
}

/// 检查官方链接的最终文字装饰，并从可见文本触发跳转。
Future<void> _tapOfficialLink(WidgetTester tester, String url) async {
  final link = find.text(url, findRichText: true);
  await tester.ensureVisible(link);
  await tester.pumpAndSettle();
  final decoration = tester.widget<RichText>(link).text.style?.decoration;
  expect(decoration?.contains(TextDecoration.underline) ?? false, isFalse);
  await tester.tap(link);
  await tester.pump();
}
