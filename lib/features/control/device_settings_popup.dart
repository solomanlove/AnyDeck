import 'dart:math';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/theme/app_theme.dart';
import '../../core/adb/adb_result.dart';
import '../../core/device_info/device_overview.dart';
import '../../core/providers/app_providers.dart';
import '../widgets/dashboard_snack.dart';
import 'deeplink_feedback.dart';

part 'device_settings_widgets.dart';

/// 投屏窗口与控制 Tab 复用的手机快捷设置弹窗。
class DeviceSettingsPopup extends ConsumerStatefulWidget {
  const DeviceSettingsPopup({
    super.key,
    required this.deviceId,
    this.isHarmony = false,
  });

  final String deviceId;
  final bool isHarmony;

  @override
  ConsumerState<DeviceSettingsPopup> createState() =>
      _DeviceSettingsPopupState();
}

class _DeviceSettingsPopupState extends ConsumerState<DeviceSettingsPopup> {
  static const List<double> _fontScaleValues = [0.80, 1.00, 1.20, 1.40, 1.60];
  static const List<int> _densityValues = [280, 320, 360, 400, 440, 480, 560];

  bool _darkModeEnabled = false;
  double? _fontScaleIndex;
  double? _densityIndex;

  int? _parseDpi(String resolutionText) {
    final match = RegExp(r'\((\d+)dpi\)').firstMatch(resolutionText);
    if (match == null) {
      return null;
    }
    return int.tryParse(match.group(1)!);
  }

  int _nearestDensityIndex(int? dpi) {
    if (dpi == null) {
      return 3;
    }
    var nearestIndex = 0;
    var nearestDistance = double.infinity;
    for (var i = 0; i < _densityValues.length; i++) {
      final distance = (_densityValues[i] - dpi).abs().toDouble();
      if (distance < nearestDistance) {
        nearestDistance = distance;
        nearestIndex = i;
      }
    }
    return nearestIndex;
  }

  int _nearestFontScaleIndex(double scale) {
    var nearestIndex = 1;
    var nearestDistance = double.infinity;
    for (var i = 0; i < _fontScaleValues.length; i++) {
      final distance = (_fontScaleValues[i] - scale).abs();
      if (distance < nearestDistance) {
        nearestDistance = distance;
        nearestIndex = i;
      }
    }
    return nearestIndex;
  }

