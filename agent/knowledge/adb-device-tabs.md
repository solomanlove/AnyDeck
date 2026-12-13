# AnyDeck 手机管理标签页排序与显隐

## 操作入口

手机管理的工具原先由侧栏按平台固定排列，设备墙和列表默认进入概览。用户调整布局后，这三个入口以及设置页需要读取同一份顺序和显隐状态。

- 在手机侧栏直接拖动已显示的工具。右键可以隐藏该项或打开管理弹窗，返回按钮旁的调整图标也可以进入弹窗。
- 在「设置 → 手机标签页」完整编辑 Android、HarmonyOS、iOS 三套布局。未连接手机时也可操作。搜索可匹配平台名、工具名、排序、隐藏等关键词。
- 弹窗只编辑当前平台。设置页初始跟随已选设备的平台，无设备时默认 Android。手动切换平台不改变正在管理的设备，同一平台的状态刷新也不覆盖手动选择。
- 两处都使用 [DeviceTabEditor](../../lib/features/overview/widget/device_tab_editor.dart)。可拖动图标或标签名，右侧开关控制显隐，计数显示当前可见项和平台总数。最后一个显示项的开关和右键隐藏操作都会禁用。
- 「全部显示」保留当前排序，「恢复默认」同时还原顺序和显隐。两个操作都只作用于当前编辑的平台。

## 布局与持久化

[DeviceTabLayout](../../lib/features/overview/model/device_tab_layout.dart) 使用 Dashboard 工具编号。路由、图标和文案按编号解析，排序不会改变工具含义。未设置时沿用各平台原顺序，默认全部显示。

| 平台 | 可显示数量 | SharedPreferences 键 | 离线可打开的工具 |
| --- | --- | --- | --- |
| Android | 1–12 | `dashboard.deviceTabs.v1.android` | 概览、控制、应用、消息 |
| HarmonyOS | 1–11 | `dashboard.deviceTabs.v1.harmony` | 概览 |
| iOS | 1–8 | `dashboard.deviceTabs.v1.ios` | 概览 |

1. [DeviceTabsController](../../lib/features/overview/controller/device_tabs_controller.dart) 按平台创建 Riverpod 实例，同平台所有手机共用。主窗口在首次渲染前调用 `restoreDeviceTabs`，投屏子窗口不读写布局。
2. 每个平台存一份 JSON，`order` 是全部工具的编号列表，`hidden` 是隐藏编号列表。解析时移除重复项、越界项和其他平台专属项，缺失工具按默认顺序追加。全部被隐藏时恢复第一项，JSON 损坏时使用默认布局。
3. 操作立即更新界面，各平台分别串行写入快照。恢复默认时移除相应键。保存失败保留当前会话状态并提示用户。整个过程不增加设备命令、进程、依赖或跨窗口通道。

## 侧栏与路由

- [PrimaryRail](../../lib/features/overview/dashboard_rail.dart) 先移除隐藏项，再按窗口高度分配侧栏和「更多功能」。小窗口保留至少一个直接入口。拖动侧栏只交换可见项的位置，隐藏项原位保留。管理列表可调整全部项目，包含隐藏项和折叠项。
- 侧栏与设置共用图标、主题色和拖动反馈。设置分类单独约束编辑器高度，滚动和边缘拖动交给列表处理。窗口较矮或字号较大时，标题区可以随列表滚动。
- [设备入口](../../lib/features/devices/dashboard_devices_wall.dart) 和[路由同步](../../lib/features/overview/dashboard_route_sync.dart) 在进入设备、隐藏当前工具或当前工具不再可用时，选择排在最前的可见且可用工具。普通排序、显示其他项和编辑其他平台都保留当前页面。
- 离线且所有可见项都不可用时临时展示概览，重连后若概览被隐藏则进入首个可用项，不改写布局。显隐仅管理导航入口，通知和应用详情等明确指定目标的跳转仍按平台能力校验。
- 返回设备管理、全局导航和底部固定工具不参与排序。设置目录与搜索机制参见[设置分类导航与全局搜索](adb-settings-organization.md)。

## 回归验证

2026-12-13 运行下列 14 个测试文件，158 项全部通过。对本次涉及的 22 个 Dart 文件执行 `script/flutter.sh analyze --no-pub --no-fatal-infos`，无错误和警告，另有 15 条 Flutter UI 库及本地化 API 弃用提示。

从仓库根目录运行相关测试。侧栏鼠标拖动、右键和重连场景由 `widget_test.dart` 加载 [device_tab_navigation_cases.dart](../../test/device_tab_navigation_cases.dart)。

```bash
script/flutter.sh test --no-pub -r expanded \
  test/device_tab_layout_test.dart test/device_tab_editor_test.dart \
  test/widget_test.dart test/device_wall_workspace_navigation_test.dart \
  test/tab_order_consistency_test.dart test/dashboard_shell_navigation_test.dart \
  test/dashboard_restored_rail_test.dart test/dashboard_device_workspace_test.dart \
  test/dashboard_route_test.dart test/settings_workspace_test.dart \
  test/dashboard_global_navigation_test.dart test/dashboard_service_navigation_test.dart \
  test/dashboard_device_responsive_test.dart test/main_window_route_shortcuts_test.dart
```

- 模型测试使用模拟 SharedPreferences，快速写入三平台后重建 ProviderContainer，核对顺序、显隐、单平台恢复默认及异常数据修复。
- Widget 测试使用模拟设备与服务，覆盖中英文、深色主题、窄窗大字号、设备墙与列表、设置搜索、侧栏与弹窗联动、最后一个入口、离线回退和重连恢复。窄窗搜索滚动条测试在两次移动之间渲染一帧以更新滚动范围，保留末项贴底断言。
- 人工验收时分别连接三个平台的设备，用不同顺序和显隐组合退出并重新启动桌面端，确认本地偏好落盘、同平台复用和平台隔离。开发环境首次引入本改动需 Flutter 热重启以执行主窗口恢复逻辑，之后编辑即时生效。
