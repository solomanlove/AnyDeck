import 'package:xml/xml.dart';

/// 从三星系统配置读取出厂商品名，避免将用户可修改的设备昵称当作机型。
abstract final class SamsungProductName {
  static const _path = '/system/etc/floating_feature.xml';
  static const _tag = 'SEC_FLOATING_FEATURE_SETTINGS_CONFIG_BRAND_NAME';
  static const _section = 'SAMSUNGNAME';

  /// 嵌入已有的概览查询，只传回目标行，其他设备无需执行 grep。
  static const probe =
      '''
if [ -r $_path ]; then
  echo "===$_section==="
  grep -m 1 '<$_tag>' $_path 2>/dev/null
fi''';

  /// 配置缺失、内容截断或占位值均交给调用方回退到硬件型号。
  static String? parse(Map<String, String> sections, String brand) {
    final xml = sections[_section];
    if (xml == null || brand.toLowerCase() != 'samsung') return null;
    if (!xml.startsWith('<$_tag>') || !xml.endsWith('</$_tag>')) return null;
    try {
      final name = XmlDocument.parse(xml).rootElement.innerText.trim();
      return switch (name.toLowerCase()) {
        '' || '-' || 'unknown' || 'null' => null,
        _ => name,
      };
    } on XmlException {
      return null;
    }
  }
}
