import 'device_overview_cache.dart';

import '../adb/adb_result.dart';
import '../adb/adb_service.dart';
import 'android_version_helper.dart';
import 'android_display_parser.dart';
import 'foldable_display_parser.dart';
import 'device_battery_info.dart';
import 'device_overview.dart';
import 'device_memory_info.dart';
import 'samsung_product_name.dart';

/// 通过 adb shell 命令收集只读 Android 设备信息。
class DeviceInfoService {
  DeviceInfoService(this._adb);

  final AdbService _adb;

  final _cache = DeviceOverviewCache();

  /// 保存概览；只有实际采集方才能传入 collectedAt，旧数据不补造时间。
  Future<void> saveToCache(String deviceId, DeviceOverview overview, {
    DateTime? collectedAt,
  }) => _cache.save(deviceId, overview, collectedAt: collectedAt);

  Future<DeviceOverview?> loadFromCache(String deviceId) async =>
      (await loadCachedSnapshot(deviceId))?.overview;

  /// MCP 读取缓存时同时暴露原始采集时间。
  Future<DeviceOverviewSnapshot?> loadCachedSnapshot(String deviceId) =>
      _cache.load(deviceId);

  /// 读取可在同一台 Android 真机的不同通道间复用的展示字段。
  Future<DeviceDisplayIdentity> loadCachedDisplayIdentity(String serial) =>
      _cache.loadDisplayIdentity(serial);

  Future<void> clearDeviceCache(String deviceId) => _cache.clear(deviceId);

