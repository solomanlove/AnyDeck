# HarmonyOS HDC 无线调试增强

## 功能边界

HarmonyOS 手机继续使用官方 HDC USB/TCP 通道。AnyDeck 的无线入口负责 USB 自动建链、手动连接、身份绑定、历史地址、USB/TCP 双通道展示和按设备退避重连；不会把 Bluetooth、SoftBus 或 UART 伪装成手机无线调试。

UART 仅位于高级折叠区，服务于 OpenHarmony 开发板。Remote HDC Server 默认关闭、默认监听 `127.0.0.1:18710`，用户显式切换后才启动独立前台进程，关闭页面 Provider 或退出应用时回收。

## 同一真机的 USB 与 TCP/IP 合并

部分手机的 USB 标识与 `bm get -u` 返回的 UDID 不同。DeviceRegistryStorage 为鸿蒙 USB 恢复概览中的物理身份，在线 HDC 地址不按旧 IP 猜测归属。USB 与 TCP/IP 同时在线时，注册表复用完整元数据探测，已有完整缓存的通道在本次连接补查一次 `getDeviceSerial`（先查 SN，再查 UDID）。按通道记录结果，历史异步加载后重放，断线后忽略迟到的身份结果。

设备墙与列表沿用同一注册表，物理身份一致时展示一台设备及 USB、TCP/IP 两个标识，优先使用 USB 执行命令，地址取当前网络通道。共享回环不参与本地双通道补查。首次核验完成前可能短暂显示两行。

运行 `script/flutter.sh test --no-pub test/harmony_dual_connection_registry_test.dart`，覆盖冷启动、旧缓存恢复、同型号不同 UDID、地址复用、拔线及离线历史。

## 配对弹窗 USB 选择

设备注册表刷新会重建 RegisteredDevice。鸿蒙配对下拉框以在线 USB 设备的 `preferredCommandId` 去重并保存选中值，避免旧对象无法匹配新选项。原目标离线时选中剩余首项，全部离线时隐藏端口操作。开启或关闭 TCP 时固定使用点击瞬间的 USB 标识，刷新不会改变进行中的命令目标。

运行 `script/flutter.sh test --no-pub test/harmony_wireless_usb_selection_test.dart`，验证手选双通道设备、刷新注册表、断开所选设备和移除最后一台设备。测试不切换真机端口。

## 数据与逻辑

| 模块 | 职责 |
| --- | --- |
| `core/harmony/wireless/harmony_wireless_models.dart` | IPv4:Port 严格校验、端点与状态模型 |
| `core/providers/modules/harmony_wireless_connection_provider.dart` | SharedPreferences 身份历史、单任务连接、授权与身份复核 |
| `core/harmony/wireless/harmony_reconnect.dart` | USB 自动建链、按身份退避、HDC 广播发现和网络恢复 |
| `core/harmony/hdc_remote_server.dart` | `hdc -s IP:Port -m` 长进程启动、退出与超时强杀 |
| `features/devices/widgets/harmony_wireless_connection_view.dart` | 手机 USB/TCP 状态、输入粘贴、发现和历史入口 |
| `features/devices/widgets/harmony_wireless_advanced.dart` | Remote HDC Server 与开发板 UART |

## 自动无线连接（2026-12-15）

