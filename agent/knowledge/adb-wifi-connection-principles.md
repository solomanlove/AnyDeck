# ADB over Wi-Fi 调试连接原理与集成机制

## 1. AnyDeck 设备管理与无线恢复（2026-12-15）

| 场景 | 行为 |
| --- | --- |
| Android 实体 USB 授权上线 | 只读身份与 Wi-Fi 地址。短暂拔线保留 15 秒去重窗口，不自动重启 adbd |
| 用户点击无线连接 | 优先复用同机 TLS，按需查询 mDNS，先尝试 TLS 再尝试传统 TCP。可用 USB 经再次校验后允许开启 5555，已有监听则跳过重启 |
| 配对码或二维码 | 配对成功后最多 5 轮查找同 IP 的 TLS 连接服务。若 adb 返回 GUID，同时匹配实例名。保留 TLS，不使用配对端口建立连接 |
| 设备右键菜单 | 自动重连默认关闭，按硬件身份启用。手动断开、关闭开关或删除设备时取消重试并清除授权 |
| Mac 唤醒、网络路径或 SSID 变化 | 复用主窗口网络事件，合并 1 秒内的变化。唤醒后允许同网段传统地址，切网后放弃旧地址，重建 Tracker 并重新发现 |
| 后台无设备 | ADB 保持事件订阅。iOS 和 HDC 各自在没有设备时降至 30 秒一次，显示窗口后立即刷新，恢复 5 秒和 2 秒间隔 |

- `AdbReconnectController` 通过 SharedPreferences 的 `adb.wireless.reconnect.serials` 存储启用的身份集合，排除 IP、共享设备、模拟器、iOS 和 HDC。断线后分别等待 2、5、10、30、60 秒，五轮失败后休眠，网络变化、唤醒、重新启用或重新上线后再断开可重启退避。后台不执行 tcpip。
- 手动断开和删除设备时，注册表会调用 `adbReconnectProvider` 撤销目标设备的授权。为避免 Riverpod 循环依赖，`AdbReconnectController.build()` 通过主窗口的 `ProviderContainer.listen` 独立订阅注册表，从同一订阅读取初始快照，`stop()` 或 Provider 销毁时关闭订阅。`test/adb_reconnect_test.dart` 覆盖手动断开、单台和批量删除、其他设备授权保留及订阅释放。
- `AdbMdnsDiscovery` 按 AdbService 合并在途请求，网络变化作废旧结果。二维码页面每轮结束后等待 1.5 秒，关窗与切换标签丢弃迟到结果。普通连接最多 3 轮，自动重连每轮只查询一次。
- `AdbTrackSession` 通过 `adb devices -l` 引导后的 ADB Server 订阅 `host:track-devices-l`，默认连接 127.0.0.1:5037，解析 4 字节十六进制长度和 UTF-8 负载。支持 TCP、localfilesystem 端点。握手和首帧限时 5 秒，空闲时无心跳。异常后按 2、4、8、16、32、60 秒退避，连续稳定 30 秒重置。服务端不支持订阅时每轮仍使用 CLI 快照。
- 主窗口通过 `any_deck/adb_snapshots` 接受投屏窗口订阅，回调只发送 Android 设备字段和快照版本。托盘隐藏保留 Tracker，正式退出先停止重试和 Tracker，再释放快照通道、设备共享和 iOS 控制宿主，不关闭共享 ADB Server。
- 服务诊断展开 ADB 详情可查看监听状态、退避与错误类型、事件和重启次数、mDNS 结果、重连成功数和网络恢复次数。统计仅留在内存，不持久化配对码。Swift 改动需重新构建并重启 App。

## 2. IP、身份与连接判定

### 2.1 实时 IP

Android 连接准备不读取旧 Overview IP，依次使用：

```bash
adb -s <device_id> shell ip -4 route
adb -s <device_id> shell ip -o -4 addr show
```

