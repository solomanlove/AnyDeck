import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/l10n/app_localizations.dart';
import '../../../core/adb/discovered_device.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/virtual_camera/virtual_camera_controller.dart';
import '../../apps/controller/camera_preview_controller.dart';

/// 设置和菜单栏使用相同的 Android 连接，保留原始 ID 作为实际采集路由。
final cameraPhonesProvider = Provider.autoDispose((ref) {
  final devices = ref.watch(discoveredDevicesProvider).value ?? const [];
  return {
    for (final device in devices)
      if (device.isOnline &&
          !device.isIos &&
          !device.isHarmony &&
          DiscoveredDevice.hasUsableId(device.id))
        device.id: device,
  };
});

/// 来源头像复用主窗口已加载的物理设备身份，采集仍使用菜单选中的原始 ID。
final cameraPhoneAvatarProvider = Provider.autoDispose
    .family<RegisteredDevice, String>((ref, id) {
      final phone = ref.watch(cameraPhonesProvider.select((list) => list[id]));
      // 独立挂载设置时不为头像启动设备发现和注册表探测。
      if (phone != null &&
          !phone.isShared &&
          ref.watch(deviceRegistryProvider.exists)) {
        final registered = ref.watch(
          deviceRegistryProvider.select((devices) {
            for (final device in devices) {
              if (device.isIos || device.isHarmony || device.isShared) continue;
              if (device.id == id || device.connections.contains(id)) {
                return device;
              }
            }
            return null;
          }),
        );
        if (registered != null) return registered;
      }
      // 注册表未就绪或已共享来源离线时，仍可通过 mDNS 序列号复用品牌缓存。
      return RegisteredDevice(
        id: id,
        serial: DeviceRegistryStorage.getFallbackSerial(id),
        model: phone?.model,
        product: phone?.product,
        status: phone?.status ?? 'offline',
        isOnline: phone != null,
      );
    });

typedef CameraChoice = ({String deviceId, bool front});

/// 已交接的镜头由原生菜单控制，只有尚未共享的选择才需要覆盖原生朝向。
typedef CameraPreference = ({String deviceId, bool? front});

/// 待使用的手机与镜头在主窗口内保留，切换设置分类或隐藏窗口后仍可从菜单开启。
final virtualCameraSourceProvider =
    NotifierProvider<VirtualCameraSource, CameraPreference?>(
      VirtualCameraSource.new,
    );

/// 用户可以在设置中查看另一台手机，菜单开关始终优先控制当前正在共享的来源。
final settingsCameraDeviceProvider = Provider.autoDispose<String?>((ref) {
  final phones = ref.watch(cameraPhonesProvider);
  final preferred = ref.watch(
    virtualCameraSourceProvider.select((s) => s?.deviceId),
  );
  final sharing = ref.watch(
    virtualCameraProvider.select((s) => s.enabled ? s.deviceId : null),
  );
  final current = ref.watch(
    selectedDeviceProvider.select((device) => device?.id),
  );
  return [preferred, sharing, current, phones.keys.singleOrNull]
      .whereType<String>()
      .where((id) => phones.containsKey(id) || (id.isNotEmpty && id == sharing))
      .firstOrNull;
});

/// 共享中以原生镜头为准，停止共享后沿用最后一次选择，包含菜单栏上切换的镜头。
final cameraFrontProvider = Provider.autoDispose.family<bool, String>((
  ref,
  id,
) {
  final choice = ref.watch(virtualCameraSourceProvider);
  final camera = ref.watch(
    virtualCameraProvider.select(
      (s) => (enabled: s.enabled, deviceId: s.deviceId, front: s.front),
    ),
  );
  if (camera.enabled && camera.deviceId == id) return camera.front;
  if (choice != null && choice.deviceId == id && choice.front != null) {
    return choice.front!;
  }
  return camera.deviceId == id && camera.front;
});

/// 菜单优先显示型号。重名时附加可区分的连接标识，避免长无线服务名占满菜单。
String cameraPhoneName(Map<String, DiscoveredDevice> phones, String id) {
  final name = phones[id]?.displayName;
  final serial = DeviceRegistryStorage.getFallbackSerial(id);
  if (name == null || name == id) return serial;
  final duplicates = phones.values.where(
    (p) => p.id != id && p.displayName == name,
  );
  if (duplicates.isEmpty) return name;
  final suffix = serial.length > 6
      ? serial.substring(serial.length - 6)
      : serial;
  final ambiguous = duplicates.any(
    (p) => DeviceRegistryStorage.getFallbackSerial(p.id).endsWith(suffix),
  );
  return '$name · ${ambiguous ? id : suffix}';
}

/// 设置和菜单栏共享交接流程，避免菜单直接调用原生层抢占私下取景。
class VirtualCameraSource extends Notifier<CameraPreference?> {
  @override
  CameraPreference? build() => null;

  void select(CameraChoice choice) => state = choice;

  Future<void> share(
    CameraChoice choice,
    String name,
    AppLocalizations l10n,
  ) async {
    final initial = state;
    final id = choice.deviceId;
    await ref
        .read(virtualCameraProvider.notifier)
        .enable(
          deviceId: id,
          front: choice.front,
          stopPreview: () async {
            final preview = cameraPreviewProvider(id);
            final local = privateSettingsCameraProvider(id);
            await Future.wait([
              if (ref.read(preview.exists)) ref.read(preview.notifier).stop(),
              if (ref.read(local.exists) &&
                  (ref.read(local).busy || ref.read(local).textureId != null))
                ref.read(local.notifier).stop(),
            ]);
          },
          labels: {
            'title': 'AnyDeck Camera',
            'device': name,
            'front': l10n.t('cameraFront'),
            'back': l10n.t('cameraBack'),
            'stop': l10n.t('virtualCameraStop'),
          },
        );
    // 成功后由原生快照接管来源。交接中另选的设备仍保留在设置页。
    if (!ref.mounted ||
        state != initial ||
        !ref.read(virtualCameraProvider.exists)) {
      return;
    }
    final camera = ref.read(virtualCameraProvider);
    if (camera.ownsDevice(id) && camera.front == choice.front) {
      state = (deviceId: id, front: null);
    }
  }
}
