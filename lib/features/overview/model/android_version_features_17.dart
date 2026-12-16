import 'android_version_distribution_data.dart';

/// Android 17 已核验的官方资料摘要；不以预测替代发布状态。
/// 来源：https://developer.android.com/about/versions/17/behavior-changes-17
/// 季度更新以 Android Developers 的 QPR2 公告和 QPR3 发布说明为准。
const List<AndroidFeatureSection> kAndroid17Features = [
  AndroidFeatureSection(
    title: 'Developer Impact & Migration',
    titleZh: '开发影响与适配要求',
    columnIndex: 0,
    items: [
      'For target API 37, RemoteViews widget updates enforce a bitmap memory limit. Test responsive widget sizes.',
      'For target API 37, MessageQueue uses a lock-free implementation. Check libraries that reflect on private fields.',
      'For target API 37, LAN access requires ACCESS_LOCAL_NETWORK or a supported system device picker.',
      'Test both changes for all apps and changes gated by target SDK before migration.',
    ],
    itemsZh: [
      'target API 37：RemoteViews 小组件更新强制限制位图内存，需覆盖不同尺寸的小组件回归。',
      'target API 37：MessageQueue 使用无锁实现，排查反射其私有字段的第三方库。',
      'target API 37：局域网访问需要 ACCESS_LOCAL_NETWORK，或使用支持的系统设备选择器。',
      '迁移时分别验证影响所有应用的变更和仅针对 target SDK 生效的变更。',
    ],
  ),
  AndroidFeatureSection(
    title: 'Quarterly platform releases',
    titleZh: '季度平台更新',
    items: [
      'QPR2 (SDK 37.2) reached AOSP on December 3, 2026. Keep targetSdk at 37. Check SDK_INT >= 36 before reading SDK_INT_FULL for minor SDK APIs.',
      'QPR3 Beta 5.1 (December 10, 2026) is a preview for compatibility testing.',
    ],
    itemsZh: [
      '2026 年 12 月 3 日，QPR2（SDK 37.2）已发布至 AOSP。targetSdk 仍为 37，请先确认 SDK_INT >= 36，再读取 SDK_INT_FULL 判断小版本 API 是否可用。',
      'QPR3 Beta 5.1 于 2026 年 12 月 10 日发布，可用于兼容性测试。',
    ],
  ),
];