- 主窗口通过 `HarmonyWirelessNotifier.attach` 持续订阅，避免 Riverpod 在弹窗关闭后暂停设备流。复用 macOS 网络及唤醒事件和在线 WLAN IP 快照。子窗口不调度，退出取消计时器和事件订阅。
- 自动重连默认开启。新增 `harmony.wireless.autoUsb` 默认关闭，需要同时启用两个开关才会自动打开调试端口。仅在可信网络启用。关闭开关不会关闭已有端口，需通过 USB 点「关闭 TCP 通道」。
- 先读 USB 身份和当前 WLAN IP。仅在 `hdc list targets -v` 确认 USB Connected 后自动执行 `tmode port`，新设备默认 5555，已有绑定沿用历史端口。USB 短暂断开时保留首次建链的临时地址重试。USB 与 TCP 已同时在线时比对身份后补记绑定。
- 最多保存 8 条历史，每个身份优先最新一条。只凭旧地址不自动连接。每台设备独立按 3、10、30、60、120 秒退避，之后维持 120 秒，统一经过 1 秒调度。网络恢复、唤醒和 USB 接入会提前重试。主动断开、关闭端口、移除历史暂停对应身份，手动连回或重新启用自动重连解除暂停。
- 无 USB 且历史地址失败时，使用 HDC 内置 `discover` 广播，正常重试间隔至少 2 分钟，网络恢复时可提前触发。按 [HDC 服务端发现流程](https://github.com/openharmony/developtools_hdc/blob/master/src/host/server_for_client.cpp) 从 `list targets -v` 读取 TCP Ready，最多取 8 个私网 IPv4 候选，限定历史端口。不会扫描网段开放端口。广播响应不证明身份，`tconn` 后必须读取 serial，无法确认或不匹配立即断开，匹配后才更新历史。
- 交接验证见 `test/harmony_reconnect_test.dart` 和 `test/dashboard_device_reconnect_test.dart`。真机验收应覆盖拔线、换网、Mac 唤醒和多机断开。手机未开启 HDC TCP、ROM 不响应发现或网络拦截广播时，换址后需重新接入 USB 或手动填写地址。

## 在线 WLAN IP 刷新（2026-11-09）

- 问题：nova 12 Ultra 通过 USB 在线时，列表仍显示历史 `192.168.1.18`；只读 `hdc -t <id> shell ifconfig wlan0` 返回当前地址 `192.168.31.83`。静态元数据完整会跳过原有探测，且鸿蒙概览刷新未将 IP 回写注册表。
- `harmonyDeviceIpsProvider` 在主窗口订阅在线鸿蒙目标，上线立即查询一次，此后每 10 秒仅执行 `ifconfig wlan0`；单命令超时 3 秒，同一轮查询互斥。重复发现相同目标不会重新启动查询，离线及 Provider 销毁时停止 Timer，丢弃在途旧结果；子窗口不启动该监控。
- `device_registry_ip_sync.dart` 统一承接 ADB/HDC 地址回写；实时值覆盖异步加载的磁盘快照，并同步设备 ID 与 hardware serial 的 IP 缓存。HDC 命令失败保留上次地址，成功但没有 WLAN IPv4 时写入 `-` 清除展示。
- 鸿蒙概览读取成功后也回写 IP；元数据探测限定 `wlan0` 并复用 HDC 解析器，避免全接口查询混入其他网络地址。UI、主题、语言和 USB 命令优先级沿用现有机制。

### 回归与交接

自动回归覆盖完整旧缓存上线、在线换网、失败保留、Wi-Fi 无地址清除、重复发现、慢查询互斥、离线/销毁和子窗口隔离，见 `test/harmony_device_ip_provider_test.dart`；同时回归既有注册表 IP 和 HDC 无线连接测试。

验证结果：上述新增测试与注册表 IP、HDC 无线模型/连接共 18 项通过；`HDC Wireless Debugging Tests` 的 8 项通过；本次涉及的 Dart 文件静态检查通过。扩展执行 `harmony_tabs_and_wifi_test.dart` 全文件时，另有未修改的 `HarmonyMirrorService.parseDisplayDimensions` 屏幕尺寸解析用例失败（期望 1260，实际 null），未纳入本次 IP 修复。

后续处理（2026-11-09）：上述屏幕尺寸解析问题已单独修复，补充 Display 简写段名、字段缩进/大小写兼容与多屏边界回归，见 [投屏独立窗口行为机制](adb-mirror-window-behavior.md) 的主屏尺寸解析兼容记录。

手动验收：保持 USB 连接，切换手机 Wi-Fi，列表应在下一轮刷新显示当前地址；关闭手机 Wi-Fi 后应隐藏旧 IP；拔出 USB 且无 TCP 通道后应停止查询。未重新运行桌面应用，真实 UI 刷新与换网仍需验收。

## 安全与生命周期

- `IP:Port`、监听地址、UART 串口路径均先校验，再作为独立 `Process.start` 参数传入，禁止 Shell 拼接。
- 重连时校验硬件 serial；USB 通道存在时先回读 WLAN IP，避免 DHCP 地址变化继续连接旧主机。
- `bm get -u` 在部分 HDC 版本中会将提示语和 64 位 UDID 分两行输出；身份解析需接受该格式，不能复用带长度限制的设备型号校验。
- Remote HDC Server 监听 `0.0.0.0` 会扩大局域网访问面，UI 明确提示配置防火墙；功能默认关闭。
- USB 仍是 `RegisteredDevice.preferredCommandId` 的最高优先级，不改变投屏、文件、终端等命令路由。

## 验证边界

```bash
flutter analyze --no-pub lib/core/harmony/wireless \
  lib/core/harmony/hdc_remote_server.dart \
  lib/core/providers/modules/harmony_wireless_connection_provider.dart \
  lib/features/devices/widgets/harmony_wireless_connection_view.dart \
  lib/features/devices/widgets/harmony_wireless_advanced.dart

flutter test --no-pub test/harmony_wireless_models_test.dart
flutter test --no-pub test/harmony_device_ip_provider_test.dart test/device_registry_ip_test.dart
flutter test --no-pub test/harmony_tabs_and_wifi_test.dart --plain-name "HDC Wireless Debugging Tests"
```

静态和 Fake CLI 测试不能证明真实手机 ROM 开放端口、AP 隔离、HDC 授权、Remote Server 跨主机访问或 UART 接线可用。需要在真实局域网分别验证 USB+TCP 同时在线、拔线重连、Wi-Fi 切换、休眠恢复、端口关闭、应用退出进程回收和防火墙策略。
