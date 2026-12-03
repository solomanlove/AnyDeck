# Device Manager Identifier Principles (设备管理唯一标识判断机制)

在 AnyDeck 项目中，对于已连接设备的唯一性判断、去重归并以及底层命令操作，分别通过以下几个核心字段和逻辑实现。

## 发现模型命名（2026-10-31）

- 跨平台发现模型统一命名为 `DiscoveredDevice`，文件为 `lib/core/adb/discovered_device.dart`，承载 ADB、HDC 和 go-ios 返回的设备快照；名称不表示设备必然在线。
- `RegisteredDevice.toDiscoveredDevice` 将注册表记录转换为发现模型。注册表模型、ADB 专属服务和 Tracker 的名称保持原有职责划分。
- 构建排查：注册表模型必须同步使用新文件和转换属性；若本地文件仍引用已删除的旧发现模型，会连带产生页面、通知和路由的 getter 缺失及类型推断错误。恢复统一命名即可，不应逐处添加空值断言或兼容旧类型。`ios_device_registry_test.dart` 同时检查离线转换快照保留 iOS 身份、离线状态并清空连接通道。
- 本地旧引用修复验证：注册表模型、通知 Provider、Dashboard 入口和 iOS 注册表测试定向静态分析无诊断；iOS/HDC 注册表、IP 合并、Dashboard 导航和消息来源 Widget 共 28 项回归通过。未重新构建或启动 macOS 应用。
- 本次仅重命名类型、文件、转换属性及源码、测试、知识库引用；字段、连接命令、合并规则、缓存键、窗口参数和运行逻辑均不变。
- 验证采用改名前后静态诊断与受影响测试基线对照，并检查源码差异仅包含命名替换和模型注释；不启动桌面应用或操作真机。
- 验证结果：102 个 Dart 文件通过精确命名替换校验；全仓分析前后均为相同的 39 条既有 warning/info，无新增诊断。29 个直接受影响测试文件前后均为 168 项通过、13 项既有失败，失败用例完全一致，涉及 APK 安装协调器、应用筛选和旧 Dashboard Widget 测试；额外 6 个设备发现、通道及无线控制测试文件共 24 项全部通过。

---

## 1. 核心字段与定义

### 1.1 `id` 字段 (底层连接与操作标识)
* **类属性**：`DiscoveredDevice.id` 与 `RegisteredDevice.id`
* **值来源**：来源于运行 `adb devices -l` 命令行输出的第一列。
  * **USB 物理连接**：通常为设备的**硬件序列号 (Serial Number)**（例如：`9889db434c44454d4f`）。
  * **TCP/IP 无线连接**：通常为 **`IP:Port`** 格式（例如：`192.168.1.100:5555`）。
* **作用**：
  * **命令执行**：由于 ADB 命令行需要通过 `-s <id>` 来指定特定的设备实例，因此所有底层的 Shell 操作（如投屏、安装应用、发送 keyevent）最终都由 `id` 字段来路由。
  * **状态表示**：每个 `id` 对应 adb runtime 探测到的一个具体连接实体。

### 1.2 `serial` 字段 (物理设备唯一标识)
* **类属性**：`RegisteredDevice.serial`
* **值来源**：系统会对在线设备自动发起 Shell 请求，按顺序尝试通过以下系统属性或命令拉取真实的**硬件序列号**：
  1. `getprop ro.serialno`
  2. `getprop ro.boot.serialno`
  3. `adb get-serialno` (兜底)
* **作用**：
  * **物理去重**：由于同一台手机可能同时通过 USB 和网络无线连接到电脑，产生两个不同的 `id`，系统会将这二者依据相同的 `serial` 聚合在一起，避免界面重复展示。

---

## 2. 核心业务机制

