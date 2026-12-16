/// 跨平台版本与生态分布所支持的平台类型枚举与元数据定义。
enum PlatformDistributionType {
  /// Android 平台与 API 版本分布
  android,

  /// HarmonyOS 鸿蒙版本与 API 版本分布
  harmony,

  /// Apple iOS 版本采用率与工具链分布
  ios,
}

/// 平台元数据与配置扩展
extension PlatformDistributionTypeExt on PlatformDistributionType {
  /// 平台的英文标识符
  String get id {
    switch (this) {
      case PlatformDistributionType.android:
        return 'android';
      case PlatformDistributionType.harmony:
        return 'harmony';
      case PlatformDistributionType.ios:
        return 'ios';
    }
  }

  /// 平台的显示名称
  String get displayName {
    switch (this) {
      case PlatformDistributionType.android:
        return 'Android';
      case PlatformDistributionType.harmony:
        return 'HarmonyOS';
      case PlatformDistributionType.ios:
        return 'iOS';
    }
  }

  /// 标题本地化对应的 key
  String get titleL10nKey {
    switch (this) {
      case PlatformDistributionType.android:
        return 'androidApiDistribution';
      case PlatformDistributionType.harmony:
        return 'harmonyApiDistribution';
      case PlatformDistributionType.ios:
        return 'iosApiDistribution';
    }
  }

  /// 各平台最新占比样本日期。系统发布与工具链更新不改变采样时间。
  String get lastUpdatedDate {
    switch (this) {
      case PlatformDistributionType.android:
        return '2026-10-01';
      case PlatformDistributionType.harmony:
        return '2026-12-01';
      case PlatformDistributionType.ios:
        return '2026-11-30';
    }
  }

  /// 数据口径与来源提示文案（中文）
  String get flagNoticeZh {
    switch (this) {
      case PlatformDistributionType.android:
        return '';
      case PlatformDistributionType.harmony:
        return '华为官网存量 API 占比';
      case PlatformDistributionType.ios:
        return 'iOS 27 采用率来自 TelemetryDeck';
    }
  }

  /// 数据口径与来源提示文案（英文）
  String get flagNoticeEn {
    switch (this) {
      case PlatformDistributionType.android:
        return '';
      case PlatformDistributionType.harmony:
        return 'Huawei official API share';
      case PlatformDistributionType.ios:
        return 'iOS 27 adoption from TelemetryDeck';
    }
  }

  /// 根据语言代码返回提示文案
  String localizedFlagNotice(String langCode) {
    return langCode.toLowerCase().startsWith('zh') ? flagNoticeZh : flagNoticeEn;
  }
}
