import 'dart:io';

import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/app/theme/app_icon.dart';
import 'package:any_deck/app/theme/app_theme.dart';
import 'package:any_deck/app/widget/app_asset_image.dart';
import 'package:any_deck/core/nearby_share/harmony_share_send_queue.dart';
import 'package:any_deck/core/nearby_share/share_core_client.dart';
import 'package:any_deck/core/nearby_share/share_send_selection.dart';
import 'package:any_deck/features/harmony_share/widgets/harmony_share_peer_avatar.dart';
import 'package:any_deck/features/harmony_share/widgets/harmony_share_stage.dart';
import 'package:any_deck/features/harmony_share/widgets/harmony_share_drop_target.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final peer = ShareCorePeer(
    address: InternetAddress('192.168.1.2'),
    port: 44800,
    name: 'nova 12 Ultra',
  );
  ShareSendBatch batch(
    ShareSendStatus status, {
    String id = 'active',
    int bytes = 0,
  }) => ShareSendBatch(
    id: id,
    transferredBytes: bytes,
    items: [
      for (var i = 0; i < 3; i++)
        ShareSendItem(
          id: '$id-$i',
          peer: peer,
          status: status,
          file: ShareSendFile(
            file: File('/synthetic/$i'),
            bytes: 100,
            modified: DateTime(2026),
          ),
        ),
    ],
  );
  Widget host(
    Widget child, {
    Brightness brightness = Brightness.light,
    String language = 'zh',
    double scale = 1,
  }) => MaterialApp(
    theme: buildAppTheme(brightness),
    locale: Locale(language),
    supportedLocales: const [Locale('zh'), Locale('en')],
    localizationsDelegates: const [
      AppLocalizationsDelegate(),
      ...GlobalMaterialLocalizations.delegates,
    ],
    home: MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(scale)),
      child: Scaffold(body: child),
    ),
  );
  Widget stage({
    List<ShareCorePeer>? peers,
    List<ShareCorePeer> incomingOnlyPeers = const [],
    List<ShareSendBatch> batches = const [],
    bool enabled = true,
    bool busy = false,
    bool unavailable = false,
    bool starting = false,
    bool directMode = false,
    bool cancelling = false,
    void Function(ShareCorePeer)? onPick,
    void Function(ShareCorePeer, List<File>)? onDrop,
  }) => HarmonyShareStage(
    peers: peers ?? [peer],
    incomingOnlyPeers: incomingOnlyPeers,
    batches: batches,
    header: const SizedBox(height: 88),
    footer: const SizedBox(height: 100),
    enabled: enabled,
    busy: busy,
    unavailable: unavailable,
    starting: starting,
    directMode: directMode,
    activeBatchId: 'active',
    cancelling: cancelling,
    onPick: onPick ?? (_) {},
    onDrop: onDrop ?? (_, _) {},
    onInvalidDrop: () {},
  );

  testWidgets('小米收件版显示本轮发现的手机与方向，点选和拖放均停用', (tester) async {
    final phone = ShareCorePeer.parse({
      'event': 'device', 'ip': '192.0.2.11', 'port': 51000,
      'name': 'Xiaomi 17', 'protocol': 'xiaomi',
    });
    var picked = false;
    await tester.pumpWidget(host(stage(peers: [], incomingOnlyPeers: [phone], onPick: (_) => picked = true)));
    expect(find.text('Xiaomi 17'), findsOneWidget);
    expect(find.text('仅支持手机发到电脑'), findsOneWidget);
    expect(find.text('正在搜索设备…'), findsNothing);
    expect(tester.widget<HarmonyShareDropTarget>(find.byType(HarmonyShareDropTarget)).enabled, isFalse);
    await tester.tap(find.text('Xiaomi 17'));
    expect(picked, isFalse);
    await tester.pumpWidget(host(stage(peers: [])));
    expect(find.text('Xiaomi 17'), findsNothing);
  });

  for (final brightness in Brightness.values) {
    for (final language in ['zh', 'en']) {
      testWidgets('直连就绪提示手机分享且不冒充LAN搜索 ${brightness.name} $language', (tester) async {
        await tester.pumpWidget(host(stage(peers: [], directMode: true), brightness: brightness, language: language));
        final l10n = AppLocalizations(Locale(language));
        expect(find.text(l10n.t('harmonyShareDirectReady')), findsOneWidget);
        expect(find.text(l10n.t('harmonyShareSearching')), findsNothing);
        await tester.pumpWidget(host(stage(peers: [], directMode: true, starting: true), brightness: brightness, language: language));
        expect(find.text(l10n.t('harmonyShareStartingDiscovery')), findsOneWidget);
      });
      testWidgets('无设备/单设备/多设备/发送批次不改变背景高度 ${brightness.name} $language', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(480, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          host(
            stage(peers: []),
            brightness: brightness,
            language: language,
          ),
        );
        final initial = tester.getRect(find.byType(HarmonyShareStage));
        final content = tester.getRect(
          find.byKey(const ValueKey('harmony-share-discovery-content')),
        );
        expect(
          find.text(language == 'zh' ? '正在搜索设备…' : 'Searching for devices…'),
          findsOneWidget,
        );
        expect(find.byType(FilledButton), findsNothing);
        for (final widget in [
          stage(),
          stage(
            peers: [
              for (var i = 0; i < 20; i++)
                ShareCorePeer(
                  address: InternetAddress('192.168.1.${i + 2}'),
                  port: 44800,
                  name: 'Phone $i',
                ),
            ],
          ),
          stage(
            batches: [
              batch(ShareSendStatus.preparing),
              batch(ShareSendStatus.queued, id: 'next'),
            ],
          ),
          stage(batches: [batch(ShareSendStatus.transferring, bytes: 150)]),
          stage(batches: [batch(ShareSendStatus.succeeded, bytes: 300)]),
        ]) {
          await tester.pumpWidget(
            host(widget, brightness: brightness, language: language),
          );
          expect(tester.getRect(find.byType(HarmonyShareStage)), initial);
          expect(
            tester.getRect(
              find.byKey(const ValueKey('harmony-share-discovery-content')),
            ),
            content,
          );
          expect(tester.takeException(), isNull);
        }
      });
    }
  }

  testWidgets('同一台 AnyDeck 电脑显示一个电脑头像，点击和拖放使用电脑互传端口', (tester) async {
    final huawei = ShareCorePeer.parse({
      'event': 'device',
      'ip': '192.0.2.8',
      'port': 44809,
      'name': 'mini_AnyDeck',
    });
    final honor = ShareCorePeer.parse({
      'event': 'device',
      'ip': '192.0.2.8',
      'port': 5700,
      'name': 'mini_AnyDeck',
      'protocol': 'honor',
      'brand': 'Apple',
    });
    for (final routes in [
      [huawei, honor],
      [honor, huawei],
    ]) {
      ShareCorePeer? picked;
      ShareCorePeer? dropped;
      await tester.pumpWidget(
        host(
          stage(
            peers: [peer, ...routes],
            onPick: (target) => picked = target,
            onDrop: (target, _) => dropped = target,
          ),
        ),
      );
      expect(find.text('mini_AnyDeck'), findsOneWidget);
      expect(find.text(peer.name), findsOneWidget);
      final computerBadge = find.byIcon(Icons.desktop_windows_rounded);
      final appleLogo = find.byWidgetPredicate(
        (w) => w is AppAssetImage && w.assetName == AppIcons.apple,
      );
      expect(computerBadge, findsOneWidget);
      expect(appleLogo, findsOneWidget);
      expect(
        tester.getCenter(computerBadge).dx,
        greaterThan(tester.getCenter(appleLogo).dx),
      );
      expect(
        tester.getCenter(computerBadge).dy,
        greaterThan(tester.getCenter(appleLogo).dy),
      );
      expect(find.byIcon(Icons.smartphone_rounded), findsOneWidget);
      await tester.tap(find.text('mini_AnyDeck'));
      final target = tester.widget<HarmonyShareDropTarget>(
        find.ancestor(
          of: computerBadge,
          matching: find.byType(HarmonyShareDropTarget),
        ),
      );
      target.onDrop([File('/synthetic/file')]);
      for (final route in [picked!, dropped!]) {
        expect(route.protocol, ShareTransferProtocol.huawei);
        expect(route.address, huawei.address);
        expect(route.port, huawei.port);
        expect(route.isComputer, isTrue);
      }
    }
  });

  testWidgets('设备项按内容收紧，文字下方留白不触发选择', (tester) async {
    var picks = 0;
    await tester.pumpWidget(host(stage(onPick: (_) => picks++)));
    final card = find.byType(HarmonyShareDropTarget);
    final name = find.text(peer.name);
    final bounds = tester.getRect(card);
    expect(bounds.height, lessThan(180));
    expect(bounds.bottom - tester.getRect(name).bottom, closeTo(10, .1));
    await tester.tapAt(Offset(bounds.center.dx, bounds.bottom + 24));
    expect(picks, 0);
    await tester.tap(name);
    expect(picks, 1);
    final background = tester.getRect(find.byType(HarmonyShareStage));
    // 批次信息增加时可自然增高，但不能再次填满网格或改变整个背景高度。
    await tester.pumpWidget(
      host(
        stage(
          batches: [
            batch(ShareSendStatus.preparing),
            batch(ShareSendStatus.queued, id: 'next'),
          ],
        ),
      ),
    );
    final queued = find.text('另有 1 批排队');
    expect(
      tester.getRect(card).bottom - tester.getRect(queued).bottom,
      closeTo(10, .1),
    );
    expect(tester.getRect(find.byType(HarmonyShareStage)), background);
    expect(tester.takeException(), isNull);
  });

  testWidgets('状态区分搜索、关闭、服务失败和收发忙碌', (tester) async {
    for (final entry in {
      '接收已关闭': stage(peers: [], enabled: false),
      '服务暂不可用': stage(peers: [], unavailable: true),
      '正在准备搜索…': stage(peers: [], starting: true),
      '等待手机确认或传输完成': stage(peers: [], busy: true),
    }.entries) {
      await tester.pumpWidget(host(entry.value));
      expect(find.text(entry.key), findsOneWidget);
      expect(find.text('正在搜索设备…'), findsNothing);
    }
  });

  testWidgets('头像呈现待接收、真实进度、确认、成功与失败终态', (tester) async {
    for (final entry in {
      '待接收': batch(ShareSendStatus.preparing),
      '发送中': batch(ShareSendStatus.transferring, bytes: 150),
      '确认中': batch(ShareSendStatus.transferring, bytes: 300),
      '已发送': batch(ShareSendStatus.succeeded, bytes: 300),
      '发送失败': batch(ShareSendStatus.failed, bytes: 100),
      '已取消': batch(ShareSendStatus.cancelled, bytes: 100),
    }.entries) {
      await tester.pumpWidget(host(stage(batches: [entry.value])));
      expect(find.text(entry.key), findsOneWidget);
      expect(find.text('本批 3 个文件'), findsOneWidget);
      expect(find.byType(AppAssetImage), findsOneWidget);
      expect(find.byIcon(Icons.smartphone_rounded), findsOneWidget);
      expect(
        find.byIcon(Icons.circle),
        entry.key == '待接收' ? findsNWidgets(2) : findsNothing,
      );
      final ring = find.byType(CircularProgressIndicator);
      if (entry.key == '发送中' || entry.key == '确认中') {
        expect(
          tester.widget<CircularProgressIndicator>(ring).value,
          entry.value.transferredBytes / 300,
        );
      } else {
        expect(ring, findsNothing);
      }
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('发送时可继续整组拖放追加下一批，不混入活动批次', (tester) async {
    ShareCorePeer? picked;
    List<File>? dropped;
    await tester.pumpWidget(
      host(
        stage(
          batches: [
            batch(ShareSendStatus.transferring, bytes: 150),
            batch(ShareSendStatus.queued, id: 'next'),
          ],
          onPick: (value) => picked = value,
          onDrop: (_, files) => dropped = files,
        ),
      ),
    );
    expect(find.text('另有 1 批排队'), findsOneWidget);
    await tester.tap(find.text(peer.name));
    expect(picked, same(peer));
    final target = tester.widget<HarmonyShareDropTarget>(
      find.byType(HarmonyShareDropTarget),
    );
    expect(target.enabled, isTrue);
    final files = [File('/synthetic/a'), File('/synthetic/b')];
    target.onDrop(files);
    expect(dropped, same(files));
    expect(find.byType(HarmonyShareDropTarget), findsOneWidget);
  });

  testWidgets('断开后的结果头像保留但禁止使用旧端口选文件或拖放', (tester) async {
    await tester.pumpWidget(
      host(stage(peers: [], batches: [batch(ShareSendStatus.succeeded)])),
    );
    expect(find.text('已发送'), findsOneWidget);
    expect(
      tester
          .widget<HarmonyShareDropTarget>(find.byType(HarmonyShareDropTarget))
          .enabled,
      isFalse,
    );
    final ink = find.descendant(
      of: find.byType(HarmonySharePeerAvatar),
      matching: find.byType(InkWell),
    );
    expect(tester.widget<InkWell>(ink).onTap, isNull);
  });

  for (final brightness in Brightness.values) {
    for (final scale in [1.0, 1.5]) {
      testWidgets('荣耀设备名称实际换行且可选择 ${brightness.name} $scale', (tester) async {
        final honor = ShareCorePeer(
          address: InternetAddress('192.0.2.3'),
          port: 5700,
          name: '荣耀示例Magic V6',
          protocol: ShareTransferProtocol.honor,
        );
        ShareCorePeer? picked;
        await tester.pumpWidget(
          host(
            stage(peers: [honor], onPick: (peer) => picked = peer),
            brightness: brightness,
            scale: scale,
          ),
        );
        final name = find.text(honor.name);
        final paragraph = tester.renderObject<RenderParagraph>(name);
        final lines = paragraph.getBoxesForSelection(
          TextSelection(baseOffset: 0, extentOffset: honor.name.length),
        );
        expect(lines.map((box) => box.top).toSet().length, greaterThan(1));
        expect(paragraph.didExceedMaxLines, isFalse);
        await tester.tap(name);
        expect(picked, same(honor));
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('窄窗口大字体与长名称可读，设备在区域内滚动', (tester) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final peers = [
      for (var i = 0; i < 12; i++)
        ShareCorePeer(
          address: InternetAddress('192.168.1.${i + 2}'),
          port: 44800,
          name: '很长的设备名称用于检查布局 $i',
        ),
    ];
    await tester.pumpWidget(host(stage(peers: peers), scale: 2));
    await tester.drag(find.byType(GridView), const Offset(0, -1200));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(HarmonyShareStage)).height, 584);
  });
}