  /// 并行加载所有概览字段，避免 dashboard 阻塞。
  Future<DeviceOverview> loadOverview(
    String deviceId, {
    String? androidVersion,
    bool allowCachedFallback = true,
  }) async {
    try {
      final basicScript = '''
echo "===UNAME==="
uname -r
echo "===PAGESIZE==="
getconf PAGE_SIZE 2>/dev/null
echo "===NPROC==="
nproc
echo "===WMSIZE==="
wm size
echo "===WMDENSITY==="
wm density
echo "===MEMINFO==="
cat /proc/meminfo
echo "===DF==="
df -k /data
echo "===BATTERY==="
dumpsys battery
echo "===IP==="
ip addr show wlan0
${SamsungProductName.probe}
echo "===DEVICESTATES==="
cmd device_state print-states
''';

      final settingsScript = '''
echo "===FONTSCALE==="
settings get system font_scale
echo "===WIFION==="
settings get global wifi_on
echo "===ANDROIDID==="
settings get secure android_id
echo "===AIRPLANEMODE==="
settings get global airplane_mode_on
echo "===MOBILEDATA==="
settings get global mobile_data
echo "===ACCESSIBILITY==="
settings get secure enabled_accessibility_services
echo "===WINDOWANIM==="
settings get global window_animation_scale
echo "===TRANSITIONANIM==="
settings get global transition_animation_scale
echo "===ANIMATORANIM==="
settings get global animator_duration_scale
echo "===SHOWTOUCHES==="
settings get system show_touches
echo "===LAYOUTBOUNDS==="
settings get global debug_layout
echo "===POINTERLOCATION==="
settings get system pointer_location
echo "===DEMOMODE==="
settings get global sysui_demo_allowed
echo "===VIEWATTRIBUTEINSPECTION==="
settings get global debug_view_attributes
''';

      // 保持概览能力只读：通过分组命令降低子进程创建开销从23个到6个
      final results = await Future.wait<AdbResult>([
        _adb.shellArgs(deviceId, ['getprop']),
        _adb.run(['-s', deviceId, 'get-serialno']),
        _adb.shell(deviceId, basicScript),
        _adb.shell(deviceId, settingsScript),
        _adb.shellArgs(deviceId, ['dumpsys', 'wifi']),
        _adb.shellArgs(deviceId, ['dumpsys', 'display']),
      ]);

      // 任一查询传输失败都不能用残缺字段替换完整缓存；统一走下方缓存回退。
      _checkQueryResults(results);

      final properties = _parseGetProp(results[0].stdout);
      final serialFromAdb = _clean(results[1].stdout);

      final basicSections = _parseSections(results[2].stdout);
      final settingsSections = _parseSections(results[3].stdout);

      final kernel = _clean(basicSections['UNAME'] ?? '');
      final cores = _clean(basicSections['NPROC'] ?? '');
      final size = _parseWmSize(basicSections['WMSIZE'] ?? '');
      final density = _parseWmDensity(basicSections['WMDENSITY'] ?? '');
      final fontScale = _formatScale(
        _clean(settingsSections['FONTSCALE'] ?? ''),
      );
      final memory = DeviceMemoryInfo.parse(basicSections['MEMINFO'] ?? '');
      final storage = _parseStorage(basicSections['DF'] ?? '');
      final battery = DeviceBatteryInfo.fromAndroidDump(
        basicSections['BATTERY'] ?? '',
      );
      final network = basicSections['IP'] ?? '';
      final wifiDump = results[4].stdout;
      final displayDump = results[5].stdout;
      final wifiOnRaw = _clean(settingsSections['WIFION'] ?? '');
      final androidIdRaw = _clean(settingsSections['ANDROIDID'] ?? '');
      final airplaneModeOnRaw = _clean(settingsSections['AIRPLANEMODE'] ?? '');
      final mobileDataOnRaw = _clean(settingsSections['MOBILEDATA'] ?? '');
      final accessibilityServicesRaw = (settingsSections['ACCESSIBILITY'] ?? '')
          .trim();
      final windowAnimRaw = _formatAnimScale(
        _clean(settingsSections['WINDOWANIM'] ?? ''),
      );
      final transitionAnimRaw = _formatAnimScale(
        _clean(settingsSections['TRANSITIONANIM'] ?? ''),
      );
      final animatorAnimRaw = _formatAnimScale(
        _clean(settingsSections['ANIMATORANIM'] ?? ''),
      );
      final hwuiProfile = properties['debug.hwui.profile']?.trim() ?? 'false';
      final showTouchesRaw = _clean(settingsSections['SHOWTOUCHES'] ?? '');
      final pointerLocationRaw = _clean(
        settingsSections['POINTERLOCATION'] ?? '',
      );
      final demoModeRaw = _clean(settingsSections['DEMOMODE'] ?? '');
      final layoutBoundsRaw = _clean(settingsSections['LAYOUTBOUNDS'] ?? '');
      final viewAttributeInspectionRaw = _clean(
        settingsSections['VIEWATTRIBUTEINSPECTION'] ?? '',
      );

      final abi = _firstValue(properties, ['ro.product.cpu.abi', 'ro.cpu.abi']);
      final deviceCode = _firstValue(properties, [
        'ro.product.device',
        'ro.product.vendor.device',
      ]);

      final logicalDensity = AndroidDisplayParser.densityQualifier(
        density.current != '-' ? density.current : density.physical,
      );
      final refreshRate = AndroidDisplayParser.refreshRate(displayDump);

      final brand = _firstValue(properties, [
        'ro.product.brand',
        'ro.product.vendor.brand',
      ]);
      final model = _firstValue(properties, [
        'ro.product.model',
        'ro.product.vendor.model',
      ]);
      final overview = DeviceOverview(
        name: _firstValue(properties, [
          'ro.config.marketing_name', // 华为/荣耀等设备的营销名称/产品名称
          'ro.product.marketname',
          'ro.product.vendor.marketname',
          'ro.vendor.oplus.market.name', // ColorOS 的厂商商品名属性
          'ro.oppo.market.name', // 旧版 ColorOS 在 OPPO 命名空间提供商品名
        ], fallback: SamsungProductName.parse(basicSections, brand) ?? model),
        brand: brand,
        manufacturer: _firstValue(properties, [
          'ro.product.manufacturer',
          'ro.product.vendor.manufacturer',
        ]),
        model: model,
        serial: _firstValue(properties, [
          'ro.serialno',
          'ro.boot.serialno',
        ], fallback: serialFromAdb),
        androidId: androidIdRaw,
        androidVersion: () {
          if (androidVersion != null &&
              androidVersion.isNotEmpty &&
              androidVersion != '-') {
            return androidVersion;
          }
          final release = _firstValue(properties, ['ro.build.version.release']);
          final sdk = _firstValue(properties, ['ro.build.version.sdk']);
          return 'Android $release (API $sdk)';
        }(),
        customOs: AndroidVersionHelper.getCustomOsVersion(properties) ?? '-',
        deviceCode: AndroidVersionHelper.getDeviceCodename(properties) ?? '-',
        kernelVersion: kernel,
        pageSizeBytes: switch (basicSections['PAGESIZE']) {
          '4096' => 4096,
          '16384' => 16384,
          _ => null,
        },
        processor: _formatProcessor(deviceCode, cores, abi),
        storage: storage,
        memory: memory.total,
        memoryUsed: memory.used,
        battery: battery,
        physicalResolution: formatDisplayResolution(
          size.physical,
          density: density.physical,
        ),
        foldableDisplays: results[5].isSuccess
            ? FoldableDisplayParser.parse(
                displayDump,
                properties: properties,
                deviceStates: basicSections['DEVICESTATES'] ?? '',
              )
            : null,
        resolution: formatDisplayResolution(
          size.current,
          density: density.current,
        ),
        logicalDensity: logicalDensity,
        refreshRate: refreshRate,
        fontScale: fontScale,
        wifi: _parseWifiName(wifiDump),
        wifiEnabled: wifiOnRaw == '1',
        ipAddress: _parseIpAddress(network),
        macAddress: _parseMacAddress(network),
        airplaneModeEnabled: airplaneModeOnRaw == '1',
        mobileDataEnabled: mobileDataOnRaw == '1',
        talkbackEnabled: accessibilityServicesRaw.contains('talkback'),
        windowAnimationScale: windowAnimRaw,
        transitionAnimationScale: transitionAnimRaw,
        animatorDurationScale: animatorAnimRaw,
        rawResolution: size.current,
        hwuiProfile: hwuiProfile,
        layoutBoundsEnabled:
            layoutBoundsRaw == '1' ||
            properties['debug.layout']?.trim() == 'true',
        showTouchesEnabled: showTouchesRaw == '1',
        pointerLocationEnabled: pointerLocationRaw == '1',
        demoModeEnabled: demoModeRaw == '1',
        viewAttributeInspectionEnabled: viewAttributeInspectionRaw == '1',
      );

      // 保存到本地缓存
      await saveToCache(deviceId, overview, collectedAt: DateTime.now().toUtc());

      return overview;
    } catch (e) {
      if (!allowCachedFallback) rethrow;
      final cached = await loadFromCache(deviceId);
      if (cached != null) {
        return cached;
      }
      rethrow;
    }
  }

