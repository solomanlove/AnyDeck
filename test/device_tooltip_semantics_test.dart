import 'dart:ui' as ui;

import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/core/network/host_network_info.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/device_context_menu_fixture.dart';
import 'support/material_tooltip_finder.dart';

/// 在真实设备管理布局中移动鼠标，检查浮层打开、切换和移除时的每次语义更新。
void main() {
  final binding = _TraversalBinding();
  for (final list in [false, true]) {
    testWidgets('${list ? '设备列表' : '设备墙'}连续悬停提示时没有脱离 AXTree 的语义节点', (
      tester,
    ) async {
      binding.unreachable.clear();
      final phone = deviceMenuAndroid.copyWith(
        tags: ['测试机', '备用机'],
        connections: ['device-a', '192.168.1.20:5555', '192.168.1.20:41117'],
      );
      await withDeviceMenu(
        tester,
        (fixture) async {
          await tester.tap(find.byKey(const Key('deviceFilter-all')));
          if (list) {
            await tester.tap(find.byKey(const Key('deviceView-list')));
          }
          await tester.pumpAndSettle();
          final mouse = await tester.createGesture(
            kind: ui.PointerDeviceKind.mouse,
          );
          await mouse.addPointer();
          addTearDown(mouse.removePointer);
          final copy = AppLocalizations(const Locale('zh'));
          final channels = [
            'deviceWorkspaceUsbConnected',
            'connectionTcp',
            'connectionWirelessDebug',
          ].map(copy.t);
          final messages = [
            if (list) ...[
              ...channels,
              copy.t('deviceSubnetWarning'),
            ] else
              channels.join(' · '),
            ...phone.tags,
            copy.t('deviceOffline'),
          ];
          expect(binding.children[0], isNotEmpty);
          for (final message in messages) {
            final text = find.text(message, findRichText: true);
            final before = text.evaluate().length;
            await mouse.moveTo(tester.getCenter(materialTooltip(message)));
            await tester.pump(const Duration(seconds: 1));
            await tester.pumpAndSettle();
            // 先验证确实打开了提示，避免移除 Tooltip 使可达性断言失效。
            expect(text, findsNWidgets(before + 1));
            expect(binding.unreachable, isEmpty, reason: message);
          }
          fixture.registry.remove(deviceMenuOffline.id);
          await tester.pumpAndSettle();
          expect(binding.unreachable, isEmpty);
        },
        devices: [phone, deviceMenuOffline],
        network: const HostNetworkInfo(
          address: HostNetworkAddress('en0', '10.1.1.1'),
        ),
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  }
}

/// Widget 测试不经过桌面端 AccessibilityBridge，按 Flutter 发出的增量重建遍历树。
class _TraversalBinding extends AutomatedTestWidgetsFlutterBinding {
  final children = <int, List<int>>{};
  final unreachable = <int>{};

  @override
  ui.SemanticsUpdateBuilder createSemanticsUpdateBuilder() =>
      _TraversalUpdate(this);
}

/// 只观察 updateNode 中的节点关系，其余参数原样转交给 SDK。
class _TraversalUpdate extends Fake implements ui.SemanticsUpdateBuilder {
  _TraversalUpdate(this.binding);

  final _TraversalBinding binding;
  final _builder = ui.SemanticsUpdateBuilder();
  final _updated = <int>{};

  @override
  dynamic noSuchMethod(Invocation invocation) {
    final args = invocation.namedArguments;
    if (invocation.memberName == #updateNode) {
      final id = args[#id] as int;
      binding.children[id] = args[#childrenInTraversalOrder] as List<int>;
      _updated.add(id);
      return Function.apply(_builder.updateNode, [], args);
    }
    if (invocation.memberName == #updateCustomAction) {
      return Function.apply(_builder.updateCustomAction, [], args);
    }
    return super.noSuchMethod(invocation);
  }

  @override
  ui.SemanticsUpdate build() {
    final reachable = <int>{};
    void visit(int id) {
      if (!reachable.add(id)) return;
      binding.children[id]?.forEach(visit);
    }

    // 桌面端沿遍历顺序从根节点 0 寻址，只有绘制或命中关系的浮层会被拒绝。
    visit(0);
    binding.unreachable.addAll(_updated.difference(reachable));
    binding.children.removeWhere((id, _) => !reachable.contains(id));
    return _builder.build();
  }
}
