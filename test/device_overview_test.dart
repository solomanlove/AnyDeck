import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:any_deck/core/device_info/device_overview.dart';
import 'package:any_deck/core/device_info/device_info_service.dart';
import 'package:any_deck/core/adb/adb_service.dart';
import 'package:any_deck/core/adb/adb_result.dart';

import 'fixtures/foldable_display_fixtures.dart';

const _nameTag = 'SEC_FLOATING_FEATURE_SETTINGS_CONFIG_BRAND_NAME';

class StubAdbService extends AdbService {
  StubAdbService({
    this.shouldFail = false,
    this.getpropOutput,
    this.meminfoOutput,
    this.batteryOutput,
    this.displayOutput,
    this.deviceStatesOutput,
    this.wmSizeOutput,
    this.pageSizeOutput,
    this.samsungNameXml,
  });

  final bool shouldFail;
  final String? getpropOutput;
  final String? meminfoOutput;
  final String? batteryOutput;
  final String? displayOutput;
  final String? deviceStatesOutput;
  final String? wmSizeOutput;
  final String? pageSizeOutput;
  final String? samsungNameXml;

  @override
  Future<AdbResult> run(
    List<String> args, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    if (shouldFail) {
      return const AdbResult(
        exitCode: 1,
        stdout: '',
        stderr: 'error: device offline',
      );
    }
    if (args.any((arg) => arg.contains('cat /proc/meminfo'))) {
      final pageSizeSection =
          args.last.contains('getconf PAGE_SIZE') && pageSizeOutput != null
          ? '===PAGESIZE===\n$pageSizeOutput\n'
          : '';
      final samsungSection =
          args.last.contains(_nameTag) && samsungNameXml != null
          ? '===SAMSUNGNAME===\n$samsungNameXml\n'
          : '';
      return AdbResult(
        exitCode: 0,
        stdout: '$pageSizeSection===MEMINFO===\n${meminfoOutput ?? ""}\n===DF===\n'
            '===BATTERY===\n${batteryOutput ?? ""}\n===IP===\n'
            '$samsungSection===DEVICESTATES===\n${deviceStatesOutput ?? ""}\n'
            '===WMSIZE===\n${wmSizeOutput ?? ""}\n',
        stderr: '',
      );
    }
    if (args.contains('get-serialno')) {
      return const AdbResult(exitCode: 0, stdout: '5002ba00', stderr: '');
    }
    return const AdbResult(exitCode: 0, stdout: '', stderr: '');
  }

