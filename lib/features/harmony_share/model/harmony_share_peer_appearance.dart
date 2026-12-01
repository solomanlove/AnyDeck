import '../../../app/theme/app_icon.dart';
import '../../../core/device_info/brand_logo_helper.dart';
import '../../../core/nearby_share/share_core_client.dart';

/// 解析头像的品牌和形态。优先采用发现字段，旧摘要再识别名称中的品牌和型号。
class HarmonySharePeerAppearance {
  const HarmonySharePeerAppearance(this.logo, this.kind);

  final String? logo;
  final ShareDeviceKind kind;

  static RegExp _pattern(String pattern) =>
      RegExp(pattern, caseSensitive: false);

  static final _brands = {
    'apple': _pattern(
      r'苹果|\b(?:apple\b|macbook|imac|mac\s+(?:mini|studio|pro)|ipad|iphone)',
    ),
    'huawei': _pattern(
      r'华为|\b(?:huawei|matepad|matebook|nova\s*\d|pura\s*\d|mate\s*\d)',
    ),
    'honor': _pattern(r'荣耀|\b(?:honor|magicbook|magicpad|magic\s*v?\d)'),
    'oppo': _pattern(r'\boppo(?:\b|\d)'),
    'xiaomi': _pattern(r'小米|红米|\b(?:xiaomi|redmi|poco)'),
    'oneplus': _pattern(r'一加|\boneplus'),
    'vivo': _pattern(r'\b(?:vivo|iqoo)'),
    'samsung': _pattern(r'三星|\b(?:samsung|galaxy)'),
    'google': _pattern(r'谷歌|\b(?:google|pixel)'),
  };

  static final _kinds = {
    ShareDeviceKind.computer: _pattern(
      r'电脑|笔记本|台式机|\b(?:computer|desktop|laptop|notebook|pc|mac|imac|'
      r'macbook|matebook|magicbook|thinkpad|redmibook|galaxy\s*book)\b',
    ),
    ShareDeviceKind.tablet: _pattern(
      r'平板|\b(?:tablet|pad|ipad|matepad|magicpad|galaxy\s*tab)(?:\b|\d)',
    ),
    ShareDeviceKind.phone: _pattern(
      r'手机|\b(?:phone|smartphone|iphone)\b|'
      r'\b(?:iphone|nova|pura|mate|pixel|xiaomi|redmi(?:\s*note)?|honor|magic\s*v?|'
      r'galaxy\s*[saz]|reno|find\s*x|vivo\s*x|oneplus)\s*\d|(?:小米|红米|荣耀)\s*\d',
    ),
  };

  static String? _brandIn(String text) {
    for (final entry in _brands.entries) {
      if (entry.value.hasMatch(text)) return entry.key;
    }
    return null;
  }

  static ShareDeviceKind _kindIn(String name) {
    for (final entry in _kinds.entries) {
      if (entry.value.hasMatch(name)) return entry.key;
    }
    return ShareDeviceKind.unknown;
  }

  factory HarmonySharePeerAppearance.fromPeer(ShareCorePeer peer) {
    final name = peer.name.replaceAll('_', ' ');
    final reported = peer.brand.trim();
    final brand = reported.isEmpty ? _brandIn(name) : _brandIn(reported);
    final logo = brand == 'xiaomi'
        ? AppIcons.xiaomi
        : BrandLogoHelper.getBrandLogoAsset(brand ?? '');
    var kind = peer.kind;
    if (kind == ShareDeviceKind.unknown) {
      kind = peer.isComputer ? ShareDeviceKind.computer : _kindIn(name);
    }
    return HarmonySharePeerAppearance(logo, kind);
  }
}
