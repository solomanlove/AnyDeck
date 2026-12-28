# 应用图标缺失时的平台回退

## 适用范围

`AppsTab` 与 `HarmonyAppsTab` 共享应用列表、网格、详情和权限弹窗。图标展示统一由 `lib/features/apps/widgets/package_icon.dart` 的 `_PackageIcon` 负责；使用时长弹窗也复用该组件。Android `ProcessesTab` 在真实图标不可用时也使用同一 Android 默认图标资源，避免进程列表与应用列表展示不同的占位图标。

## Android 应用页按分类自动刷新

1. 在线进入应用页后，`AppsTab` 先显示已有缓存或基础列表，再后台刷新默认的用户应用图标。切换到系统应用时只请求系统包，切回用户应用时重新检查用户包。搜索、列表与网格切换、图标回写均不重复触发。“全部”和“收藏”保留手动刷新。
2. `PackagesNotifier.refreshCategoryIcons` 复用 `enrichPackagesWithIconsProgressive`。每批最多 50 个包，通过 ADB 推送包名文件，由 `app_process` 调用 `PackageIconHelper`，本地未命中时才拉取图标。重新拉回同一路径后，`PackageMetadataResolver.retryIcon` 允许再次解码。
3. 按原包对象合并增量，避免覆盖单包更新或恢复已卸载应用。完成后保存包含两个分类的列表。自动刷新不清缓存、不清空勾选，也不查询版本、SDK 或存储占用。
4. 分类切换、页面隐藏、设备断线或手动刷新会使旧任务失效。等待在途批次退出后再使用相同的设备端包名文件。重连或重新显示时按当前分类刷新。HarmonyOS 和 iOS 保留原流程。

## 展示顺序

1. `AdbPackage.iconLocalPath` 指向存在且能解码的文件时，展示提取或缓存的应用图标。
2. 路径为空、文件不存在或图片解码失败时，读取 `deviceRegistryProvider` 中目标 `deviceId` 的 `DiscoveredDevice.isHarmony`。
3. Android 使用用户提供的默认图标 `assets/brand/android_default_app_icon.png`；HarmonyOS 使用 `assets/brand/harmony_default_app_icon.png`。后者取自 [HarmonyOS Empty Ability 项目模板的 `app_icon.png`](https://github.com/linhay/harmony-next.skills/blob/master/harmony-next/references/templates/empty-ability-app/AppScope/resources/base/media/app_icon.png)，模板说明其为默认应用图标。不同系统版本的实际缺省图可能不同，如需精确匹配指定设备，应替换此资源。

进程列表会先按基础包名关联应用元数据并尝试展示真实图标；缓存路径不存在或图片解码失败时，Android 回退到 `AppIcons.androidDefaultAppIcon`，HarmonyOS 回退到 `AppIcons.harmonyDefaultAppIcon`。系统进程、Flutter 应用和普通用户应用不再分别绘制齿轮、网格或手机图标。

图标资源由 `pubspec.yaml` 已有的 `assets/brand/` 目录声明自动打包。兜底图片仅用于展示，不写入 `AdbPackage` 缓存或设备，刷新图标后可直接显示真实图标。

## 验证边界

- `test/apps_tab_offline_test.dart`、`test/package_refresh_notifier_test.dart` 和 `test/package_metadata_index_test.dart` 覆盖默认分类、快速切换、离线重连、手动刷新优先及同路径重试。
- Android 真机回归时，检查首次进入和切换到系统应用后图标能分批替换默认图，切换分类期间无刷新弹窗且勾选保留。
- 分别检查 Android 与 HarmonyOS 的列表、网格、详情和权限弹窗：有图标、无路径、失效路径及损坏图片四种状态。
- 静态分析只能确认 Dart 调用关系和资源路径；实际图标外观需在桌面 App 中用目标设备查看。