只匹配 `wlan*`、`wifi*`、`swlan*` 接口，优先取路由的 `src` 字段，避免误选默认网关、VPN 或蜂窝地址。地址探测失败不会把任意接口地址当作 Wi-Fi IP；非常规 ROM 接口名需要后续根据真机输出扩展。当前自动流程支持 IPv4。

实时结果回写现有注册表和 SharedPreferences；USB 准备未获取到 IP 时清除旧地址展示。注册表异步加载磁盘缓存时保留较新的连接结果，防止 DHCP 地址被旧快照覆盖。

### 2.1.1 已连接 TCP/IP 的列表地址修复（2026-10-04）

- 现象与证据：设备行显示历史地址 `192.168.10.241`，但只读 `adb devices -l` 返回 `192.168.0.100:5555 device`，该通道执行 `shell ip -4 route` 的 `wlan0 src` 同样为 `192.168.0.100`。
- 根因：`RegisteredDevice.wifiIp` 原先优先读 `ipAddress` 缓存；设备合并优先取物理 serial 的缓存，且 Android 元数据探测跳过网络 ID 的 IP 查询。通用手动连接或外部 ADB 连接不会经过无线编排器的实时 IP 回写，因此旧缓存可持续遮盖当前连接地址。
- 修复：统一通过 `connectedNetworkIp` 从在线通道解析 IPv4，传统 TCP 优先于 TLS；USB 与 TCP 合并仍以 USB 执行命令，地址取在线网络通道。合并后同步 `ipAddress`，注册表将地址写回当前通道和物理 serial，仅发生变化时保存 `devices.ips`。
- 边界：离线 / unauthorized 历史通道不参与在线地址选择；仅 USB、mDNS 服务名、回环地址和非法 IPv4 继续使用已探测缓存。iOS 不启用该规则；HDC 数字网络通道复用该规则。当前选择的是 ADB/HDC 连接端点，代理或 NAT 场景不保证等于手机 WLAN 接口地址。
- 影响：设备列表、编辑弹窗及共享 `wifiIp` 的连接入口；不增加轮询、ADB 命令、依赖、UI 文案、配色或跨窗口协议，不改变命令路由及投屏链路。
- 自动验证：`test/device_registry_ip_test.dart` 新增 7 项回归，覆盖旧缓存、双通道、离线 / 未授权、TCP/TLS 优先级、mDNS / 回环、无缓存和持久化重载；连同无线编排、Provider、HDC 合并及无线控件测试共 46 项通过。三个改动源码和新增测试定向 `flutter analyze --no-pub` 通过。
- 待 UI 验收：使用新版本检查仅 TCP 在线、插入 USB、断开 TCP 和重启后的设备行地址及网段提示。未启动或构建应用；真机仅做上述只读地址核验，未进行连接切换。

### 2.1.2 概览取得 IP 后同步设备管理页（2026-10-16）

- Android 概览读取到有效 Wi-Fi IPv4 后，同时回写 `deviceRegistryProvider` 与 `adbWirelessConnectionProvider`；设备管理页依靠现有 Provider 订阅即时展示地址，无需返回页面时重新扫描设备。
- 若 USB 自动准备先因暂时未取得地址进入 `wirelessNoIp`，后续概览探针成功时将该过期失败状态恢复为 `wirelessReady`，避免地址已经可用仍显示红色错误。
- 地址同时写入 `AdbWirelessCoordinator` 的会话缓存，后续点击无线连接可直接复用；不新增 ADB 命令、Timer、全列表刷新或投屏链路变更。

### 2.1.3 Android 列表地址与概览保持一致（2026-10-26）

- `RegisteredDevice.wifiIp` 优先解析在线 ADB transport 的地址；在代理或 NAT 环境下，它可能与概览从手机 `wlan0` 读到的 IP 不同。注册表仍保留该地址用于无线连接，不改变命令路由。
- 设备列表 Android 行的 IP 和网段提示改为优先读取同一个 `deviceOverviewProvider` 的 `ipAddress`。概览尚未返回时暂用 `device.wifiIp`；概览明确返回 `-` 时隐藏 IP。iOS、HarmonyOS 行沿用原逻辑。
- 设备头像已经订阅 Android 概览，行内只选择 IP 字段订阅；不增加单独的 ADB 查询或全表重绘。概览缓存先展示、在线刷新后更新，列表与详情显示同一来源。

