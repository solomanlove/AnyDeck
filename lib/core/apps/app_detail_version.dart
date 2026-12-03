/// 详情页共用的版本行。保留原版本名，仅规范前缀和版本码的显示格式。
String formatAppDetailVersion(
  String? versionName,
  String? versionCode, {
  required String missing,
}) {
  final name = versionName?.trim() ?? '';
  final code = versionCode?.trim() ?? '';
  final hasCode = code.isNotEmpty && code.toLowerCase() != 'null';
  if (name.isEmpty || name.toLowerCase() == 'null') {
    return hasCode && code != '0' ? code : missing;
  }
  final version = name.toLowerCase().startsWith('v')
      ? 'v${name.substring(1)}'
      : 'v$name';
  return hasCode ? '$version（$code）' : version;
}
