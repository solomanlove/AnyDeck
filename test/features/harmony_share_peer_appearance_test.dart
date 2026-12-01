import 'package:any_deck/app/theme/app_icon.dart';
import 'package:any_deck/core/nearby_share/share_core_client.dart';
import 'package:any_deck/features/harmony_share/model/harmony_share_peer_appearance.dart';
import 'package:flutter_test/flutter_test.dart';

/// 使用真实发现事件的解析入口，覆盖缺少品牌、用户改名和显式类型优先级。
void main() {
  for (final (name, fields, logo, kind) in [
    ('MacBook Air', {}, AppIcons.apple, ShareDeviceKind.computer),
    ('荣耀电脑', {}, AppIcons.honor, ShareDeviceKind.computer),
    ('HUAWEI MateBook 14', {}, AppIcons.huawei, ShareDeviceKind.computer),
    ('Xiaomi Pad 6', {}, AppIcons.xiaomi, ShareDeviceKind.tablet),
    ('iPad mini', {}, AppIcons.apple, ShareDeviceKind.tablet),
    ('HUAWEI MatePad Pro', {}, AppIcons.huawei, ShareDeviceKind.tablet),
    ('旅行平板', {'brand': 'OPPO'}, AppIcons.oppo, ShareDeviceKind.tablet),
    ('工作手机', {'brand': 'vivo'}, AppIcons.vivo, ShareDeviceKind.phone),
    ('nova 12 Ultra', {}, AppIcons.huawei, ShareDeviceKind.phone),
    ('iPhone 15', {}, AppIcons.apple, ShareDeviceKind.phone),
    ('mini_AnyDeck', {}, null, ShareDeviceKind.unknown),
    ('客厅', {'brand': 'HONOR'}, AppIcons.honor, ShareDeviceKind.unknown),
    ('备用手机', {'brand': 'Acme'}, null, ShareDeviceKind.phone),
    (
      '华为电脑',
      {'protocol': 'honor', 'brand': 'Apple', 'device_type': 'tablet'},
      AppIcons.apple,
      ShareDeviceKind.tablet,
    ),
  ]) {
    test('发现摘要解析 $name 的品牌和形态', () {
      final peer = ShareCorePeer.parse({
        'event': 'device',
        'ip': '192.0.2.2',
        'port': 5700,
        'name': name,
        ...fields,
      });
      final appearance = HarmonySharePeerAppearance.fromPeer(peer);
      expect(appearance.logo, logo);
      expect(appearance.kind, kind);
    });
  }
}