### 2.1 同一物理设备的分组与去重逻辑
在全局设备注册表更新时，[`DeviceRegistryNotifier._mergeDevices`](file:///Users/shijie/Documents/AdbManage/lib/core/providers/app_providers.dart#L1454) 会对候选的在线/历史离线设备进行合并：
```dart
// 按硬件序列号进行分组
final groups = <String, List<RegisteredDevice>>{};
for (final candidate in allCandidates) {
  final serial = _serialMap[candidate.id] ?? candidate.id;
  groups.putIfAbsent(serial, () => []).add(candidate);
}
```
* **归并与合并**：对于属于同一个 `serial` 组的多个设备实例，系统会根据 **在线优先、USB 优先** 的排序规则筛选出最佳候选（Best Choice），以此代表该设备展现在界面上。
* **数据融合**：代表物理设备的对象会融合同一 `serial` 组下所有的属性，包含 customName（别名）、在线 connections 列表等。

### 2.2 全局关联查询逻辑
当上层模块需要判定设备是否为当前所选，或者判断其 Android 系统版本、SDK 能力时，系统通过组合多重条件以容错：
```dart
final deviceAndroidVersionProvider = Provider.autoDispose
    .family<String?, String>((ref, deviceId) {
      final devices = ref.watch(deviceRegistryProvider);
      for (final device in devices) {
        if (device.id == deviceId ||
            device.serial == deviceId ||
            device.connections.contains(deviceId)) {
          return device.androidVersion;
        }
      }
      return null;
    });
```
如上所示，匹配一个设备的 `deviceId` 时，会通过 `id`、`serial` 以及无线/USB 双通道对应的 `connections` 列表三个维度交叉比对。

### 2.3 ADB 与 HDC 同地址时的路由判定

`HdcService.listDevices()` 仅接收状态明确为 `Connected` 的 HDC 目标。`hdc list targets -v` 中的 `Unknown`、`Offline` 不代表可用的鸿蒙设备，不能因此对该地址执行 `hdc -t <id> shell`；只有详细列表命令不可用时才回退到无状态列表。

`DeviceRegistryNotifier._mergeDevices()` 对相同 `id` 的活动设备先按在线状态去重；双方状态相同时，ADB 记录优先于 HDC 记录。去重结果同时用于设备展示、型号与产品缓存、序列号及版本拉取，防止 Android 的 `IP:Port` 被 HDC 记录覆盖后错误走 Harmony 命令。

回归：`flutter test test/harmony_device_serial_merge_test.dart` 覆盖 HDC `Unknown` 过滤和 ADB/HDC 同地址路由。手工验收可同时观察 `adb devices -l`、`hdc list targets -v` 与控制台日志：当 Android 地址仅在 HDC 中呈 `Unknown` 时，不应再出现针对该地址的 `hdc -t ... shell`。

当前 HDC 接入使用一次性 `list targets [-v]`，没有接入与 `adb track-devices` 对等的设备事件流。2026-11-09 起，主窗口 `DeviceDiscoveryTracker` 初始化后立即查询 HDC，此后每 2 秒自动调用 `HdcService.listDevices()`，使 HarmonyOS 与 Android 均能自动更新设备上下线，无需手动刷新。检测延迟为下一次检测周期加实际查询耗时；慢查询期间不叠加新请求。

HDC 检测独立于 ADB/iOS 初始化，避免其他平台初始化失败或阻塞影响鸿蒙发现；隐藏、最小化及切换 Tab 后保持检测。自动检测与用户刷新、连接/断开、服务重启后的刷新共享同一个在途 Future，完成后仅在设备列表变化时发布聚合快照。抛出异常时保留旧快照，下一周期重试；底层返回空列表仍按无在线设备处理。继续复用 `HdcService` 的状态过滤、型号缓存及 CLI 超时回收，不新增命令执行封装。5 秒 iOS 辅助轮询及自适应设备轮询不重复扫描 HDC。

子窗口不启动 HDC 自动检测，显式刷新能力保留。Tracker 销毁时取消 HDC Timer，忽略退出后迟到的查询结果，并阻止继续发起查询。此次不修改 UI、l10n、主题、投屏输入或跨窗口协议，也没有新增依赖和 Provider。

验证：`flutter test --no-pub test/device_discovery_poll_test.dart test/harmony_device_serial_merge_test.dart` 共 20 项通过，覆盖自动插拔、无变化不重复发布、ADB 失败隔离、慢查询与手动刷新合并、异常恢复、销毁和子窗口边界，以及 HDC 状态过滤与注册表合并。相关 Dart 文件定向 `flutter analyze --no-pub` 无诊断。未启动应用或操作真机；人工验收需确认 HarmonyOS USB 插拔及无线连接/断开后列表自动更新，在隐藏窗口后重复插拔并恢复窗口检查状态，并观察 Android 同时连接时路由正确。

### 2.4 HDC 瞬态错误与设备信息缓存清洗

HDC 在通信通道仍建立中时可能以退出码 `0` 输出 `[E0...]`、`The communication channel is being established` 或 `Please wait for several seconds`。`HdcService.run()` 与 Rust `HarmonyDriver` 必须把这些 stdout 文本转换为失败结果，设备列表解析也必须过滤同类提示，禁止将其当作 serial、model 或在线 target。

`HdcServiceDeviceInfo.isGenericOrInvalidModel()` 集中识别通用 HarmonyOS 占位名称及常见错误文本；设备注册表初始化时会清理已被错误提示污染的型号缓存。只有系统版本与真实型号均已获取时才把该设备记为已完成补全，否则保持后续异步重试，且不得用无效结果覆盖现有版本缓存。

回归：`test/harmony_device_serial_merge_test.dart` 覆盖通信通道提示过滤、有效型号保留、展示名称回退与历史污染缓存清理。按仓库规则未启动桌面项目；HDC 首次握手后的自动重试节奏和真机 UI 展示仍需手工验收。

### 2.5 iOS 列表型号与系统版本

`IosDeviceService` 对 Rust DAL 和 go-ios CLI 的设备列表共用解析逻辑，使用 `IosDeviceIdentity` 将 `ProductType` 转换为已核对的型号名称。目前复用 `IosModelSpec` 的 `iPhone8,1 → iPhone 6s` 映射，其他型号保留硬件标识，不将系统名称 `ProductName: iPhone OS` 当作机型。带 `level` 的日志即使包含 UDID 也不能生成设备记录。

`ProductVersion` 作为实际版本号存入 `DiscoveredDevice.product` 和 `devices.products`；`DeviceRegistryMerger` 将其填入列表共用的 `RegisteredDevice.androidVersion` 字段，显示为 `iOS 15.8.8`。当前发现版本优先于历史缓存，空值或 `iOS` 占位值不覆盖已知版本。离线记录和旧版 `iPhone OS (iPhone8,1)` 缓存也能直接显示型号与版本，用户别名仍优先，不依赖打开概览页面。

注册表补全元数据时跳过 iOS，不再对 UDID 发起 Android ADB 探测。此变更不增加 CLI 轮询、不修改投屏会话、UI 样式或多窗口设置协议。

验证：`test/ios_device_service_test.dart`、`test/ios_device_registry_test.dart` 覆盖 Rust/CLI 字段、日志过滤、未知型号、首次连接、旧缓存、别名、重连版本更新、缺失版本和重新加载；与 IP、Harmony 合并回归共 27 项通过，定向 `flutter analyze` 无问题。2026-10-06 真机只读 `ios list --details` 确认返回 `iPhone8,1 / 15.8.8`；未启动桌面应用，列表实际渲染仍待手工验收。

### 2.6 iOS 连接通道

`DiscoveredDevice` 和 `RegisteredDevice` 通过 `iosConnectionTypes` 保存发现阶段的 USB/Network 集合，`copyWith`、`toDiscoveredDevice` 与注册表合并需完整传递。不能套用 Android 的“ID 不含 IP 就是 USB”规则；iOS 网络连接仍使用 UDID 路由。未知通道不显示 USB 图标，断线后集合清空。同一设备多通道合并和旧 Rust 库兼容策略见 `ios-mirror-principles.md` 第 2 节。

2026-10-06 真机只读查询确认该 iPhone 6s 报告 `ConnectionType: Network`。解析与注册表测试覆盖双通道、网络转 USB、离线清理和 UDID 不变；`ios_connection_indicators_test.dart` 覆盖中英文、明暗主题下的网络/USB/双通道/未知/离线图标。Rust `ios_discovery_preserves_connection_types` 验证 FFI 序列化保留通道、过滤日志。未启动桌面应用；实际 USB 插拔与侧栏渲染待手工验收。

### 2.7 无序列号占位设备清理

部分 USB 枚举异常会让 `adb devices -l` 返回 `(no serial number)` 或全问号占位 ID。此类值不能用于 `adb -s <id>` 路由，也不能作为真实设备写入 `devices.history`。`DiscoveredDevice.hasUsableId()` 统一识别空值、`unknown`、`-`、`no serial number`、`(no serial number)` 和全问号 ID；`AdbService` 在解析设备列表时直接丢弃，`DeviceRegistryNotifier` 在合并前再次过滤。

历史版本已经持久化的占位记录由 `DeviceRegistryStorage.loadFromPrefs()` 自动移除，同时清理别名、型号、产品、IP、系统版本、SDK、备注、标签和 `devices.overview.<id>` 缓存。该清理只针对明确无效的占位 ID，不影响包含空格的合法 mDNS route；无需用户手动删除，重新加载设备注册表后异常行自动消失。

验证结果：31 项 Flutter 定向回归与 1 项 Rust 测试通过，12 个相关 Dart 文件定向静态分析无问题。

## 3. 设备管理命名约定（2026-10-31）

本次仅调整类、Provider、方法和文件命名，同步调用处、测试与文档；不改变设备发现、连接、配对、刷新、缓存或投屏逻辑。

### 3.1 类名与 Provider 的职责

| 原名称 | 当前名称 | 职责边界 |
| --- | --- | --- |
| `AdbDeviceTracker` | `DeviceDiscoveryTracker` | 汇总 ADB、HDC、iOS 发现结果 |
| `AdbHeartbeatController` / `HeartbeatPhase` | `DevicePollingController` / `DevicePollingPhase` | ADB/iOS 自适应轮询与频率阶段 |
| `WirelessConnectionNotifier` | `AdbWirelessConnectionNotifier` | 仅编排 ADB 无线连接 |
| `DeviceRegistryActions` | `DeviceConnectionActions` | 连接、断开及 TCP 开启 |
| `DeviceRegistryProbeService` | `DeviceMetadataProbeService` | 设备元数据探测 |
| `DeviceRegistryCleaner` | `DeviceDataCleaner` | 指定设备的缓存和持久化数据清理 |
| `HarmonyWirelessPairingView` | `HarmonyWirelessConnectionView` | HDC 无线连接入口 |
| `DeviceWirelessControls` / `DeviceWirelessStatusLabel` | `AdbWirelessControls` / `AdbWirelessStatusLabel` | ADB 无线按钮及状态 |
| `ScheduledTask` / `ScheduledTasksNotifier` | `ScheduledDeviceTask` / `ScheduledDeviceTasksNotifier` | 设备批量计划任务 |

发现入口使用 `discoveredDevicesProvider`，与保存历史和合并结果的 `deviceRegistryProvider` 区分；发现结果不保证在线。其他入口统一为 `deviceDiscoveryTrackerProvider`、`devicePollingControllerProvider`、`adbWirelessConnectionProvider`、`harmonyWirelessConnectionProvider` 和 `scheduledDeviceTasksProvider`。

### 3.2 方法名与实际行为

| 当前方法 | 行为 |
| --- | --- |
| `_clearStaleConnectionFailures()` | 清理已经连接成功的设备对应的过期失败状态 |
| `getMirrorTextureId()` / `isMirroring()` / `stopAllMirroring()` | `IosDeviceService` 的 Texture 查询、投屏状态和会话停止 |
| `_scheduleDeviceMetadataProbe()` / `_scheduleHarmonyMetadataProbe()` | 异步调度元数据探测 |
| `_tryRefreshDeviceRegistry()` | 连接操作后尝试刷新，保留原有异常处理 |
| `_refreshDiscoveredDevicesAndRegistry()` | 查询三平台并更新注册表 |
| `setAllChecked(bool checked)` | 根据参数设置所有设备代表项的选中状态 |
| `clearDeviceData(ref, deviceId)` | 清理指定设备数据 |
| `connectNetworkDevice()` / `disconnectNetworkDevice()` | 连接或断开网络 transport |
| `enableTcpAndConnect()` | Registry / Actions 开启 TCP 监听并连接 |
| `connectPreferredAdbWireless()` | Registry 的 ADB 无线优选入口 |
| `pairAndConnect()` | ADB 编排器及 Notifier 的配对后连接流程 |
| `prepareWirelessOverUsb()` / `_prepareWirelessOverUsb()` | 使用 USB 通道准备无线连接 |
| `_switchTlsToTcpWithFallback()` | 尝试 TLS 切换 TCP，失败回退 |
| `AdbService.pollDevices()` | 定时查询设备列表，不是 `adb track-devices` 进程 |
| `_buildSystemVersionCell()` | 展示 Android、HarmonyOS 或 iOS 系统版本 |

文件名跟随类名调整；`device_mirror_window_launcher.dart` 表达投屏窗口启动职责，`device_wireless_connection_dialog.dart` 同时承载 Android 配对和 HarmonyOS 连接，内部类为 `_DeviceWirelessConnectionDialog`。原目录和 `part` 结构保持不变，相关测试文件名同步更新。

### 3.3 兼容边界与回归范围

- `androidVersion` 字段、JSON Key、SharedPreferences Key、l10n Key、MethodChannel 协议保持不变，无数据迁移。
- ADB/HDC CLI 参数、真实 `pair` / `track-devices` 命令、HDC 的 `connectWireless()` / `disconnectWireless()` 保持不变。
- 投屏生命周期、线程和 Isolate 边界、轮询间隔、UI 样式、中英文文案与主题均不调整。
- 更新现有测试中的导入、Provider override、Fake override 和方法调用，覆盖 ADB 无线编排、设备合并/IP、Harmony 自动重连、iOS 列表与投屏及 Dashboard 消费入口。
- 手工验收路径：设备列表刷新与选择、Android 配对/USB 转无线/TLS 回退、Harmony 连接与断开、iOS 投屏启停。按要求未启动应用或操作真机，此处仅记录后续验收路径。


### 3.4 本次验证结果

- 在修改前与修改后分别执行相同的 18 个测试文件：两次均为 **83 项通过、12 项失败**，失败测试名称完全一致。既有失败来自 `app_pinyin_filter_test.dart`、`apps_tab_filter_test.dart` 及 `widget_test.dart`，涉及旧 UI 查找/断言和布局；本次仅重命名，不扩展修复这些问题。
- 两次 `flutter analyze --no-pub` 均为 **39 条 warning/info，无 error**；归一化重命名路径和行列号后，诊断内容完全一致，无新增诊断。
- 45 个 Dart 文件的 token 对比符合限定的重命名映射，额外差异仅为职责注释；`git diff --check` 通过。
- 旧符号与旧路径检索仅保留本节迁移表及不变的 `connectDevice` l10n Key；CLI 字符串和持久化 Key 不变。
- 未启动桌面应用，未执行真机验收；上述结果不等于全仓测试通过。

## 4. 共享接收设备的离线可见性（2026-11-09）

局域网共享的重连记录统一保存在共享管理，不再用回环 `127.0.0.1:动态端口` 离线设备行充当历史入口。`DeviceRegistryMerger.mergeDevices` 在物理序列号归并前，依据当前发现或缓存的 `anydeck_shared_device` 产品标记排除已断开的共享通道；在线共享照常展示，端口后来被明确的其他在线设备使用时不沿用旧标记。

过滤只作用于共享通道，不删除同序列号的 USB、普通无线 ADB、本地备注或标签。`device_share_registry_visibility_test.dart` 覆盖缺失/离线共享隐藏、在线共享显示、本地 USB 保留及回环端口复用；历史重连、私有凭据和指定 Wi-Fi 自动准备见 `adb-lan-device-sharing.md` 第 9 节。

## 5. ADB transport 变化发布（2026-11-16）

同一设备快速重连时可能始终显示 `device`，但 `transport_id` 已变化。`DeviceDiscoveryTracker` 的列表去重必须比较 `transportId`，及时发布新快照并更新 `currentDevices`；不能仅以 ID、在线状态、型号和产品标记判断未变化。共享会话绑定具体 transport，旧快照可能误停刚创建的共享，相关事件归属与诊断见 `adb-lan-device-sharing.md` 第 12 节。

`device_discovery_transport_test.dart` 使用真实格式的 `track-devices` 帧验证只变 transport 也发布，完全相同的快照不重复发布；不启动外部 ADB 或桌面应用。

## 6. Android 模拟器身份与连接历史（2026-11-25）

ADB 的 `emulator-<port>` 随实例启动端口变化，多个 AVD 也可能共用由模拟器版本生成的序列号。注册表优先读取 `adb -s <id> emu avd name`，在线且 console 无结果时读取 AVD 系统属性。每个 transport 代次只临时查询一次，复用端口后丢弃旧请求结果。同一 AVD 在列表和设备墙显示一个代表项，在线代表使用实际 ADB 端口。

旧缓存包含标准 Android Emulator 产品号时，按 API、ABI 和 16 KB 镜像特征匹配本机配置。唯一候选用于展示，多个候选继续独立展示，随后以实际读取的 AVD 名称为准。已确认的 AVD 与端口关联单独保存，端口复用时保留原 AVD 的离线记录和编辑数据。编辑弹窗在备注下方显示曾用端口，按最近连接时间倒序排列，并标识当前在线连接。每个 AVD 和端口记录最近一次连接的起止时间，上线时取发现快照的时刻，断开或 transport 被替换时结束该次连接。时间以 UTC 保存，界面按本地时区显示并计算时长。在线记录显示「进行中」并每秒更新时间，断开后固定时长。同一 transport 的重复快照不覆盖时间。旧缓存和应用未观察到的时间标记为「时间未记录」。

验证入口为 `test/emulator_device_registry_test.dart` 和 `test/device_edit_connection_history_test.dart`。覆盖旧记录唯一与多候选、端口变化、同端口不同 AVD、迟到响应、缓存重载、编辑数据归属、起止时间更新与持久化、在线时长、底部历史区域及中英文显示。

## 7. Android 与 HarmonyOS 模拟器标签（2026-11-26）

- 设备列表、设备墙、搜索和「编辑设备信息」复用现有标签标识，中文为「模拟器」，英文为「Emulator」。弹窗自动预填，保存时只写入自定义标签。已有同义标签时保留原文，不重复添加。
- Android 沿用 `emulator-<port>` 和 AVD 身份，旧版 HDC 也支持 `emulator-<port>`。设备管理与侧栏对在线 HDC 回环端点、或上报型号为 `emulator` 的端点共用一次系统属性查询。非空的 `ohos.qemu.hvd.name`、完整值为 `emulator` 的产品型号或名称，以及以 `emulator 版本号` 开头的软件构建信息，均可识别模拟器。
- 首次读取旧缓存时，注册表保留 `devices.harmonyEmulators.v1` 已确认的端点，并从鸿蒙记录的型号或系统版本中的模拟器构建标记补回漏标设备。识别结果单独保存到 `devices.harmonyEmulators.v2`，已有这些信息的设备无需重连即可显示标签。端点重新上线后按当前设备确认，真机复用端口会清除旧标记。用户设置的别名、备注和标签不参与设备类型识别。
- 同一设备的多个 HDC 通道合并为一行时，在线设备采用当前在线通道的识别结果，全部离线后可沿用任一历史通道的标记。
- 回归覆盖中英文弹窗预填和保存、列表与设备墙标签、标签搜索、真机排除、HDC 探测复用、离线恢复与端口复用。设备端能力通过测试替身验证，实际 DevEco 与 Android 模拟器的联机显示仍待桌面验收。
- 2026-12-03 的局部回归共 33 项通过。`test/harmony_emulator_tag_test.dart` 从旧缓存还原设备，在列表和设备墙检查实际标签，并覆盖仅有型号、仅有构建标记、真机别名为 `emulator` 及多通道合并。同步运行了设备注册表、列表展示和侧栏导航测试。