### 2.2 身份与 mDNS

- 优先 `ro.serialno`，其次 `ro.boot.serialno`；USB transport ID 与硬件 serial 不同的设备也可连接。
- mDNS 实例解析支持名称中的空格，例如 `adb-PHONE-abc (2)`；统一解析传统、TLS 连接与配对服务，按用途隔离。
- 通过实例名前缀完整匹配目标 serial，或通过完整 IP 匹配候选；连接后仍必须校验 serial，不能仅凭旧 IP 自动对其他手机执行 `tcpip`。
- 身份校验失败时，只清理由本次操作新建的错误 transport，不断开原先已在线的其他设备。
- 未知身份的离线历史设备提示先接 USB 或使用配对入口，不自动扫描并控制其他手机。
- mDNS 发现不代替配对授权；TLS 连接要求手机已开启无线调试且电脑具备有效信任关系。

### 2.3 成功与失败

`adb connect` 退出码为 0 不代表设备可用。新流程以目标 `get-state == device` 且硬件身份匹配为成功条件；Ping 不再作为 Android 设备行连接的前置门槛。

状态和失败原因以本地化 key 提供给 UI，覆盖授权、监听失败、无 IP、身份不符、发现失败、配对失败、TLS 成功和连接失败。操作期间两个连接入口共享 Loading / 禁用状态；自动准备失败也在设备行显示原因。

## 3. 通道优先级与系统边界

- 同一物理设备存在多个通道时，命令路由保持 `USB > TLS 无线调试 > 传统 TCP/IP 5555`。
- mDNS `_adb-tls-connect._tcp` 服务名明确按 TLS 识别，不再误判为传统 TCP，也不从实例名构造伪 IP；`_adb._tcp` 按传统 TCP 识别。没有服务类型信息的数字地址沿用 5555 / 非 5555 的兼容分类。
- `tcpip` 会重启手机 `adbd`，可能打断该机已有 scrcpy、Shell、文件传输；准备前检查当前监听避免不必要的重复重启。不修改投屏协议或全局 ADB Server，不关闭手机无线调试设置。
- 已有 TLS 保持在线。主动断开只关闭 AnyDeck 自动重连，外部工具或共享 ADB Server 仍可能独立连接。
- `adb disconnect` 只断开 transport，并不关闭监听。停止监听需在有效通道执行 `adb -s <id> usb`，或重启手机。

## 4. 源码、验证与交接

| 文件 | 职责 |
| --- | --- |
| `lib/core/adb/wireless/adb_wireless_coordinator.dart` | 串行任务、USB 去重、TLS 优先、mDNS 发现、TCP 兼容与取消 |
| `lib/core/adb/wireless/adb_wireless_probe.dart` | 有界 ADB 命令、在线 / serial 校验、实时 Wi-Fi IP 解析 |
| `lib/core/adb/wireless/adb_wireless_state.dart` | 状态、可本地化结果、mDNS 解析和连接 ID 分类 |
| `lib/core/providers/modules/adb_wireless_connection_provider.dart` | 主窗口生命周期与按设备可订阅进度 |
| `lib/core/providers/modules/device_registry_providers.dart` | 设备上线入口、IP 缓存回写、统一配对和连接入口 |
| `lib/core/providers/modules/device_metadata_probe_service.dart` | 元数据 IP 探测复用实时查询 |
| `lib/core/providers/modules/registered_device_model.dart` | 服务名分类、有效 IPv4 与优先命令 ID |
| `lib/features/devices/widgets/adb_wireless_controls.dart` | 公共连接 / 断开按钮、Loading、防重复与状态文案 |
| `lib/features/devices/device_wireless_connection_dialog.dart` | 二维码串行发现、配对码输入和结果展示 |
| `lib/app/l10n/tables/app_l10n_device_connections.dart` | 中文 / 英文连接状态及排障提示 |

