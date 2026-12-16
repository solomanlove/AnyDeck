import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:any_deck/core/adb/adb_service.dart';
import 'package:any_deck/core/device_share/device_share_service.dart';
import 'package:any_deck/core/harmony/hdc_service.dart';
import 'package:any_deck/core/process/tool_path_resolver.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/device_share_hdc_fixture.dart';

/// 显式指定真机才运行。仅共享给本机隔离的接收端，不开放局域网监听。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final target = Platform.environment['ANYDECK_HDC_SHARE_DEVICE']?.trim();
  test(
    '鸿蒙真机通过共享目标读应用、日志和截图，往返文件后撤销共享',
    () async {
      final path = await resolveHarmonyToolPath();
      // 两端强制走 CLI，避免原生 DAL 在接收端读取默认 Server 的设备。
      replaceUserToolPaths({'hdc': path});
      addTearDown(() => replaceUserToolPaths({}));
      final source = HdcService(executable: path);
      final initial = await source.run(['list', 'targets', '-v']);
      expect(initial.isSuccess, isTrue, reason: 'HDC 无法查询设备');
      expect(
        HdcService.parseConnectedTargetsWithStatus(initial.stdout)
            .contains(target),
        isTrue,
        reason: '指定设备尚未连接或授权',
      );
      final sender = DeviceShareService(AdbService(), hdc: source);
      addTearDown(sender.dispose);
      final hosted = await sender.share(
        target!,
        'AnyDeck',
        '127.0.0.1',
        isHarmony: true,
      );
      final cli = await IsolatedHdc.startServer();
      final receiver = DeviceShareService(AdbService(), hdc: cli);
      addTearDown(receiver.dispose);
      final joined = await receiver.join(hosted.invitation.encode());
      final id = joined.deviceId;
      expect(id, isNot(target));
      final device = (await cli.listDevices()).singleWhere((d) => d.id == id);
      expect(device.isHarmony && device.isShared && device.isOnline, isTrue);
      final serial = await cli.getDeviceSerial(id);
      expect(
        serial != null && serial == sender.profiles.single.serial,
        isTrue,
        reason: '接收端未能确认同一台设备的物理身份',
      );

      // 不把应用列表、真实标识、屏幕或日志写到测试输出。
      final apps = await cli.shell(id, 'bm dump -a -l');
      expect(
        apps.isSuccess && apps.stdout.contains('bundleName'),
        isTrue,
        reason: '共享目标未返回应用信息',
      );
      final logs = await cli.shell(id, 'hilog -x -t 10');
      expect(
        logs.isSuccess && logs.stdout.trim().isNotEmpty,
        isTrue,
        reason: '共享目标未返回日志',
      );
      final bytes = await cli.captureScreenshot(id);
      final codec = await ui.instantiateImageCodec(bytes);
      try {
        final frame = await codec.getNextFrame();
        try {
          expect(frame.image.width > 0 && frame.image.height > 0, isTrue);
        } finally {
          frame.image.dispose();
        }
      } finally {
        codec.dispose();
      }
      await _verifyFiles(cli, id, source, target);

      // 分享方撤销后等待系统状态同步，确认共享回环已消失且原通道仍在线。
      await sender.stopShare(hosted.invitation.fingerprint);
      for (var i = 0; i < 50 && !joined.closed; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(joined.closed, isTrue);
      await joined.close();
      final after = await cli.run(['list', 'targets', '-v']);
      expect(after.isSuccess, isTrue);
      expect(
        HdcService.parseConnectedTargetsWithStatus(after.stdout).contains(id),
        isFalse,
      );
      final original = await source.run(['list', 'targets', '-v']);
      expect(original.isSuccess, isTrue);
      expect(
        HdcService.parseConnectedTargetsWithStatus(original.stdout)
            .contains(target),
        isTrue,
      );
    },
    skip: target == null || target.isEmpty
        ? '设置 ANYDECK_HDC_SHARE_DEVICE 指定已授权的真机目标'
        : false,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}

/// 只写入本轮随机命名的临时文件。即使共享中断也能从原始通道清理。
Future<void> _verifyFiles(
  HdcService receiver,
  String id,
  HdcService source,
  String target,
) async {
  final dir = await Directory.systemTemp.createTemp('anydeck_hdc_share_');
  final name = dir.uri.pathSegments.where((s) => s.isNotEmpty).last;
  final remote = '/data/local/tmp/$name.bin';
  const budget = Duration(seconds: 20);
  try {
    final input = File('${dir.path}/send.bin');
    final output = File('${dir.path}/received.bin');
    final bytes = Uint8List.fromList(
      List.generate(262147, (i) => (i * 17) % 256),
    );
    await input.writeAsBytes(bytes);
    final sent = await receiver.fileSend(
      id,
      input.path,
      remote,
      timeout: budget,
    );
    expect(sent.isSuccess, isTrue, reason: '共享目标文件发送失败');
    final received = await receiver.fileRecv(
      id,
      remote,
      output.path,
      timeout: budget,
    );
    expect(received.isSuccess, isTrue, reason: '共享目标文件拉取失败');
    expect(await output.readAsBytes(), bytes);
  } finally {
    try {
      final removed = await source.shell(
        target,
        "rm -f '$remote' && echo cleaned",
      );
      expect(
        removed.isSuccess && removed.stdout.trim() == 'cleaned',
        isTrue,
        reason: '未能确认临时文件清理完成，路径为 $remote',
      );
    } finally {
      await dir.delete(recursive: true);
    }
  }
}
