import 'dart:io';

import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/features/harmony_share/widgets/harmony_bluetooth_send_panel.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

/// 系统文件选择框替身，仅提供本次测试创建的真实文件。
class _FilePicker extends FileSelectorPlatform {
  _FilePicker(this.file);
  final File file;
  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async => XFile(file.path);
}

void main() {
  const channel = MethodChannel('any_deck/bluetooth_file_exchange');
  const id = '00-00-00-00-00-01';
  testWidgets('取消不交付，确认后桥接请求携带所选配对设备及文件', (tester) async {
    final previous = FileSelectorPlatform.instance;
    final folder = Directory.systemTemp.createTempSync();
    final file = File('${folder.path}/sample.txt')
      ..writeAsStringSync('Bluetooth test');
    FileSelectorPlatform.instance = _FilePicker(file);
    final sent = <Object?>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'devices') {
        return [
          {'id': id, 'name': 'Xiaomi 17'},
        ];
      }
      sent.add(call.arguments);
      return null;
    });
    addTearDown(() {
      FileSelectorPlatform.instance = previous;
      messenger.setMockMethodCallHandler(channel, null);
      folder.deleteSync(recursive: true);
    });
    await tester.pumpWidget(
      const MaterialApp(
        locale: Locale('zh'),
        supportedLocales: [Locale('zh')],
        localizationsDelegates: [
          AppLocalizationsDelegate(),
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: Scaffold(body: HarmonyBluetoothSendPanel()),
      ),
    );
    await tester.pumpAndSettle();
    for (final confirm in [false, true]) {
      await tester.tap(find.text('Xiaomi 17'));
      await tester.runAsync(() async {
        for (
          var i = 0;
          i < 50 && find.byType(AlertDialog).evaluate().isEmpty;
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 2));
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();
      expect(find.textContaining('Bluetooth Object Push'), findsOneWidget);
      await tester.tap(
        confirm ? find.byType(FilledButton) : find.byType(TextButton),
      );
      await tester.pumpAndSettle();
      expect(sent.length, confirm ? 1 : 0);
    }
    expect(sent.single, {'id': id, 'name': 'Xiaomi 17', 'path': file.path});
  });
}