无需新增依赖或持久化密钥。子窗口沿用现有语言广播；新状态只属于主窗口连接管理。销毁编排器后取消离线宽限 Timer、跳过排队命令和后续探测；已经启动的 CLI 由 `AdbService` 原有超时回收机制负责。

### 回归与验收

- 在项目根目录运行以下定向测试，覆盖协议、监听生命周期、跨窗口通道、重连、投屏选路和双语诊断。

```bash
script/flutter.sh test --no-pub -r expanded test/{adb_desktop_shutdown,window_close_shortcut,device_overview_mirror_recovery,shared_mirror_window_recovery,service_diagnostics,adb_snapshot_bridge,android_mirror_transport_host,mirror_transport_badge,adb_reconnect,adb_track_session,adb_wireless_coordinator,adb_wireless_connection_provider,adb_wireless_controls,device_context_action,device_list_context_menu,device_discovery_poll,device_discovery_transport,mirror_transport_devices_provider,service_diagnostic_restart,device_share_network_watch,device_registry_ip,mirror_transport_resolver,adb_service,device_list_action_buttons}_test.dart
```

- 主机验证可使用 `adb server-status`、`adb mdns services`、`lsof -nP -iTCP:5037`。关注 AnyDeck 本身的连接，不对 Android Studio 或其他工具执行全局清理。
- 真机回归检查 USB 插拔不重启监听、同机 TLS 优先、传统设备手动连接、主动断开不被 AnyDeck 拉起、Mac 睡眠与切网后新端口恢复。多开投屏后检查主窗口保持单个 Tracker，退出不新增孤儿进程。
- 发现范围沿用 IPv4。局域网禁用 mDNS、设备关闭调试或配对已撤销时可能需要手动配对或连接。传统 TCP 5555 无 TLS 加密，适用于可信网络。

## 5. 手动 TCP/IP 连接弹窗内置指南

### 需求与入口
设备管理的共享“连接设备”弹窗先展示地址输入与准备提示，地址框下按平台折叠指南。Android 指南包含 USB 授权与 `adb devices` 检查、`adb tcpip 5555` 开启监听、查询手机 IP 并断开 USB 后连接、通过 `IP:端口 device` 验证。

- `lib/features/widgets/dashboard_common.dart`：共享入口打开 `TcpipConnectionDialog`，成功后显示结果。
- `lib/features/devices/widgets/tcpip_connection_dialog.dart`：持有输入控制器、地址校验与连接等待状态；失败留在表单，`scrollable: true` 和 560 logical pixels 内容宽度保证长说明可滚动。
- `lib/features/devices/widgets/tcpip_connection_guide.dart`：独立只读 `StatelessWidget`，平台指南和常见问题默认折叠；命令使用 `SelectableText` 支持选择复制，颜色与文字样式来自当前 Theme。
- `lib/app/l10n/tables/app_l10n_devices_control.dart`：新增 `tcpip*` 中英文文案，由现有 `AppLocalizations` 读取。
- 未新增依赖、Provider、后台进程或 MethodChannel；按钮和 Enter 共用校验与提交路径，校验通过后调用 `connectNetworkDevice`。指南本身不执行命令，“连接”按钮不会自动开启 TCP/IP 监听。

### 说明内容与命令边界
1. 电脑终端执行 ADB 命令，手机开启 USB debugging 并授权；同一局域网需允许设备间通信。
2. 多设备时使用 `adb -s <USB_SERIAL> tcpip 5555`，替换占位符为实际 USB 序列号。
3. 示例 IP 必须替换为手机当前地址；自定义监听端口与连接端口需一致。
4. `unauthorized`、`offline`、连接被拒绝、超时和找不到 adb 分别给出授权、重连、监听、网络和 PATH 排查方向。
5. 手机重启后通常需重新通过 USB 开启监听，切换网络后需重新检查 IP。
6. `adb disconnect IP:端口` 只断开连接；要关闭监听，在线时运行 `adb -s IP:端口 usb`，或接回 USB 后指定 USB serial 执行 `usb`。
7. Android 11+ 的二维码 / 配对码另走配对入口；配对端口与连接端口不可混用，也不能默认都是 5555。