  /// serial 有属性回退；旧系统不支持脚本末尾的可选命令时，保留已采集内容。
  void _checkQueryResults(List<AdbResult> results) {
    for (final index in [0, 2, 3, 4, 5]) {
      final result = results[index];
      if (result.isSuccess) continue;
      final lastSection = switch (index) {
        2 => '===DEVICESTATES===',
        3 => '===VIEWATTRIBUTEINSPECTION===',
        _ => null,
      };
      if (result.exitCode != 124 &&
          lastSection != null &&
          result.stdout.contains(lastSection)) {
        continue;
      }
      throw AdbException(result.message);
    }
  }

  /// 解析 Android getprop 的 `[key]: [value]` 输出。
  Map<String, String> _parseGetProp(String output) {
    return AndroidVersionHelper.parseGetProp(output);
  }

  /// 返回第一个非空且不是 unknown 的属性值。
  String _firstValue(
    Map<String, String> properties,
    List<String> keys, {
    String fallback = '-',
  }) {
    for (final key in keys) {
      final value = properties[key]?.trim();
      if (value != null && value.isNotEmpty && value != 'unknown') {
        return value;
      }
    }
    return fallback.isEmpty ? '-' : fallback;
  }

  /// 从 `wm size` 解析物理尺寸和 override 尺寸。
  _WmSize _parseWmSize(String output) {
    final physical = _matchFirst(output, r'Physical size:\s*(\d+x\d+)');
    final override = _matchFirst(output, r'Override size:\s*(\d+x\d+)');
    return _WmSize(
      physical: physical,
      current: override == '-' ? physical : override,
    );
  }

  /// 从 `wm density` 解析物理密度和 override 密度。
  _WmDensity _parseWmDensity(String output) {
    final physical = _matchFirst(output, r'Physical density:\s*(\d+)');
    final override = _matchFirst(output, r'Override density:\s*(\d+)');
    return _WmDensity(
      physical: physical,
      current: override == '-' ? physical : override,
    );
  }

  /// 将 `df -k /data` 转换为已用/总量存储摘要。
  String _parseStorage(String output) {
    // Android toybox df 输出 1K-blocks、Used、Available 列。
    // 这里格式化为“已用 / 总量”，更适合快速查看设备状态。
    final lines = output
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList(growable: false);
    if (lines.length < 2) {
      return '-';
    }
    final columns = lines.last.split(RegExp(r'\s+'));
    if (columns.length < 3) {
      return '-';
    }
    final totalKb = int.tryParse(columns[1]);
    final usedKb = int.tryParse(columns[2]);
    if (totalKb == null || usedKb == null) {
      return '-';
    }
    return '${_formatGb(usedKb * 1024)} / ${_formatGb(totalKb * 1024)}';
  }