  Future<void> _runAction(Future<AdbResult> future) async {
    final result = await future;
    if (!mounted) {
      return;
    }
    DashboardSnack.show(context, result.message, isError: !result.isSuccess);
    if (result.isSuccess) {
      ref.invalidate(deviceOverviewProvider(widget.deviceId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final overviewAsync = widget.isHarmony
        ? null
        : ref.watch(deviceOverviewProvider(widget.deviceId));
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? const Color(0xff1e1e1e) : Colors.white;

    return AlertDialog(
      backgroundColor: cardColor,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      titlePadding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      contentPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      title: Row(
        children: [
          Icon(
            Icons.settings,
            color: Theme.of(context).appColors.toolbarForeground,
            size: 20,
          ),
          const SizedBox(width: 8),
          Text(
            context.l10n.t('deviceSettings'),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: SingleChildScrollView(
          child: widget.isHarmony
              ? _buildHarmonySettings(context)
              : overviewAsync!.when(
                  loading: () => const SizedBox(
                    height: 180,
                    child: Center(child: CircularProgressIndicator()),
                  ),
                  error: (error, stack) => SizedBox(
                    height: 180,
                    child: Center(
                      child: Text(error.toString(), textAlign: TextAlign.center),
                    ),
                  ),
                  data: (overview) => _buildSettings(context, overview),
                ),
        ),
      ),
    );
  }

  Widget _buildHarmonySettings(BuildContext context) {
    final actions = ref.read(deviceActionServiceProvider);
    return _ShortcutSettingGrid(
      title: context.l10n.t('mirrorSystemNavigation'),
      actions: [
        _ShortcutSettingAction(
          icon: CupertinoIcons.settings,
          label: context.l10n.t('deeplinkSettings'),
          onPressed: () => runDeeplinkAction(
            context,
            ref,
            actions.openMainSettings(widget.deviceId),
          ),
        ),
        _ShortcutSettingAction(
          icon: CupertinoIcons.wifi,
          label: context.l10n.t('deeplinkWifi'),
          onPressed: () => runDeeplinkAction(
            context,
            ref,
            actions.openWifiSettings(widget.deviceId),
          ),
        ),
        _ShortcutSettingAction(
          icon: CupertinoIcons.square_grid_2x2,
          label: context.l10n.t('deeplinkApps'),
          onPressed: () => runDeeplinkAction(
            context,
            ref,
            actions.openManageApplicationsSettings(widget.deviceId),
          ),
        ),
      ],
    );
  }

  Widget _buildSettings(BuildContext context, DeviceOverview overview) {
    final actions = ref.read(deviceActionServiceProvider);
    final fontScale =
        double.tryParse(overview.fontScale.replaceAll('x', '')) ?? 1.0;
    final fontIndex =
        _fontScaleIndex ?? _nearestFontScaleIndex(fontScale).toDouble();
    final dpi = _parseDpi(overview.resolution);
    final densityIndex = _densityIndex ?? _nearestDensityIndex(dpi).toDouble();
    final shortcutActions = [
      _ShortcutSettingAction(
        icon: Icons.developer_mode,
        label: context.l10n.t('deeplinkDeveloperOptions'),
        onPressed: () => runDeeplinkAction(
          context,
          ref,
          actions.openDeveloperSettings(widget.deviceId),
        ),
      ),
      _ShortcutSettingAction(
        icon: CupertinoIcons.wifi,
        label: context.l10n.t('deeplinkWifi'),
        onPressed: () => runDeeplinkAction(
          context,
          ref,
          actions.openWifiSettings(widget.deviceId),
        ),
      ),
      _ShortcutSettingAction(
        icon: CupertinoIcons.settings,
        label: context.l10n.t('deeplinkSettings'),
        onPressed: () => runDeeplinkAction(
          context,
          ref,
          actions.openMainSettings(widget.deviceId),
        ),
      ),
      _ShortcutSettingAction(
        icon: CupertinoIcons.info_circle,
        label: context.l10n.t('deeplinkDeviceInfo'),
        onPressed: () => runDeeplinkAction(
          context,
          ref,
          actions.openDeviceInfoSettings(widget.deviceId),
        ),
      ),
      _ShortcutSettingAction(
        icon: CupertinoIcons.globe,
        label: context.l10n.t('deeplinkLanguages'),
        onPressed: () => runDeeplinkAction(
          context,
          ref,
          actions.openLocaleSettings(widget.deviceId),
        ),
      ),
      _ShortcutSettingAction(
        icon: CupertinoIcons.square_grid_2x2,
        label: context.l10n.t('deeplinkApps'),
        onPressed: () => runDeeplinkAction(
          context,
          ref,
          actions.openManageApplicationsSettings(widget.deviceId),
        ),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ShortcutSettingGrid(
          title: context.l10n.t('deeplink'),
          actions: shortcutActions,
        ),
        const SizedBox(height: 16),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _SettingLabel(context.l10n.t('layoutHelper')),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _ToggleSettingButton(
                  iconOn: CupertinoIcons.moon_fill,
                  iconOff: CupertinoIcons.sun_max,
                  label: context.l10n.t('darkLightToggle'),
                  value: _darkModeEnabled,
                  onChanged: (value) async {
                    setState(() => _darkModeEnabled = value);
                    await _runAction(actions.setDarkMode(widget.deviceId, value));
                  },
                ),
                _ToggleSettingButton(
                  iconOn: CupertinoIcons.square_grid_2x2_fill,
                  iconOff: CupertinoIcons.square,
                  label: context.l10n.t('layoutBoundsToggle'),
                  value: overview.layoutBoundsEnabled,
                  onChanged: (value) =>
                      _runAction(actions.toggleLayoutBounds(widget.deviceId, value)),
                ),
                _ToggleSettingButton(
                  iconOn: CupertinoIcons.hand_point_left_fill,
                  iconOff: CupertinoIcons.hand_point_left,
                  label: context.l10n.t('showTouchesToggle'),
                  value: overview.showTouchesEnabled,
                  onChanged: (value) =>
                      _runAction(actions.setShowTouches(widget.deviceId, value)),
                ),
                _ToggleSettingButton(
                  iconOn: CupertinoIcons.pencil,
                  iconOff: CupertinoIcons.pencil,
                  label: context.l10n.t('pointerLocationToggle'),
                  value: overview.pointerLocationEnabled,
                  onChanged: (value) =>
                      _runAction(actions.setPointerLocation(widget.deviceId, value)),
                ),
                _ToggleSettingButton(
                  iconOn: CupertinoIcons.play_rectangle_fill,
                  iconOff: CupertinoIcons.play_rectangle,
                  label: context.l10n.t('demoModeToggle'),
                  value: overview.demoModeEnabled,
                  onChanged: (value) =>
                      _runAction(actions.setDemoMode(widget.deviceId, value)),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 16),
        _SliderSettingRow(
          label: context.l10n.t('fontScaleLabel'),
          value: fontIndex,
          max: (_fontScaleValues.length - 1).toDouble(),
          divisions: _fontScaleValues.length - 1,
          valueText: _fontScaleValues[fontIndex.round()].toStringAsFixed(2),
          onChanged: (value) => setState(() => _fontScaleIndex = value),
          onChangeEnd: (value) async {
            final target = _fontScaleValues[value.round()];
            await _runAction(actions.setFontScale(widget.deviceId, target));
            if (mounted) {
              setState(() => _fontScaleIndex = null);
            }
          },
        ),
        const SizedBox(height: 14),
        _SliderSettingRow(
          label: context.l10n.t('displaySizeQuickLabel'),
          value: densityIndex,
          max: (_densityValues.length - 1).toDouble(),
          divisions: _densityValues.length - 1,
          valueText: '${_densityValues[densityIndex.round()]} dpi',
          onChanged: (value) => setState(() => _densityIndex = value),
          onChangeEnd: (value) async {
            final target = _densityValues[value.round()];
            await _runAction(
              actions.setDisplayDensity(widget.deviceId, target),
            );
            if (mounted) {
              setState(() => _densityIndex = null);
            }
          },
          trailing: IconButton(
            tooltip: context.l10n.t('displayDensityReset'),
            onPressed: () =>
                _runAction(actions.resetDisplayDensity(widget.deviceId)),
            icon: const Icon(CupertinoIcons.refresh, size: 18),
          ),
        ),
      ],
    );
  }
}

class _ShortcutSettingAction {
  const _ShortcutSettingAction({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
}