基础流程依据：[Android Developers — 初次通过 USB 后无线连接](https://developer.android.com/tools/adb#wireless)。

### 验证与交接
- 影响面：共享 TCP/IP 连接弹窗及其中英文文案；不涉及设备合并、ADB 调度或投屏逻辑。
- 静态检查：本次 4 个 Dart 文件的定向 `flutter analyze --no-pub` 通过（No issues found）。全仓检查报告 53 项既有问题，包含 `test/apps_tab_filter_test.dart` 构造参数缺失、未定义标识符，以及其他模块的 warning / info；未改动这些无关文件。
- 待 UI 回归：中文 / 英文、明暗主题、小窗口及放大文字下内容可滚动；常见问题展开后无溢出；命令可选中复制；取消不连接，按钮和 Enter 使用输入地址连接。
- 按项目约定不启动应用，本次不执行真机 TCP/IP 切换或连接验证。

## 6. 设备行网段提示随主机网络刷新（2026-10-05）

### 问题与实现

- 原设备列表 `_subnetFutures` 仅按手机 IP 永久缓存检测结果，电脑切换 Wi-Fi 或首次网卡读取失败后，底部 IP 已更新但设备行仍可能保留黄色警告。截图中的手机 `192.168.0.104` 与电脑 `192.168.0.105` 按现有规则应判为同网段。
- 移除设备列表的 Future 缓存，抽出 `DeviceSubnetWarning`，通过 `hostNetworkProvider.select` 订阅是否需要提示。设备行与底栏共享同一网络快照，沿用已有 10 秒刷新及底栏手动刷新，不新增扫描、Ping、Timer 或后台进程。
- `HostNetworkInfo.ipv4Addresses` 保留本轮所有有效 IPv4，底栏继续优先展示 Wi-Fi / 物理网卡地址；任意有效网卡匹配时隐藏警告，避免多网卡环境误报。
- `NetworkLanMatcher.matchesAnySubnet` 集中同步判断，返回 `true` / `false` / `null`：只有明确的 `false` 显示提示；加载、读取错误、无本机地址或设备地址无效均隐藏。原异步 `isSameSubnet` 复用此逻辑，保留未知时返回 `false` 的连接流程约定。
- 仍使用已有 /24、私有 10/8、172.16/12 的估算规则，不读取实际 netmask，不以此证明 SSID 相同或实际可达。ADB 连接与投屏命令、跨窗口协议及 IP 持久化流程不变。
- 提示文案迁入 `app_l10n_host_network.dart`，提供中文 / 英文；图标颜色使用 Theme 的 `colorScheme.tertiary`，适配明暗主题。

### 验证与交接

- `flutter test --no-pub test/device_subnet_warning_test.dart test/device_registry_ip_test.dart`：15 项通过，覆盖截图地址、不同网段、多网卡、无效地址、底栏手动刷新、自动切网刷新、读取失败以及中英文 / 明暗主题。
- 本次 8 个 Dart 入口定向 `flutter analyze --no-pub` 无新增诊断，仅保留 `dashboard_screen.dart` 原有的 `liquid_glass_background.dart` unused import 警告；`git diff --check` 通过。
- Widget 测试替换 `HostNetworkService`，使用真实 Provider 和底栏刷新按钮验证旧结果会消失，未访问真实网络、手机或原生接口。
- 手动验收：电脑与手机保持截图中的 IP，确认警告不显示；电脑切网后等待最多一个刷新周期或点击底栏刷新，检查提示与底栏一致；网络读取失败时不显示旧警告。按约定未启动桌面应用，实际 UI / 真机验收待执行。
