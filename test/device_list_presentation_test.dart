import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:any_deck/app/l10n/app_localizations.dart';
import 'package:any_deck/core/providers/modules/registered_device_model.dart';
import 'package:any_deck/features/devices/model/device_list_presentation.dart';

void main() {
  const zh = AppLocalizations(Locale('zh'));
  const device = RegisteredDevice(
    id: 'serial-1',
    status: 'device',
    isOnline: true,
    model: 'PNM_AN10',
    ipAddress: '192.168.1.20',
    remark: 'QA phone',
  );
  test('自定义名称优先商品名，商品名优先型号；缺少资料时回退', () {
    expect(DeviceListPresentation.name(device, '荣耀 Magic'), '荣耀 Magic');
    expect(
      DeviceListPresentation.name(
        device.copyWith(customName: '工作机'),
        '荣耀 Magic',
      ),
      '工作机',
    );
    expect(DeviceListPresentation.name(device, '-'), 'PNM AN10');
    expect(DeviceListPresentation.name(device, null), 'PNM AN10');
  });

  test('只改标签时旧版自动保存的型号别名不遮挡商品名', () {
    final redmi = device.copyWith(
      model: 'M2012K11AC',
      customName: 'M2012K11AC',
    );
    final samsung = device.copyWith(model: 'SM_F9710', customName: 'SM F9710');
    expect(DeviceListPresentation.name(redmi, 'Redmi K40'), 'Redmi K40');
    expect(
      DeviceListPresentation.name(samsung, 'Galaxy Z Fold8'),
      'Galaxy Z Fold8',
    );
    expect(DeviceListPresentation.name(samsung, 'unknown'), 'SM F9710');
    expect(DeviceListPresentation.name(redmi, '  '), 'M2012K11AC');
    expect(
      DeviceListPresentation.name(
        samsung.copyWith(customName: '折叠机'),
        'Galaxy Z Fold8',
      ),
      '折叠机',
    );
  });

  test('iOS 优先识别 ProductType，旧型号别名和手机昵称不遮挡商品名', () {
    final ios = device.copyWith(
      isIos: true,
      model: 'iPhone9,2',
      customName: 'iPhone9,2',
    );
    expect(DeviceListPresentation.name(ios, '手机昵称'), 'iPhone 7 Plus');
    expect(
      DeviceListPresentation.name(ios.copyWith(model: 'iPhone 7 Plus'), null),
      'iPhone 7 Plus',
    );
    expect(
      DeviceListPresentation.name(ios.copyWith(customName: '测试机'), null),
      '测试机',
    );
  });
  test('名称、IP、序列号、型号与备注可搜索，在线筛选与搜索组合生效', () {
    for (final query in ['荣耀', '192.168', 'SERIAL-1', 'PNM_AN10', 'qa']) {
      expect(
        DeviceListPresentation.matches(
          device,
          '荣耀 Magic',
          query,
          true,
          l10n: zh,
        ),
        true,
      );
    }
    expect(
      DeviceListPresentation.matches(
        device,
        '荣耀 Magic',
        'absent',
        false,
        l10n: zh,
      ),
      false,
    );
    final offline = device.copyWith(isOnline: false, status: 'offline');
    expect(
      DeviceListPresentation.matches(offline, '荣耀 Magic', '', true, l10n: zh),
      false,
    );
    expect(
      DeviceListPresentation.matches(offline, '荣耀 Magic', '', false, l10n: zh),
      true,
    );
    expect(DeviceListPresentation.statusKey(offline), 'deviceOffline');
    expect(
      DeviceListPresentation.statusKey(
        offline.copyWith(status: 'unauthorized'),
      ),
      'deviceUnauthorizedLabel',
    );
  });

  test('按发现类型展示模拟器标签并支持搜索，保留已有自定义标签', () {
    const en = AppLocalizations(Locale('en'));
    final android = device.copyWith(id: 'emulator-5554', tags: ['测试机']);
    final avd = android.copyWith(
      id: 'emulator-avd-Api36',
      emulatorAvdName: 'Api36',
      status: 'offline',
      isOnline: false,
    );
    final legacyHarmony = device.copyWith(id: 'emulator-5556', isHarmony: true);
    final harmony = device.copyWith(
      id: '127.0.0.1:5555',
      isHarmony: true,
      isHarmonyEmulator: true,
    );
    for (final emulator in [android, avd, legacyHarmony, harmony]) {
      expect(DeviceListPresentation.tags(emulator, zh), [
        '模拟器',
        ...emulator.tags,
      ]);
      expect(DeviceListPresentation.tags(emulator, en).first, 'Emulator');
      expect(
        DeviceListPresentation.matches(emulator, '设备', '模拟器', false, l10n: zh),
        isTrue,
      );
    }
    expect(
      DeviceListPresentation.tags(
        android.copyWith(tags: ['测试机', 'emulator']),
        zh,
      ),
      ['测试机', 'emulator'],
    );
    final harmonyPhone = harmony.copyWith(isHarmonyEmulator: false);
    for (final phone in [device, harmonyPhone]) {
      expect(DeviceListPresentation.tags(phone, zh), isEmpty);
      expect(
        DeviceListPresentation.matches(phone, '设备', '模拟器', false, l10n: zh),
        isFalse,
      );
    }
  });
}
