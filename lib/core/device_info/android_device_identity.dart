part of 'device_info_service.dart';

/// 设备发现与完整概览共用商品名解析。列表只补缺失字段，不触发整组概览命令。
extension AndroidDeviceIdentity on DeviceInfoService {
  static const _names = [
    'ro.config.marketing_name', // 华为、荣耀
    'ro.product.marketname',
    'ro.product.vendor.marketname',
    'ro.vendor.oplus.market.name', // 新版 ColorOS
    'ro.oppo.market.name', // 旧版 ColorOS
  ];
  static const _brands = ['ro.product.brand', 'ro.product.vendor.brand'];
  static const _models = ['ro.product.model', 'ro.product.vendor.model'];
  static const _manufacturers = [
    'ro.product.manufacturer',
    'ro.product.vendor.manufacturer',
  ];

  // grep 的参数仅来自固定的属性白名单，不拼接设备输出或用户输入。
  static final _filters = [
    for (final key in [..._names, ..._brands, ..._models, ..._manufacturers])
      "-e '[$key]:'",
  ].join(' ');
  static final _probe =
      'echo "===PROPERTIES==="\n'
      'getprop | grep -F $_filters\n'
      '${SamsungProductName.probe}';

  ({String? name, String model, String brand, String manufacturer})
  _parseIdentity(Map<String, String> properties, Map<String, String> sections) {
    final brand = _firstValue(properties, _brands);
    final model = _firstValue(properties, _models);
    final name = _firstValue(
      properties,
      _names,
      fallback: SamsungProductName.parse(sections, brand) ?? '-',
    );
    return (
      name: name == '-' || name == model || name.toLowerCase() == 'null'
          ? null
          : name,
      model: model,
      brand: brand,
      manufacturer: _firstValue(properties, _manufacturers),
    );
  }

  /// 只在同一物理设备的各通道都没有商品名时查询，成功写回后通知列表更新。
  Future<bool> fillMissingProductName(
    String id,
    String serial, {
    bool Function()? isActive,
  }) async {
    final cached = await loadCachedDisplayIdentity(serial);
    if (cached.name != null || isActive?.call() == false) return false;
    final result = await _adb.shell(id, _probe);
    if (!result.isSuccess || isActive?.call() == false) return false;
    final sections = _parseSections(result.stdout);
    final identity = _parseIdentity(
      _parseGetProp(sections['PROPERTIES'] ?? ''),
      sections,
    );
    if (identity.name == null) return false;
    return _cache.updateIdentity(
      id,
      serial: serial,
      name: identity.name,
      model: identity.model,
      brand: identity.brand,
      manufacturer: identity.manufacturer,
    );
  }
}
