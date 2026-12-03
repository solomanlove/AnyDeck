import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/app/widget/app_detail_layout.dart';
import 'package:any_deck/core/apk/apk_window_client.dart';
import 'package:any_deck/core/apk/local_apk_info.dart';
import 'package:any_deck/core/apps/app_detail_version.dart';
import 'package:any_deck/features/apk/apk_details_page.dart';
import 'package:any_deck/features/apk/widgets/apk_detail_list.dart';

import 'support/search_field_expectations.dart';

void main() {
  test('版本行保留已有前缀并兼容不完整的版本信息', () {
    for (final (name, code, expected) in [
      (' v6.2.0 ', ' 91 ', 'v6.2.0（91）'),
      ('V6.2.0', null, 'v6.2.0'),
      ('6.2.0', 'null', 'v6.2.0'),
      (null, '91', '91'),
      ('null', '0', '-'),
      ('', null, '-'),
    ]) {
      expect(formatAppDetailVersion(name, code, missing: '-'), expected);
    }
  });

  for (final dark in [false, true]) {
    testWidgets('离线详情可用，安装禁用，SDK 标签准确；dark=$dark', (tester) async {
      tester.view.physicalSize = const Size(1120, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const path = '/tmp/example.apk';
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localApkProvider(path).overrideWith(
              (ref) async => LocalApkInfo({
                'packageName': 'example.app',
                'label': 'Example',
                'icon':
                    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
                'versionName': '1.0',
                'versionCode': '1',
                'minSdk': '23',
                'targetSdk': '34',
                if (dark) 'maxSdk': '35',
                'size': 1234,
                'permissions': [
                  {'name': 'android.permission.CAMERA'},
                ],
              }),
            ),
            apkDevicesProvider(
              'main',
            ).overrideWith((ref) => Stream.value({'devices': <dynamic>[]})),
          ],
          child: MaterialApp(
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizationsDelegate(),
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            theme: ThemeData(
              brightness: dark ? Brightness.dark : Brightness.light,
            ),
            home: const ApkDetailsPage(path: path, mainWindowId: 'main'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AppDetailView), findsOneWidget);
      expect(find.byType(AppDetailSummaryPanel), findsOneWidget);
      final detailView = tester.widget<AppDetailView>(
        find.byType(AppDetailView),
      );
      expect(detailView.data.name, 'Example');
      expect(detailView.data.logo.image, isA<MemoryImage>());
      expect(detailView.data.tabs, hasLength(10));
      expect(find.byKey(const ValueKey('app-detail-logo')), findsOneWidget);
      expect(find.text('Example'), findsOneWidget);
      expect(find.text('v1.0（1）'), findsOneWidget);
      expect(find.byIcon(CupertinoIcons.arrow_2_circlepath), findsOneWidget);
      final split = tester.widget<AppDetailSplitView>(
        find.byType(AppDetailSplitView),
      );
      expect(split.summaryBackground, Color(dark ? 0xff161c2b : 0xfffcfdfe));
      expect(find.text('Minimum supported OS version'), findsOneWidget);
      expect(find.text('Target OS version'), findsOneWidget);
      expect(
        find.text('Maximum supported OS version'),
        dark ? findsOneWidget : findsNothing,
      );
      if (dark) expect(find.text('Android 15 (API 35)'), findsOneWidget);
      final install = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Install / Replace'),
      );
      expect(install.onPressed, isNull);
      expect(tester.takeException(), isNull);
      // 最小窗口尺寸下也不发生布局溢出。
      tester.view.physicalSize = const Size(900, 600);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('ApkDetailList 支持解析展示 Activity 图标、真实标题与类名', (tester) async {
    const testIconBase64 =
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';
    final rows = [
      {
        'name': 'de.syss.MifareClassicTool.Activities.MainMenu',
        'label': '主菜单',
        'rawLabel': '@string/title_activity_main',
        'icon': testIconBase64,
        'rawIcon': '@drawable/map_keys_to_sector',
        'exported': 'true',
      },
      {
        'name': 'de.syss.MifareClassicTool.Activities.DumpEditor',
        'exported': 'false',
      },
    ];
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizationsDelegate(),
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(
          body: ApkDetailList(
            rows: rows,
            showComponentIcon: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expectSearchFieldRadius(tester, find.byType(TextField), focused: false);
    // 验证真实标题作为主标题展示
    expect(find.text('主菜单'), findsOneWidget);
    // 验证类名作为副标题展示
    expect(find.textContaining('de.syss.MifareClassicTool.Activities.MainMenu'), findsOneWidget);
    // 验证原始引用格式展示
    expect(find.textContaining('label: 主菜单 (@string/title_activity_main)'), findsOneWidget);
    expect(find.textContaining('icon: @drawable/map_keys_to_sector'), findsOneWidget);
    // 验证未泄露 Base64 字符串
    expect(find.textContaining(testIconBase64), findsNothing);
    // 验证未声明 label 的 Activity 以类名为标题
    expect(find.text('de.syss.MifareClassicTool.Activities.DumpEditor'), findsOneWidget);
    // 验证图标正常渲染（自定义图片与占位图标）
    expect(find.byType(Image), findsOneWidget);
    // 搜索过滤后仍保持与 Tab 一致的聚焦圆角。
    await tester.enterText(find.byType(TextField), 'DumpEditor');
    await tester.pumpAndSettle();
    expectSearchFieldRadius(tester, find.byType(TextField), focused: true);
    expect(find.text('主菜单'), findsNothing);
    expect(
      find.text('de.syss.MifareClassicTool.Activities.DumpEditor'),
      findsOneWidget,
    );
  });
}
