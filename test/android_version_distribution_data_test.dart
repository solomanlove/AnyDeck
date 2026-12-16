import 'package:flutter_test/flutter_test.dart';
import 'package:any_deck/features/overview/model/android_version_distribution_data.dart';

void main() {
  group('AndroidVersionDistributionData Tests', () {
    test('包含 Android 17 以及 Android 4.4 及以下完整版本', () {
      final items = AndroidVersionDistributionData.items;

      // 验证包含 Android 17
      final hasAndroid17 = items.any((i) => i.platformVersion == '17' && i.apiLevel == 37);
      expect(hasAndroid17, isTrue);

      // 验证包含 Android 4.4
      final hasAndroid44 = items.any((i) => i.platformVersion == '4.4' && i.apiLevel == 19);
      expect(hasAndroid44, isTrue);

      // 验证包含 4.4 以下核心历史版本 (4.3, 4.2, 4.1, 4.0, 3.0, 2.3, 2.2, 2.0, 1.6, 1.5, 1.0)
      final legacyVersions = ['4.3', '4.2', '4.1', '4.0', '3.0', '2.3', '2.2', '2.0', '1.6', '1.5', '1.0'];
      for (final version in legacyVersions) {
        final exists = items.any((i) => i.platformVersion == version);
        expect(exists, isTrue, reason: '必须包含 Android $version');
      }
    });

    test('各个版本均配置了版本发布日期', () {
      for (final item in AndroidVersionDistributionData.items) {
        expect(item.releaseDateZh.isNotEmpty, isTrue,
            reason: 'Android ${item.platformVersion} (API ${item.apiLevel}) 必须具备中文版本发布日期');
        expect(item.releaseDateEn.isNotEmpty, isTrue,
            reason: 'Android ${item.platformVersion} (API ${item.apiLevel}) 必须具备英文版本发布日期');
        expect(item.localizedReleaseDate('zh'), equals(item.releaseDateZh));
        expect(item.localizedReleaseDate('en'), equals(item.releaseDateEn));
      }
    });

    test('各个版本均包含对开发的影响 (Developer Impact) 分类', () {
      for (final item in AndroidVersionDistributionData.items) {
        final hasImpactSection = item.featureSections.any((s) =>
            s.title.toLowerCase().contains('developer impact') ||
            (s.titleZh != null && s.titleZh!.contains('开发影响')));
        expect(hasImpactSection, isTrue,
            reason: 'Android ${item.platformVersion} (API ${item.apiLevel}) 必须包含开发影响与适配要求分类');
      }
    });

    test('Android 15 明确包含 EdgeToEdge 适配和 16KB 页面内存对齐要求', () {
      final android15 = AndroidVersionDistributionData.findItem('15');
      expect(android15.apiLevel, equals(35));

      final impactSection = android15.featureSections.firstWhere(
        (s) => s.title.toLowerCase().contains('developer impact'),
      );

      final itemsZh = impactSection.itemsZh!;
      final hasEdgeToEdge = itemsZh.any((item) => item.contains('EdgeToEdge') || item.contains('边到边'));
      final has16KB = itemsZh.any((item) => item.contains('16KB') || item.contains('16 KB'));

      expect(hasEdgeToEdge, isTrue, reason: 'Android 15 开发影响中必须包含 EdgeToEdge 适配');
      expect(has16KB, isTrue, reason: 'Android 15 开发影响中必须包含 16KB 页面内存');
    });

    test('默认打开 Android 18 Beta，区分系统版本与 API 编号', () {
      expect(AndroidVersionDistributionData.findItem('17').apiLevel, equals(37));
      expect(AndroidVersionDistributionData.findItem('37').platformVersion, equals('17'));
      expect(AndroidVersionDistributionData.findItem('4.4').apiLevel, equals(19));
      expect(AndroidVersionDistributionData.findItem('1.0').apiLevel, equals(1));
      final latest = AndroidVersionDistributionData.items.last;
      expect(latest.platformVersion, '18');
      expect(latest.apiLevel, 38);
      expect(latest.preview, 'Beta 1');
      expect(latest.cumulativeDistributionText, isEmpty);
      expect(latest.summaryUrl, endsWith('/18/release-notes'));
      for (final input in [null, '', 'invalid_version', '18', 'Android 18', '38', 'API 38', 'api38']) {
        expect(AndroidVersionDistributionData.findItem(input), same(latest));
      }
      for (final input in ['API 18', 'api18']) {
        expect(AndroidVersionDistributionData.findItem(input).platformVersion, '4.3');
      }
    });

    test('Android Studio 累计统计随 API 级别升高而递减，未统计的预览版不计入', () {
      final data = AndroidVersionDistributionData.items;
      final shares = data.map((item) => item.cumulativeDistribution).whereType<double>();
      expect(shares, orderedEquals(shares.toList()..sort((a, b) => b.compareTo(a))));
      expect(AndroidVersionDistributionData.findItem('16').cumulativeDistributionText, '26.3%');
      expect(AndroidVersionDistributionData.findItem('17').cumulativeDistributionText, '0.9%');
    });

    test('localizedLastUpdatedDate 使用统计快照日期并正确本地化', () {
      expect(AndroidVersionDistributionData.localizedLastUpdatedDate('zh'),
          equals('2026年10月1日'));

      final testDate = DateTime(2026, 10, 13);
      expect(AndroidVersionDistributionData.localizedLastUpdatedDate('zh', testDate),
          equals('2026年10月13日'));
      expect(AndroidVersionDistributionData.localizedLastUpdatedDate('en', testDate),
          equals('October 13, 2026'));
    });
  });
}
