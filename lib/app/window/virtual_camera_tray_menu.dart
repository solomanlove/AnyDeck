import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tray_manager/tray_manager.dart';

import '../../core/providers/app_providers.dart';
import '../../core/virtual_camera/virtual_camera_controller.dart';
import '../../core/virtual_camera/virtual_camera_state.dart';
import '../../features/control/controller/virtual_camera_source.dart';
import '../l10n/app_localizations.dart';

/// 主窗口托盘的摄像头开关和来源菜单。仅在展开菜单或执行操作时读取原生共享状态。
class VirtualCameraTrayMenu {
  const VirtualCameraTrayMenu(this.container, this.l10n);

  final ProviderContainer container;
  final AppLocalizations l10n;

  /// 操作期间保持控制器存活，结束后由设置页等实际使用方决定是否继续轮询。
  Future<T> _withCamera<T>(
    FutureOr<T> Function(VirtualCameraState) action,
  ) async {
    final subscription = container.listen(virtualCameraProvider, (_, _) {});
    try {
      await container.read(virtualCameraProvider.notifier).refresh();
      return await action(subscription.read());
    } finally {
      subscription.close();
    }
  }

  bool _supportsCamera(String id) =>
      (container.read(deviceSdkVersionProvider(id)) ?? 0) >= 31;

  Future<List<MenuItem>> items() => _withCamera((camera) {
    final phones = container.read(cameraPhonesProvider);
    // 设置中可能正在查看其他手机。开关和勾选项都应指向会议正在使用的来源。
    final id = camera.enabled
        ? camera.deviceId
        : container.read(settingsCameraDeviceProvider);
    final selected = id == null
        ? null
        : (
            deviceId: id,
            front: camera.enabled
                ? camera.front
                : container.read(cameraFrontProvider(id)),
          );
    String label(CameraChoice choice) {
      final phone = cameraPhoneName(phones, choice.deviceId);
      final lens = l10n.t(choice.front ? 'cameraFront' : 'cameraBack');
      return '$phone · $lens';
    }

    final sourceLabel = selected == null
        ? l10n.t(phones.isEmpty ? 'desktopConnectAndroid' : 'trayCameraChoose')
        : phones.containsKey(id)
        ? label(selected)
        : '${label(selected)} · ${l10n.t('deviceOffline')}';
    final canStart =
        camera.ready &&
        camera.error != 'statusFailed' &&
        id != null &&
        phones.containsKey(id) &&
        _supportsCamera(id);
    final choices = <MenuItem>[];
    for (final phone in phones.keys) {
      final supported = _supportsCamera(phone);
      for (final front in [false, true]) {
        final choice = (deviceId: phone, front: front);
        choices.add(
          MenuItem.checkbox(
            label: label(choice),
            checked: selected == choice,
            disabled:
                camera.busy || !supported || (camera.enabled && !camera.ready),
            toolTip: supported ? null : l10n.t('virtualCameraSdk'),
            onClick: (_) {
              if (selected != choice) unawaited(_apply(camera, choice));
            },
          ),
        );
      }
    }

    return [
      MenuItem(
        key: 'toggle_camera',
        label: l10n.t(camera.enabled ? 'trayCameraStop' : 'trayCameraStart'),
        disabled: camera.busy || (!camera.enabled && !canStart),
        toolTip: !camera.ready || camera.error != null
            ? l10n.t(camera.messageKey)
            : !camera.enabled && id != null && !canStart
            ? l10n.t('virtualCameraSdk')
            : sourceLabel,
        onClick: (_) => unawaited(_apply(camera, selected, toggle: true)),
      ),
      if (choices.isEmpty)
        MenuItem(key: 'camera_source', label: sourceLabel, disabled: true)
      else
        MenuItem.submenu(
          key: 'camera_source',
          label: sourceLabel,
          submenu: Menu(items: choices),
        ),
    ];
  });

  /// 点击时再次确认原生状态及原始连接，防止展开期间断线、停用或换机后误开镜头。
  Future<void> _apply(
    VirtualCameraState shown,
    CameraChoice? choice, {
    bool toggle = false,
  }) => _withCamera((current) async {
    if (current.busy ||
        current.enabled != shown.enabled ||
        (current.enabled && current.deviceId != shown.deviceId)) {
      return;
    }
    if (toggle && current.enabled) {
      await container.read(virtualCameraProvider.notifier).disable();
      return;
    }
    final phones = container.read(cameraPhonesProvider);
    if (current.error == 'statusFailed' ||
        choice == null ||
        !phones.containsKey(choice.deviceId) ||
        !_supportsCamera(choice.deviceId)) {
      return;
    }
    final source = container.read(virtualCameraSourceProvider.notifier);
    if (!toggle && !current.enabled) {
      source.select(choice);
    } else if (current.ready) {
      await source.share(
        choice,
        cameraPhoneName(phones, choice.deviceId),
        l10n,
      );
    }
  });
}
