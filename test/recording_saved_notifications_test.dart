// 顶部提示跨页面、弹窗和多个设备保留每个文件自己的操作，宿主启动器使用替身。
import 'dart:async';
import 'dart:io';

import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/app/theme/app_theme.dart';
import 'package:any_deck/app/widget/recording_saved_notifications.dart';
import 'package:any_deck/core/process/host_platform_service.dart';
import 'package:any_deck/core/providers/app_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Host extends HostPlatformService {
  final files = <String>[];
  final folders = <String>[];
  Completer<bool>? opening;

  @override
  Future<bool> openFile(String filePath) async {
    files.add(filePath);
    return await opening?.future ?? true;
  }

  @override
  Future<bool> openDirectory(String dirPath) async {
    folders.add(dirPath);
    return true;
  }
}

void main() {
  testWidgets('多个录屏在弹窗上方各自可打开，路径含空格且打开失败后仍可重试', (tester) async {
    final host = _Host();
    final container = ProviderContainer.test(
      overrides: [hostPlatformServiceProvider.overrideWithValue(host)],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildAppTheme(Brightness.dark),
          localizationsDelegates: const [AppLocalizationsDelegate()],
          builder: (_, child) => RecordingSavedNotifications(child: child!),
          home: Scaffold(
            body: Builder(
              builder: (context) => Align(
                alignment: Alignment.bottomCenter,
                child: TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const AlertDialog(content: Text('batch')),
                  ),
                  child: const Text('show dialog'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final notices = container.read(savedRecordingsProvider.notifier);
    final first = File('测试文件夹/phone & tab 1.mp4').absolute;
    final second = File('镜像结果/phone 2.mov').absolute;
    notices.add(first.path);
    notices.add(first.path);
    await tester.pump();
    // 提示以外区域仍可点击，新弹窗也不会遮住已到达的提示。
    await tester.tap(find.text('show dialog'));
    await tester.pumpAndSettle();
    notices.add(second.path);
    await tester.pump();
    expect(find.text('batch'), findsOneWidget);
    expect(find.text('Open file'), findsNWidgets(2));
    expect(
      tester.getTopLeft(find.byKey(ValueKey(second.path))).dy,
      lessThan(30),
    );
    Finder action(File file, String label) => find.descendant(
      of: find.byKey(ValueKey(file.path)),
      matching: find.text(label),
    );
    final card = tester.getRect(find.byKey(ValueKey(second.path)));
    final title = action(second, 'Recording saved');
    final pathText = action(second, second.path);
    expect(tester.getCenter(title).dx, card.center.dx);
    expect(tester.widget<Text>(title).textAlign, TextAlign.center);
    expect(tester.widget<Text>(pathText).textAlign, TextAlign.center);
    final buttons = find.descendant(
      of: find.byKey(ValueKey(second.path)),
      matching: find.bySubtype<TextButton>(),
    );
    final left = tester.getRect(buttons.first);
    final right = tester.getRect(buttons.last);
    expect(left.size, right.size);
    expect(left.top, right.top);
    final inset = left.left - card.left;
    final closeButton = find.descendant(
      of: find.byKey(ValueKey(second.path)),
      matching: find.byType(IconButton),
    );
    expect(card.right - right.right, inset);
    expect(tester.getRect(closeButton).top - card.top, inset);
    expect(card.bottom - left.bottom, inset);
    host.opening = Completer<bool>();
    await tester.tap(action(second, 'Open file'));
    await tester.pump();
    await tester.tap(action(second, 'Open file'));
    expect(host.files, [second.path]);
    host.opening!.complete(false);
    await tester.pumpAndSettle();
    expect(find.textContaining('Unable to open'), findsOneWidget);
    await tester.tap(action(second, 'Open folder'));
    await tester.pumpAndSettle();
    expect(host.folders, [second.parent.path]);
    expect(find.textContaining('Unable to open'), findsNothing);
    host.opening = null;
    final openFirst = action(first, 'Open file');
    await tester.ensureVisible(openFirst);
    await tester.pumpAndSettle();
    await tester.tap(openFirst);
    await tester.pumpAndSettle();
    expect(host.files, [second.path, first.path]);
    final closeFirst = find.descendant(
      of: find.byKey(ValueKey(first.path)),
      matching: find.byIcon(Icons.close),
    );
    await tester.ensureVisible(closeFirst);
    await tester.pumpAndSettle();
    await tester.tap(closeFirst);
    await tester.pumpAndSettle();
    expect(find.textContaining(first.path), findsNothing);
    expect(find.textContaining(second.path), findsOneWidget);
    expect(find.text('batch'), findsOneWidget);
  });

  testWidgets('窄投屏窗口的长路径可换行，文件夹操作可滚动到达', (tester) async {
    await tester.binding.setSurfaceSize(const Size(240, 420));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final host = _Host();
    final container = ProviderContainer.test(
      overrides: [hostPlatformServiceProvider.overrideWithValue(host)],
    );
    final path = File('${List.filled(12, 'long directory').join('/')}/结果.mov')
        .absolute
        .path;
    container.read(savedRecordingsProvider.notifier).add(path);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: const [AppLocalizationsDelegate()],
          builder: (_, child) => RecordingSavedNotifications(child: child!),
          home: const Scaffold(),
        ),
      ),
    );
    expect(find.textContaining(path), findsOneWidget);
    final folder = find.text('Open folder');
    final buttons = find.bySubtype<TextButton>();
    final top = tester.getRect(buttons.first);
    final bottom = tester.getRect(buttons.last);
    expect(top.left, bottom.left);
    expect(top.right, bottom.right);
    expect(top.bottom, lessThan(bottom.top));
    await tester.ensureVisible(folder);
    await tester.pumpAndSettle();
    await tester.tap(folder);
    await tester.pumpAndSettle();
    expect(host.folders, [File(path).parent.path]);
    expect(tester.takeException(), isNull);
  });

  test('窗口销毁后的录制回调可安全完成', () {
    final container = ProviderContainer();
    final notices = container.read(savedRecordingsProvider.notifier);
    container.dispose();
    expect(() => notices.add('finished.mp4'), returnsNormally);
  });
}
