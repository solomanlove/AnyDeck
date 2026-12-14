import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_localizations.dart';

/// 在设置分类或版本标题旁标记可用更新；[version] 是带 v 前缀的目标版本。
class UpdateNoticeDot extends StatelessWidget {
  const UpdateNoticeDot({super.key, required this.version});
  final String version;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: context.l10n.t('updateAvailable').replaceAll('{version}', version),
    child: Badge(
      smallSize: 8,
      backgroundColor: Theme.of(context).colorScheme.primary,
    ),
  );
}
