import 'dart:async';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/app/theme/app_theme.dart';
import 'package:any_deck/core/update/anydeck_release.dart';
import 'package:any_deck/core/update/app_update_controller.dart';
import 'package:any_deck/features/widgets/dashboard_update_dialog.dart';
import 'package:any_deck/features/widgets/model/update_note_block.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// 使用本地 Release 和可控的下载进度，验证首页与设置页共用的弹框。
void main() {
  test('按目标版本提取更新内容，忽略平台安装说明、历史版本和升级引导', () {
    const notes = '''
# AnyDeck Windows x64 安装说明
- 下载安装包
```text
## v1.0.5 更新内容
- 代码块中的标题
```
# AnyDeck macOS 安装说明
分别提供两个架构的安装包。
## v1.0.50 更新内容
- 其他版本
## v1.0.5 更新内容
- Windows 设备识别优化
- 修复 macOS 投屏问题

已安装 v1.0.4 的用户可进入「设置 → 关于 → 检查更新」。
## 安装
1. 将应用拖到应用程序目录。
## 设备工具
安装 ADB
## 功能边界
- 兼容性说明
## 校验下载
问题反馈：https://github.com/solomanlove/AnyDeck/issues
''';
    final blocks = UpdateNoteBlock.parse(
      notes.replaceAll('\n', '\r\n'),
      version: '1.0.5',
    );
    expect(blocks.map((block) => block.text), [
      'Windows 设备识别优化',
      '修复 macOS 投屏问题',
    ]);
  });

  test('没有匹配版本时不回退到安装文档或旧版更新', () {
    for (final notes in [
      '# AnyDeck Windows x64 安装说明\n- 安装包下载',
      '# 更新内容\n## v1.0.4 更新内容\n- 旧版优化',
      '## 校验下载\n校验和',
    ]) {
      expect(UpdateNoteBlock.parse(notes, version: '1.0.5'), isEmpty);
    }
  });

  test('无版本标题保留改进分组并忽略安装章节，简短纯文本说明仍可显示', () {
    const notes = '''
## What's new
### Improvements
- Windows support
## Installation
Installer instructions
''';
    final blocks = UpdateNoteBlock.parse(notes, version: '1.0.5');
    expect(blocks.map((block) => block.text), [
      'Improvements',
      'Windows support',
    ]);
    expect(
      UpdateNoteBlock.parse('修复投屏问题', version: '1.0.5').single.text,
      '修复投屏问题',
    );
  });

  for (final home in [true, false]) {
    testWidgets('${home ? '首页' : '设置页'}仅滚动更新说明，版本、下载进度和操作保持可见', (tester) async {
      tester.view.physicalSize = home
          ? const Size(1100, 780)
          : const Size(700, 400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final locale = Locale(home ? 'zh' : 'en');
      final t = AppLocalizations(locale).t;
      final release = _release('''
# AnyDeck Windows x64 安装说明
- 安装版下载
# AnyDeck macOS 安装说明
- Apple Silicon 安装包
## v1.0.5 更新内容
- 功能改进
${'- 优化设备连接\n' * 50}
- 优化投屏画质

## 校验下载
`SHA256SUMS` 包含安装包摘要。
```bash
shasum -a 256 -c SHA256SUMS
```

问题反馈：https://github.com/solomanlove/AnyDeck/issues
''');
      final verified = Completer<File>();
      late void Function(int) report;
      final controller = AppUpdateController(
        currentVersion: '1.0.4',
        check: () async => release,
        download: (_, progress) {
          report = progress;
          progress(71);
          return verified.future;
        },
      );
      if (home) await controller.checkOnHome(enabled: () => true);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(home ? Brightness.light : Brightness.dark),
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizationsDelegate(),
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: Scaffold(
            body: DashboardUpdateDialog(
              fromHome: home,
              controller: controller,
              openUri: (_) async => false,
              quit: () async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final title = find.text(
        t('updateAvailable').replaceAll('{version}', 'v1.0.5'),
      );
      final current = find.text(
        t('updateInstalledVersion').replaceAll('{version}', 'v1.0.4'),
      );
      final progress = find.byType(LinearProgressIndicator);
      final close = find.text(t(home ? 'updateLater' : 'close'));
      final fixed = [
        title,
        current,
        find.textContaining('71%'),
        progress,
        close,
      ];
      final rects = fixed.map(tester.getRect).toList();
      expect(progress.hitTestable(), findsOneWidget);
      final start = find.textContaining('功能改进');
      await tester.drag(start, const Offset(0, -3500));
      await tester.pumpAndSettle();
      expect(fixed.map(tester.getRect), rects);
      expect(start.hitTestable(), findsNothing);
      expect(find.textContaining('校验下载'), findsNothing);
      expect(find.textContaining('SHA256SUMS'), findsNothing);
      expect(find.textContaining('安装说明'), findsNothing);
      expect(find.textContaining('安装版下载'), findsNothing);
      expect(find.textContaining('Apple Silicon'), findsNothing);
      expect(find.textContaining('问题反馈'), findsNothing);
      final lastChange = find.text('优化投屏画质');
      expect(lastChange.hitTestable(), findsOneWidget);

      // 进度通知不能重置正文阅读位置，校验成功后原位提供重启入口。
      report(85);
      await tester.pumpAndSettle();
      expect(find.textContaining('85%'), findsOneWidget);
      expect(lastChange.hitTestable(), findsOneWidget);
      verified.complete(File('verified-fixture'));
      await tester.pumpAndSettle();
      expect(find.text(t('updateVerified')).hitTestable(), findsOneWidget);
      expect(find.text(t('updateRestart')).hitTestable(), findsOneWidget);
      expect(progress, findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}

AnyDeckRelease _release(String notes) => AnyDeckRelease.fromJson({
  'tag_name': 'v1.0.5',
  'body': notes,
  'assets': [
    {
      'name': 'AnyDeck-macOS-arm64.zip',
      'browser_download_url': 'https://github.com/solomanlove/AnyDeck/releases/download/v1.0.5/AnyDeck-macOS-arm64.zip',
      'size': 100,
      'digest': 'sha256:${'a' * 64}',
    },
  ],
}, Abi.macosArm64);
