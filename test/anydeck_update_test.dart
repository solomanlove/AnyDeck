import 'dart:ffi';
import 'dart:io';

import 'package:any_deck/app/config/app_build_version.dart';
import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/core/update/anydeck_release.dart';
import 'package:any_deck/features/developer/widget/settings_developer_entry.dart';
import 'package:any_deck/features/widgets/dashboard_update_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:any_deck/app/settings/app_settings_controller.dart';

import 'support/dashboard_test_environment.dart';

// 使用发布包的命名约定构造夹具，Widget 测试不需要 GitHub 或系统浏览器。
const tag = 'v1.0.10';
const base = 'https://github.com/solomanlove/AnyDeck/releases/download/$tag/';
const arm = 'AnyDeck-macOS-arm64.dmg';
const intel = 'AnyDeck-macOS-x86_64.dmg';

AnyDeckRelease release(Abi abi, {List<String> files = const [arm, intel]}) =>
    AnyDeckRelease.fromJson({
      'tag_name': tag,
      'assets': [
        for (final name in files)
          {'name': name, 'browser_download_url': '$base$name'},
      ],
    }, abi);

Future<void> showUpdate(
  WidgetTester tester, {
  required String current,
  required Future<AnyDeckRelease> Function() check,
  required Future<bool> Function(Uri) open,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: const [AppLocalizationsDelegate()],
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) => DashboardUpdateDialog(
              openUri: open,
              checkRelease: check,
              installedVersion: current,
            ),
          ),
          child: const Text('check'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('check'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('设置页展示本次 Flutter 构建注入的版本', (tester) async {
    final manifest = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(
      r'^version:\s*([^+\s]+)',
      multiLine: true,
    ).firstMatch(manifest)![1]!;
    expect(appBuildVersion, version);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appSettingsProvider.overrideWith(DashboardTestSettings.new),
        ],
        child: MaterialApp(
          localizationsDelegates: const [AppLocalizationsDelegate()],
          home: Scaffold(body: SettingsDeveloperEntry(onCheckUpdate: () {})),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('v$version'), findsOneWidget);
  });

  for (final entry in {Abi.macosArm64: arm, Abi.macosX64: intel}.entries) {
    test('${entry.key} 选择本架构 DMG', () {
      expect(release(entry.key).installer, Uri.parse('$base${entry.value}'));
    });
  }

  test('对应架构缺包时不提供其他架构的 DMG', () {
    expect(release(Abi.macosArm64, files: [intel]).installer, isNull);
  });
  test('Linux 不提供 macOS 安装包', () {
    expect(release(Abi.linuxX64).installer, isNull);
  });

  for (final current in ['1.0.2', '1.0.10+3']) {
    testWidgets('$current 检查后可以手动下载正确安装包', (tester) async {
      Uri? opened;
      await showUpdate(
        tester,
        current: current,
        check: () async => release(Abi.macosArm64),
        open: (uri) async {
          opened = uri;
          return true;
        },
      );
      expect(
        find.text(
          current == '1.0.2'
              ? 'New version $tag found'
              : 'You are on the latest version',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Download installer'));
      await tester.pumpAndSettle();
      expect(opened, Uri.parse('$base$arm'));
      expect(find.byType(AlertDialog), findsNothing);
    });
  }

  testWidgets('开发版领先时不引导下载旧包', (tester) async {
    await showUpdate(
      tester,
      current: '1.1.0',
      check: () async => release(Abi.macosArm64),
      open: (_) async => true,
    );
    expect(
      find.text('Your version is ahead of the latest release'),
      findsOneWidget,
    );
    expect(find.text('Download installer'), findsNothing);
  });

  testWidgets('首轮查询失败后可重试并恢复更新结果', (tester) async {
    var attempts = 0;
    await showUpdate(
      tester,
      current: '1.0.2',
      check: () async {
        if (attempts++ == 0) throw const HttpException('test');
        return release(Abi.macosArm64);
      },
      open: (_) async => true,
    );
    expect(find.text('Open release page'), findsOneWidget);
    expect(find.text('Download installer'), findsNothing);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('New version $tag found'), findsOneWidget);
  });

  testWidgets('浏览器启动失败后保留可复制的真实下载地址', (tester) async {
    await showUpdate(
      tester,
      current: '1.0.2',
      check: () async => release(Abi.macosArm64),
      open: (_) async => false,
    );
    await tester.tap(find.text('Download installer'));
    await tester.pumpAndSettle();
    expect(find.textContaining('$base$arm'), findsOneWidget);
    expect(find.text('Download installer'), findsOneWidget);
  });
}