  @override
  Future<AdbResult> shellArgs(
    String deviceId,
    List<String> args, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    if (shouldFail) {
      return const AdbResult(
        exitCode: 1,
        stdout: '',
        stderr: 'error: device offline',
      );
    }
    if (args.contains('getprop')) {
      return AdbResult(
        exitCode: 0,
        stdout: getpropOutput ??
            '[ro.product.marketname]: [Redmi K40]\n'
            '[ro.product.brand]: [Redmi]\n'
            '[ro.product.model]: [M2012K11AC]\n'
            '[ro.product.cpu.abi]: [arm64-v8a]\n'
            '[ro.product.device]: [alioth]\n'
            '[ro.build.version.release]: [13]\n'
            '[ro.build.version.sdk]: [33]\n'
            '[ro.miui.ui.version.name]: [V14]\n',
        stderr: '',
      );
    }
    if (args.contains('display')) {
      return AdbResult(exitCode: 0, stdout: displayOutput ?? '', stderr: '');
    }
    if (args.contains('android_id')) {
      return const AdbResult(
        exitCode: 0,
        stdout: 'abcdef1234567890',
        stderr: '',
      );
    }
    return const AdbResult(exitCode: 0, stdout: '', stderr: '');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('折叠机采集同时保存内外屏，当前 override 与原始尺寸保持独立', () async {
    SharedPreferences.setMockInitialValues({});
    final service = DeviceInfoService(
      StubAdbService(
        displayOutput: honorFoldableDisplayDump,
        deviceStatesOutput: honorFoldableStates,
        wmSizeOutput: 'Physical size: 2172x2352\nOverride size: 1086x1176',
      ),
    );
    final overview = await service.loadOverview('foldable');
    expect(overview.foldableDisplays?.innerResolution, '2352x2172');
    expect(overview.foldableDisplays?.outerResolution, '2420x1080');
    expect(overview.physicalResolution, '2352x2172');
    expect(overview.resolution, '1176x1086');
    expect(overview.rawResolution, '1086x1176');

    final cached = await service.loadFromCache('foldable');
    expect(cached?.foldableDisplays?.innerResolution, '2352x2172');
    expect(
      cached?.copyWith(name: '新名称').foldableDisplays?.outerResolution,
      '2420x1080',
    );
  });

  test('旧缓存与屏幕探测不完整时保留单屏概览', () async {
    SharedPreferences.setMockInitialValues({});
    expect(DeviceOverview.fromJson({}).foldableDisplays, isNull);
    final service = DeviceInfoService(
      StubAdbService(
        displayOutput: 'Permission denied',
        deviceStatesOutput: honorFoldableStates,
        wmSizeOutput: 'Physical size: 1080x2420',
      ),
    );
    final overview = await service.loadOverview('single');
    expect(overview.foldableDisplays, isNull);
    expect(overview.physicalResolution, '2420x1080');
    expect(overview.resolution, '2420x1080');
  });

  test('overview resolution is formatted as height by width', () {
    expect(
      DeviceInfoService.formatDisplayResolution('1224x2776'),
      '2776x1224',
    );
    expect(
      DeviceInfoService.formatDisplayResolution('1080x2400', density: '440'),
      '2400x1080 (440dpi)',
    );
    expect(DeviceInfoService.formatDisplayResolution('-'), '-');
  });

  group('DeviceOverview Serialization', () {
    test('toJson and fromJson are symmetrical', () {
      const overview = DeviceOverview(
        name: 'Redmi K40',
        brand: 'Redmi',
        manufacturer: 'Xiaomi',
        model: 'M2012K11AC',
        serial: '5002ba00',
        androidId: 'abcdef1234567890',
        androidVersion: 'Android 13 (API 33)',
        customOs: 'MIUI V14',
        deviceCode: 'alioth',
        kernelVersion: '4.19.157',
        processor: 'alioth 6 cores (arm64-v8a)',
        storage: '202.92G / 225.43G',
        memory: '11.24G',
        memoryUsed: '6.00G',
        physicalResolution: '1080x2400 (440dpi)',
        resolution: '1080x2400 (440dpi)',
        logicalDensity: '2.75x (xxhdpi)',
        refreshRate: '120 Hz',
        fontScale: '1x',
        wifi: 'jie',
        wifiEnabled: true,
        ipAddress: '192.168.31.54',
        macAddress: '6c:f7:84:80:c9:33',
        airplaneModeEnabled: false,
        mobileDataEnabled: true,
        talkbackEnabled: false,
        windowAnimationScale: '1.0',
        transitionAnimationScale: '1.0',
        animatorDurationScale: '1.0',
        rawResolution: '1080x2400',
        hwuiProfile: 'false',
        layoutBoundsEnabled: false,
        showTouchesEnabled: false,
        pointerLocationEnabled: false,
        demoModeEnabled: false,
        viewAttributeInspectionEnabled: true,
      );

      final json = overview.toJson();
      final decoded = DeviceOverview.fromJson(json);

      expect(decoded.name, overview.name);
      expect(decoded.brand, overview.brand);
      expect(decoded.manufacturer, overview.manufacturer);
      expect(decoded.copyWith(name: '新名称').manufacturer, 'Xiaomi');
      expect(decoded.copyWith(manufacturer: 'Other').manufacturer, 'Other');
      expect(decoded.model, overview.model);
      expect(decoded.serial, overview.serial);
      expect(decoded.androidId, overview.androidId);
      expect(decoded.androidVersion, overview.androidVersion);
      expect(decoded.customOs, overview.customOs);
      expect(decoded.deviceCode, overview.deviceCode);
      expect(decoded.copyWith(deviceCode: 'perseus').deviceCode, 'perseus');
      expect(decoded.kernelVersion, overview.kernelVersion);
      expect(decoded.processor, overview.processor);
      expect(decoded.storage, overview.storage);
      expect(decoded.memory, overview.memory);
      expect(decoded.memoryUsed, overview.memoryUsed);
      expect(decoded.copyWith(name: '新名称').memoryUsed, overview.memoryUsed);
      expect(decoded.physicalResolution, overview.physicalResolution);
      expect(decoded.resolution, overview.resolution);
      expect(decoded.logicalDensity, overview.logicalDensity);
      expect(decoded.refreshRate, overview.refreshRate);
      expect(decoded.fontScale, overview.fontScale);
      expect(decoded.wifi, overview.wifi);
      expect(decoded.wifiEnabled, overview.wifiEnabled);
      expect(decoded.ipAddress, overview.ipAddress);
      expect(decoded.macAddress, overview.macAddress);
      expect(decoded.airplaneModeEnabled, overview.airplaneModeEnabled);
      expect(decoded.mobileDataEnabled, overview.mobileDataEnabled);
      expect(decoded.talkbackEnabled, overview.talkbackEnabled);
      expect(decoded.layoutBoundsEnabled, overview.layoutBoundsEnabled);
      expect(decoded.windowAnimationScale, overview.windowAnimationScale);
      expect(
        decoded.transitionAnimationScale,
        overview.transitionAnimationScale,
      );
      expect(decoded.animatorDurationScale, overview.animatorDurationScale);
      expect(decoded.rawResolution, overview.rawResolution);
      expect(decoded.hwuiProfile, overview.hwuiProfile);
      expect(decoded.showTouchesEnabled, overview.showTouchesEnabled);
      expect(decoded.pointerLocationEnabled, overview.pointerLocationEnabled);
      expect(decoded.demoModeEnabled, overview.demoModeEnabled);
      expect(
        decoded.viewAttributeInspectionEnabled,
        overview.viewAttributeInspectionEnabled,
      );
      expect(
        decoded.copyWith(viewAttributeInspectionEnabled: false).viewAttributeInspectionEnabled,
        false,
      );
    });
  });

  group('DeviceInfoService Cache & Fallback', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('在线刷新时更新同一设备的页大小，离线时保留最后实测值', () async {
      const deviceId = 'page-size-device';
      final firstService = DeviceInfoService(
        StubAdbService(pageSizeOutput: ' 4096\r\n'),
      );
      await firstService.saveToCache(deviceId, DeviceOverview.fromJson({}));
      expect((await firstService.loadFromCache(deviceId))?.pageSizeBytes, isNull);
      expect((await firstService.loadOverview(deviceId)).pageSizeBytes, 4096);

      final secondService = DeviceInfoService(
        StubAdbService(pageSizeOutput: '16384'),
      );
      expect((await secondService.loadOverview(deviceId)).pageSizeBytes, 16384);

      final offlineService = DeviceInfoService(StubAdbService(shouldFail: true));
      final cached = await offlineService.loadOverview(deviceId);
      expect(cached.toJson()['pageSizeBytes'], 16384);
      expect(cached.copyWith(name: '新名称').pageSizeBytes, 16384);
    });

    for (final output in [null, '', 'getconf: not found', '8192']) {
      test('没有识别到页大小时保留其他概览信息（${output ?? "缺少区块"}）', () async {
        final service = DeviceInfoService(
          StubAdbService(
            pageSizeOutput: output,
            meminfoOutput: 'MemTotal: 8388608 kB',
          ),
        );
        final overview = await service.loadOverview('unknown-page-size');
        expect(overview.pageSizeBytes, isNull);
        expect(overview.memory, '8.00G');
        expect(overview.toJson(), isNot(contains('pageSizeBytes')));
      });
    }

    test('Android 概览从组合 shell 输出读取电量和充电状态', () async {
      final service = DeviceInfoService(
        StubAdbService(batteryOutput: 'status: 2\nlevel: 68\nscale: 100'),
      );

      final overview = await service.loadOverview('battery_device');
      expect(overview.battery?.level, 68);
      expect(overview.battery?.chargingState.name, 'charging');
    });

    // 使用三星真机属性验证旧缓存刷新、名称与型号分离和离线回退链路。
    test('三星概览读取出厂商品名和 One UI 版本并更新旧缓存', () async {
      final service = DeviceInfoService(
        StubAdbService(
          samsungNameXml: '<$_nameTag>Galaxy Z Fold8</$_nameTag>',
          getpropOutput:
              '[ro.product.brand]: [samsung]\n'
              '[ro.product.manufacturer]: [samsung]\n'
              '[ro.product.model]: [SM-F9710]\n'
              '[ro.build.version.release]: [17]\n'
              '[ro.build.version.sdk]: [37]\n'
              '[ro.build.version.oneui]: [90000]\n',
        ),
      );
      await service.saveToCache(
        'samsung_device',
        DeviceOverview.fromJson({'brand': 'samsung', 'name': 'SM-F9710'}),
      );
      expect((await service.loadFromCache('samsung_device'))?.customOs, '-');

      final overview = await service.loadOverview('samsung_device');
      expect(overview.name, 'Galaxy Z Fold8');
      expect(overview.brand, 'samsung');
      expect(overview.model, 'SM-F9710');
      expect(overview.customOs, 'One UI 9.0');
      expect(overview.androidVersion, 'Android 17 (API 37)');

      final offlineService = DeviceInfoService(StubAdbService(shouldFail: true));
      final cached = await offlineService.loadOverview('samsung_device');
      expect(cached.name, 'Galaxy Z Fold8');
      expect(cached.model, 'SM-F9710');
      expect(cached.customOs, 'One UI 9.0');
      expect(cached.androidVersion, 'Android 17 (API 37)');
    });

    test('三星配置不可读或内容不完整时仍保留原始型号', () async {
      for (final xml in [
        null,
        '<$_nameTag>',
        '<$_nameTag>unknown</$_nameTag>',
        '<$_nameTag><missing></$_nameTag>',
      ]) {
        final service = DeviceInfoService(
          StubAdbService(
            samsungNameXml: xml,
            getpropOutput:
                '[ro.product.brand]: [samsung]\n'
                '[ro.product.model]: [SM-F9710]\n',
          ),
        );
        final overview = await service.loadOverview(
          'samsung',
          allowCachedFallback: false,
        );
        expect(overview.name, 'SM-F9710');
        expect(overview.model, 'SM-F9710');
      }
    });

    // 模拟美图版真机：旧缓存在线补齐制造商，离线恢复时保留原始品牌。
    test('refreshes legacy Meitu cache with independent manufacturer', () async {
      final service = DeviceInfoService(
        StubAdbService(
          getpropOutput:
              '[ro.product.brand]: [Meitu]\n'
              '[ro.product.manufacturer]: [Xiaomi]\n'
              '[ro.product.model]: [MI CC 9 Meitu Edition]\n',
        ),
      );
      final legacy = DeviceOverview.fromJson({'brand': 'Meitu'});
      expect(legacy.manufacturer, '-');
      await service.saveToCache('meitu_device', legacy);

      final fresh = await service.loadOverview('meitu_device');
      expect(fresh.brand, 'Meitu');
      expect(fresh.manufacturer, 'Xiaomi');

      final offlineService = DeviceInfoService(StubAdbService(shouldFail: true));
      final cached = await offlineService.loadOverview('meitu_device');
      expect(cached.brand, 'Meitu');
      expect(cached.manufacturer, 'Xiaomi');
    });

    test('vendor manufacturer does not replace a missing brand', () async {
      final service = DeviceInfoService(
        StubAdbService(
          getpropOutput: '[ro.product.vendor.manufacturer]: [Xiaomi]\n',
        ),
      );
      final overview = await service.loadOverview('vendor_device');
      expect(overview.brand, '-');
      expect(overview.manufacturer, 'Xiaomi');
    });

    test(
      'should save to cache on success and load from cache on failure',
      () async {
        final onlineAdb = StubAdbService(
          meminfoOutput: 'MemTotal: 8388608 kB\nMemAvailable: 2097152 kB',
        );
        final service = DeviceInfoService(onlineAdb);

        // 1. Load while online (saves to cache)
        final overview = await service.loadOverview('device1');
        expect(overview.name, 'Redmi K40');
        expect(overview.brand, 'Redmi');
        expect(overview.customOs, 'MIUI V14');
        expect(overview.memory, '8.00G');
        expect(overview.memoryUsed, '6.00G');

        // 2. Load while offline (should fallback to cached value)
        final offlineAdb = StubAdbService(shouldFail: true);
        final offlineService = DeviceInfoService(offlineAdb);

        final cachedOverview = await offlineService.loadOverview('device1');
        expect(cachedOverview.name, 'Redmi K40');
        expect(cachedOverview.brand, 'Redmi');
        expect(cachedOverview.customOs, 'MIUI V14');
        expect(cachedOverview.memoryUsed, '6.00G');
      },
    );

    test('should throw error on failure if no cache exists', () async {
      final offlineAdb = StubAdbService(shouldFail: true);
      final service = DeviceInfoService(offlineAdb);

      expect(
        () => service.loadOverview('non_existent_device'),
        throwsException,
      );
    });

    test('should parse marketing name for Huawei devices using ro.config.marketing_name', () async {
      final huaweiAdb = StubAdbService(
        getpropOutput:
            '[ro.config.marketing_name]: [HUAWEI nova 9 SE]\n'
            '[ro.product.brand]: [HUAWEI]\n'
            '[ro.product.model]: [JLN-AL00]\n'
            '[ro.product.cpu.abi]: [arm64-v8a]\n'
            '[ro.product.device]: [HWJLN]\n'
            '[ro.build.version.release]: [12]\n'
            '[ro.build.version.sdk]: [31]\n',
      );
      final service = DeviceInfoService(huaweiAdb);
      final overview = await service.loadOverview('huawei_device');

      expect(overview.name, 'HUAWEI nova 9 SE');
      expect(overview.brand, 'HUAWEI');
      expect(overview.model, 'JLN-AL00');
    });

    test('ColorOS 读取商品名并保留原始型号', () async {
      final service = DeviceInfoService(
        StubAdbService(
          getpropOutput:
              '[ro.product.brand]: [OPPO]\n'
              '[ro.product.model]: [PKH110]\n'
              '[ro.vendor.oplus.market.name]: [OPPO Find N5]\n',
        ),
      );

      final overview = await service.loadOverview('oppo-device');

      expect(overview.name, 'OPPO Find N5');
      expect(overview.model, 'PKH110');
    });

    test('旧版 ColorOS 从 OPPO 属性读取商品名并单独保留型号', () async {
      final service = DeviceInfoService(
        StubAdbService(
          getpropOutput:
              '[ro.oppo.market.name]: [OPPO R15]\n'
              '[ro.product.brand]: [OPPO]\n'
              '[ro.product.model]: [PACT00]\n',
        ),
      );

      final overview = await service.loadOverview('oppo-r15');

      expect(overview.name, 'OPPO R15');
      expect(overview.brand, 'OPPO');
      expect(overview.model, 'PACT00');
      expect((await service.loadFromCache('oppo-r15'))?.name, 'OPPO R15');
    });
  });
}