  /// 从不同 Android 版本的 dumpsys 输出中提取当前 Wi-Fi SSID。
  String _parseWifiName(String output) {
    // 不同 Android 版本打印 Wi-Fi 状态的格式不同；这里同时覆盖
    // cmd/dumpsys 风格的 "SSID: name" 和 WifiInfo toString 输出。
    final candidates = [
      // 优先匹配当前活跃连接的 mWifiInfo/WifiInfo 或 mNetworkInfo 字段中的 SSID
      _matchFirst(output, r'(?:mWifiInfo|WifiInfo)[^\n]*?SSID:\s*"([^"\n]+)"'),
      _matchFirst(output, r'(?:mWifiInfo|WifiInfo)[^\n]*?SSID:\s*([^,\n]+)'),
      _matchFirst(output, r'mNetworkInfo[^\n]*?extra:\s*"([^"\n]+)"'),
      // 兜底匹配普通 SSID 格式
      _matchFirst(output, r'SSID:\s*"([^"\n]+)"'),
      _matchFirst(output, r'SSID:\s*([^,\n]+)'),
    ];
    for (final candidate in candidates) {
      final value = candidate.replaceAll('"', '').trim();
      if (value.isNotEmpty &&
          value != '-' &&
          value != '<unknown ssid>' &&
          value != '0x') {
        return value;
      }
    }
    return '-';
  }

  /// 从 wlan0 网卡输出中提取 IPv4 地址。
  String _parseIpAddress(String output) {
    return _matchFirst(output, r'inet\s+(\d+\.\d+\.\d+\.\d+)');
  }

  /// 从网卡输出中提取 wlan0 MAC 地址。
  String _parseMacAddress(String output) {
    return _matchFirst(
      output,
      r'link/ether\s+([0-9a-fA-F:]{17})',
    ).toLowerCase();
  }

  /// 将设备代号、CPU 核心数和 ABI 合并为可读的处理器信息。
  String _formatProcessor(String deviceCode, String cores, String abi) {
    final parts = [
      if (deviceCode != '-') deviceCode,
      if (cores != '-') '$cores cores',
      if (abi != '-') '($abi)',
    ];
    return parts.isEmpty ? '-' : parts.join(' ');
  }

  /// 保留已有调用入口，屏幕格式化统一交给只读解析器。
  static String formatDisplayResolution(String size, {String density = '-'}) {
    return AndroidDisplayParser.formatResolution(size, density: density);
  }

  String _formatAnimScale(String raw) {
    final cleaned = raw.trim();
    if (cleaned.isEmpty ||
        cleaned == 'null' ||
        cleaned == 'Setting not found') {
      return '1.0';
    }
    return cleaned;
  }

  /// 将 Android 字体缩放格式化为 `x` 倍率。
  String _formatScale(String raw) {
    final value = double.tryParse(raw);
    if (value == null) {
      return raw.isEmpty ? '-' : raw;
    }
    final text = value == value.roundToDouble()
        ? value.toStringAsFixed(0)
        : value.toStringAsFixed(2).replaceAll(RegExp(r'0+$'), '');
    return '${text}x';
  }

  /// 手机存储和内存数值较大，因此使用 GB 格式化字节数。
  String _formatGb(int bytes) {
    final gb = bytes / 1024 / 1024 / 1024;
    return '${gb.toStringAsFixed(2)}G';
  }

  /// 返回正则第一个捕获组；不存在时返回 `-`。
  String _matchFirst(String output, String pattern) {
    return RegExp(pattern, dotAll: true).firstMatch(output)?.group(1)?.trim() ??
        '-';
  }

  /// 规范化单行命令输出。
  String _clean(String output) {
    final lines = output.trim().split('\n');
    return lines.isEmpty ? '-' : lines.first.trim();
  }

  /// 将由 ===SECTION=== 标签分割的 stdout 解析为以 section 名字为 key 的 map。
  Map<String, String> _parseSections(String output) {
    final sections = <String, String>{};
    final lines = output.split('\n');
    String? currentKey;
    final buffer = StringBuffer();

    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.startsWith('===') && trimmed.endsWith('===')) {
        if (currentKey != null) {
          sections[currentKey] = buffer.toString().trim();
          buffer.clear();
        }
        currentKey = trimmed.substring(3, trimmed.length - 3).trim();
      } else {
        buffer.writeln(line);
      }
    }
    if (currentKey != null) {
      sections[currentKey] = buffer.toString().trim();
    }
    return sections;
  }
}

/// `wm size` 的物理值和当前值。
class _WmSize {
  const _WmSize({required this.physical, required this.current});

  final String physical;
  final String current;
}

/// `wm density` 的物理值和当前值。
class _WmDensity {
  const _WmDensity({required this.physical, required this.current});

  final String physical;
  final String current;
}
