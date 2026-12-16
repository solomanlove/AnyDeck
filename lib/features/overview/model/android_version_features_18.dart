import 'package:material_ui/material_ui.dart';

import 'android_version_distribution_data.dart';

/// Android 18 尚处于 Beta 阶段，Google 的设备分布快照未收录 API 38。
const kAndroid18Beta = AndroidDistributionItem(
  platformVersion: '18',
  codename: 'D',
  apiLevel: 38,
  preview: 'Beta 1',
  cumulativeDistribution: null,
  barColor: Color(0xFF81C784),
  releaseDateZh: '2026年12月3日',
  releaseDateEn: 'December 3, 2026',
  summaryUrl: 'https://developer.android.com/about/versions/18/release-notes',
  featureSections: kAndroid18Features,
);

/// 根据 Android Developers 的 SDK 配置和行为变更说明区分系统与目标版本影响。
/// https://developer.android.com/about/versions/18/features-and-changes
/// https://developer.android.com/about/versions/18/setup-sdk
const kAndroid18Features = [
  AndroidFeatureSection(
    title: 'Developer Impact & Migration',
    titleZh: '开发影响与适配要求',
    columnIndex: 0,
    items: [
      'Beta 1 uses compileSdkPreview = "Dev". Set targetSdkPreview = "Dev" to test behavior changes gated by API 38.',
      'Regardless of target SDK, some background processes without visible UI now have soft memory limits. Release hidden UI caches and test on devices with different amounts of RAM.',
      'For apps targeting API 38, WebView blocks content:// URLs by default. Check local images and embedded pages.',
    ],
    itemsZh: [
      'Beta 1 使用 compileSdkPreview = "Dev" 编译。要测试面向 API 38 的行为变更，请设置 targetSdkPreview = "Dev"。',
      '部分无可见界面的后台进程受内存软限制，适用于所有 target SDK。界面隐藏后应释放缓存，并在不同内存档位的设备上回归。',
      '面向 API 38 时，WebView 默认禁止访问 content://，需检查本地图片和嵌入页面。',
    ],
  ),
  AndroidFeatureSection(
    title: 'Preview SDK and emulator',
    titleZh: '预览版 SDK 与模拟器',
    items: [
      'Use Android Studio Rabbit 3 (2026.2.3 RC 2) or later. Select the Dev system image for the x86_64 or arm64 emulator.',
      'Beta 1 adds Photo Picker customization and format conversion. Test selection and decoding with different media types.',
    ],
    itemsZh: [
      '请使用 Android Studio Rabbit 3（2026.2.3 RC 2）或更高版本，在模拟器中选择名为 Dev 的 x86_64 或 arm64 系统镜像。',
      'Beta 1 支持定制 Photo Picker 和转换媒体格式，建议覆盖多种媒体类型的选择与解码。',
    ],
  ),
];
