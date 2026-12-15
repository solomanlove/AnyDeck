# AnyDeck 首次设备连接与快速上手

## 入口与进度

主窗口在创建 ProviderContainer 前从已加载的 SharedPreferences 读取设备历史快照，避免设备发现先写入本次连接，或旧设备列表异步恢复前短暂出现教程。子窗口没有注入进度，不执行引导逻辑。设备管理标题栏的「快速上手」随时可打开，窄窗显示帮助图标。

[QuickStartController](../../lib/features/devices/controller/quick_start_controller.dart) 使用 `devices.quickStart.v1`，只保存阶段，设备 ID 仅在当前会话内使用。

| 持久化状态 | 主窗口行为 |
| --- | --- |
| 无记录 | 若 `devices.history` 非空则保留原有体验，否则进入首次引导 |
| `pending` | 首台设备尚未上线。即使上次待授权设备已写入历史，重启仍可继续 |
| `completed` | 注册表出现首台在线设备时立即保存。本次会话展示该设备的快捷操作，断开后收起 |
| `dismissed` | 用户关闭引导、确认推荐或选择操作后停止自动展示，手动打开帮助不重置进度 |

## 检测与操作

- [快速上手组件](../../lib/features/devices/widgets/quick_start_guide.dart) 用于设备墙和列表的无设备区域。搜索、分组、离线筛选、批量管理沿用原逻辑。仅凭发现流没有事件不能判断扫描中。
- Android 复用启动的 ADB 版本检查和安装进度，引导期间跳过启动安装弹窗。HarmonyOS 和 iOS 首次选中时分别通过现有环境服务检查 HDC 与 go-ios。手动重新检测后，环境就绪才刷新设备。没有新增轮询、CLI 参数或窗口通道。
- 待授权提示依赖注册表实际返回的状态。设备未上报时保留 USB 授权或信任说明。无线入口按平台打开已有配对弹窗，iOS 提供有线信任步骤。离线设备按地址信息重试无线连接或重新发现 USB 设备。
- [首次推荐](../../lib/features/devices/widgets/quick_start_actions.dart) 按设备菜单能力、AirPlay 会话及用户可见标签页过滤。点击前复核设备在线状态，沿用设备工具路由和投屏入口，不自动切换页面。

## 验证

```bash
script/flutter.sh test --no-pub test/device_quick_start_test.dart test/harmony_environment_guide_test.dart test/ios_environment_guide_test.dart test/service_diagnostics_startup_test.dart
```

测试使用模拟注册表和工具环境，覆盖首次上线、未授权、断开重连、持久化、子窗口隔离、搜索、英文窄窗安装入口及目标跳转。真机验收还应检查三平台 USB 授权、无线配对、实际安装及独立投屏窗口。不要为演示清除用户已有设备历史，可使用标题栏入口重看教程。
