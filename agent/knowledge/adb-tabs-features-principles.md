# Knowledge: adb-tabs-features-principles (各 Tab 功能与实现原理指南)

## 概述
本指南记录了 AnyDeck 中各个工具 Tab（工具卡片页）的业务功能说明与底层技术实现原理（包括关联的 ADB 命令、系统原理与数据流设计）。在对相关业务进行重构、迭代或优化性能时，应遵循本指南的原则与规范。

### 设备侧栏图标

- Android、HarmonyOS、iOS 设备侧栏的概览、控制、应用、进程、文件、日志、截图、Web、终端、性能和网络入口统一使用 `AppNavigationIcons` 中的 Lucide 线框图标；应用页网格视图按钮复用应用图标。
- Android 和 HarmonyOS 的侧栏依次显示截图录屏（Tab 9）、网页调试（Tab 7）、终端调试（Tab 5）。调整显示顺序时保留各自的 Tab 编号。iOS 没有终端入口，顺序不变。
- 截图参考中的“布局分析”图标映射为 `AppNavigationIcons.layout`。当前布局分析与截图录屏共用 Tab 9，没有独立的侧栏入口。
- 选中入口的图标及文字使用主题主色，底色使用主题主色的透明层，以兼容 Light/Dark。图标包为 `lucide_icons_flutter`，新增入口时在集中映射中选择同系列图形。

应用、进程、文件和日志 Tab 内容区的筛选输入框不显示前缀图标，保留筛选提示文字与必要的清除、历史记录按钮。四处复用 `DashboardHistoryTextField` 的焦点下拉、选择、删除与回车提交交互；应用和进程通过 `DashboardSearchToolbar` 接入，文件的 Android/Harmony 页面复用 `FileHistoryFilterField`。应用沿用原有 `apps_search_history` 缓存，进程和文件分别保存最多 10 条历史；文件两种系统页面共用一份记录。应用历史下拉固定显示 DEBUG 快捷项，不将该项作为普通历史，选择后切到“全部”应用并精确筛选 `debuggable` 包。输入框保留水平内边距，避免文字贴边；左侧导航栏图标不受影响。

历史列表项的删除按钮使用固定 24px 宽度，长搜索词由文本区域省略显示，避免窄筛选框展开下拉时发生 `RenderFlex` 横向溢出。应用 Tab 的工具栏只创建一个 `DashboardHistoryTextField`；桌面页面通过 `IndexedStack` 保留其他 Tab 状态，仅绘制当前 Tab。

历史下拉层使用 `OverlayPortal.overlayChildLayoutBuilder` 按输入框的位置和宽度定位，随输入框销毁而移除。不要在 `didUpdateWidget` 中直接对独立 `OverlayEntry` 调用 `markNeedsBuild`；历史更新发生在页面 build 期间时会触发 `setState() or markNeedsBuild() called during build`，随后可能使页面布局异常。应用工具栏展开历史、更新记录和切换页面时应保持单个筛选框且无溢出。

---

## 1. 概览 (Overview Tab)

### 功能说明
展示当前选中设备的系统基础信息与硬件配置；Android、iOS 与纯血 HarmonyOS NEXT 按各自平台能力展示对应字段。支持点击卡片内的任意属性值，一键复制到剪贴板。

### 信息层级与响应式布局
- Android 与 HarmonyOS 的顶部身份卡用电量百分比和充电状态替代重复的“在线”标记；iOS 暂沿用原状态位。Android 在概览的组合 shell 查询中解析 `dumpsys battery` 的 `level/scale/status`；HarmonyOS 调用 `hidumper -s BatteryService -a -i`，以 `capacity` 读取百分比、`chargingStatus` 区分充电中/未充电/已充满，不能把 `batteryLevel` 的等级值当百分比。电池数据写入概览缓存，离线时不展示可能过期的缓存电量。
- 顶部设备摘要统一展示状态、产品名称/品牌、型号、序列号和 Android ID；下方不再重复基本信息。iOS 与 HarmonyOS 的设备 ID 已等同于序列号时不再重复展示第二份标识符。
- Android/系统版本独占一行，内存与存储空间作为下一行的重点状态卡。Android 的 `androidVersion` 展示时拆为主版本和 API badge，并在标题后展示 info icon；仅当鼠标悬浮 info icon 时，才通过 `AndroidVersionHelper.getApiMappingTooltip` 显示黑色 API mapping 提示。厂商系统仅在版本卡内展示，与主版本横向排列，空间不足时自动换行。内存与存储共用 `_OverviewCapacityCard`，统一展示“当前已用 / 总量”、已用比例与进度条；容量缺失时隐藏比例及进度条。
- 可用宽度不小于 720px 时，内存居左、存储居右，详情卡也采用双列布局；更窄时改为单列堆叠。系统与网络、屏幕与显示使用紧凑键值行，并保留点击复制和密度 tooltip。
- 系统版本卡按内容自然撑高，取消原先 272px 最小高度，收紧厂商系统下方留白；详情卡使用固定比例的 label 列和左对齐 value 列，保证不同长度参数的起点一致。禁止通过 `IntrinsicHeight` 包裹内部含 `LayoutBuilder` 的组件，否则 Flutter intrinsic size 计算会抛异常并导致 Overview 空白。
- 容量卡按内容导航：点击存储容量、已用比例或进度条切换到文件 Tab（index 3）；点击内存卡对应内容切换到进程管理 Tab（index 6）。标题及卡片空白区域不触发跳转。

### 概览顶部摘要窄窗布局
- `_OverviewIdentityCard` 按卡片内部可用宽度布局。720 px 起沿用横排，600 至不足 720 px 时状态靠左、右侧信息分两排，不足 600 px 时状态并排置顶，信息再占最多两排。
- `_OverviewIdentityGrid` 按平台实际字段两两分组，末尾单项铺满整排。继续用 `_OverviewIdentityItem` 复制原值，不增加设备查询。布局与复制回归见 `test/overview_identity_test.dart`。

### 产品名称与型号展示（2026-10-30）
- 需求：Android 概览同时保留产品名称与硬件型号，例如“荣耀Magic V6”和“PNM-AN10”，不能仅显示产品名称而遗漏型号。
- 实现：`dashboard_overview_widgets.dart` 的 `_OverviewIdentityCard` 复用 HarmonyOS 已有的独立型号项，将展示范围扩展到 Android；产品名称与品牌保留原位置，型号使用现有 `model` 中英文标签，并复用身份项的主题样式、响应式布局和点击复制交互。
- 数据来源：产品名称使用 `DeviceOverview.name`，Android 依次读取 `ro.config.marketing_name`、`ro.product.marketname`、`ro.product.vendor.marketname`，最后回退 `ro.product.model`；型号使用 `DeviceOverview.model`，读取 `ro.product.model` 并回退 `ro.product.vendor.model`。两者已随概览缓存保存，本次仅调整展示，不增加 ADB 查询、Provider 或跨窗口消息。
- 边界：型号为 `-`、空字符串或纯空白时隐藏型号项，保留产品名称与品牌；名称与型号相同时仍按两个字段展示，便于识别与分别复制。HarmonyOS 保持独立型号项，iOS 保持名称下方的现有型号说明。
- 回归：`test/overview_identity_test.dart` 覆盖 1000px/800px/600px、中英文、Light/Dark、名称与型号分别复制、型号缺失及 HarmonyOS 展示；同时运行原有概览布局、iOS 布局和数据解析/缓存测试。未启动桌面应用，截图对应真机的最终展示留待手工确认。
- 验证结果：上述 4 个测试文件合计 29 项通过；修改文件的定向 `flutter analyze --no-pub` 无问题，新增测试文件格式检查及 `git diff --check` 通过。

### 折叠机内外屏分辨率（2026-10-30）
- 需求：Android 折叠机在“屏幕与显示”卡片中分别显示“内屏分辨率”和“外屏分辨率”；原有分辨率行改为“当前屏幕分辨率”，继续反映 `wm size` 的 override。普通单屏设备与旧缓存保留原布局；中英文标签共用现有主题与点击复制组件。
- 采集：复用概览已有的 `getprop` 和 `dumpsys display`，仅在现有 basic shell 批次末尾追加只读 `cmd device_state print-states`。仍为 6 个 ADB 请求，沿用 15 秒超时，不新增进程轮询、Provider 或多窗口消息。状态命令不可用时允许使用已知厂商折叠属性，不能影响其他概览字段。
- 解析：`FoldableDisplayParser` 按 `uniqueId="local:<数字>"` 去重 `INTERNAL / BUILT_IN` 物理屏，包含 OFF 屏幕，过滤 scrcpy、虚拟屏和外接屏。每块屏取最大支持模式的尺寸；尺寸按现有“高 x 宽”约定展示，当前逻辑尺寸和投屏使用的 `rawResolution` 保持独立。`DisplayDeviceInfo` 的尺寸表示自然方向，不随旋转改变，字段语义见 [AOSP DisplayDeviceInfo](https://android.googlesource.com/platform/frameworks/base/+/master/services/core/java/com/android/server/display/DisplayDeviceInfo.java)。
- 内外屏判断：优先使用明确的 Inner/Cover、内屏/外屏名称；没有名称时，必须先有折叠属性或 CLOSED/FOLDED 与 OPEN/FLAT 等支持姿态证据，再按系统上报 DPI 估算物理面积，较大者作为内屏。缺少 DPI 时回退最大像素面积。这一步属于通用尺寸推断；两屏面积差不超过 10%、尺寸缺失、只有一块物理屏或多于两块屏时不强行标注，回退原有单屏摘要，不维护猜测机型表。
- 数据与职责：`FoldableDisplayInfo` 独立保存内外屏摘要，`DeviceOverview.foldableDisplays` 接入 JSON 与 `copyWith`，离线可读取；旧缓存默认 `null`。原分辨率格式化、逻辑密度与刷新率解析移入 `AndroidDisplayParser` 复用，保留 `DeviceInfoService.formatDisplayResolution` 兼容入口，服务文件收敛到 500 行内。iOS/HarmonyOS 继续使用各自原字段。
- 自动验证：双屏解析、缓存往返、缩放分辨率隔离、折叠切换、单屏/虚拟屏过滤，以及中英文、明暗主题、1000px/600px 布局、复制和离线展示均已覆盖；连同原有概览与截图选屏回归，共 68 项测试通过。修改范围定向静态检查与新增文件格式检查通过。
- 实机证据：2026-10-30 只读查询连接中的 HONOR PNM-AN10，物理内屏为 `2172 x 2352`（ON），外屏为 `1080 x 2420`（OFF），同时存在 scrcpy 虚拟屏。用本次 Dart 解析器读取完整 91,103 字符的原始快照，得到内屏 `2352x2172`、外屏 `2420x1080`；外屏熄灭时仍能读取。Samsung 尺寸与翻盖机由样例回归覆盖，未声称完成对应真机验收；未启动桌面应用，实际 UI 与实体折叠切换仍待手工确认。

### 本次布局与内存回归
- `test/overview_layout_test.dart` 独立渲染 `DeviceOverviewContent`，覆盖 1000px/600px、中英文与明暗主题，验证容量可见、左右/上下排列且无 overflow，避免依赖其他 Tab 的原生 WebView。
- `test/device_memory_info_test.dart` 覆盖新旧内核内存口径、未知值、数值边界与旧缓存；`test/device_overview_test.dart` 覆盖 ADB 查询结果接入与缓存往返；投屏悬浮信息继续保持总内存展示。
- 真机回归：打开概览、刷新并确认已用量更新；点击内存/存储内容检查进程/文件 Tab 跳转；旧缓存刷新前允许展示 `- / 总量`。本次不运行项目或执行真机查询。

### Samsung One UI 识别修复（2026-11-17）

- 原因：厂商系统 helper 缺少三星分支，`customOs` 返回 `-`；旧 l10n 将这个未知状态显示为“原生 Android / Stock Android”。品牌 Logo 与 ROM 识别走不同链路，因此出现三星 Logo 正确、系统却误报的情况。
- 实现：复用整包属性中的 `ro.build.version.oneui`，以十进制读取 `major * 10000 + minor * 100 + patch`，例如 `90000 → One UI 9.0`、`60101 → One UI 6.1.1`；补丁位为零时省略。编码方式交叉核对 [Fastfetch 源码](https://github.com/fastfetch-cli/fastfetch/blob/dev/src/detection/displayserver/displayserver_android.c)，属性读取也见 [Material Components 源码](https://github.com/material-components/material-components-android/blob/master/lib/java/com/google/android/material/color/DynamicColors.java)。
- 边界：属性缺失、空值、`unknown`、零、负数、主版本为零或非十进制整数均返回未知；不根据 Samsung 品牌、型号、Android release 或 API Level 推测 One UI。旧缓存仍兼容 `-`，在线刷新后写入正确版本，离线继续使用缓存。后续按用户要求将未知系统文案恢复为“原生 Android / Stock Android”，见 [多品牌系统识别巡检](adb-custom-os-detection.md)。
- 真机证据：只读查询已连接的 `SM-F9710`，返回 `oneui=90000`、`release=17`、`sdk=37`；将本次真机属性传入修复后的 Dart helper，得到 `One UI 9.0`。未启动桌面 App，最终运行包画面待验收。
- 影响范围：仅调整共享解析 helper 和 l10n，不增加依赖、Provider、缓存字段、ADB 请求或轮询；沿用原有主题与多窗口语言机制，不涉及投屏、设备写操作或 UI 布局。
- 自动回归：`android_version_helper_test.dart` 覆盖主/次/补丁与双位主版本、空白清理及非法属性；`device_overview_test.dart` 覆盖旧缓存刷新、Android/One UI 版本分离及离线回退；`overview_custom_os_test.dart` 覆盖中英文、Light/Dark、未知状态及 HarmonyOS/iOS 不展示 Android 厂商字段。同时回归原有概览布局、身份、iOS 与查询失败保护。
- 验证结果：上述 7 个相关测试文件共 85 项通过；5 个修改/新增 Dart 文件定向 `flutter analyze --no-pub --no-fatal-infos` 通过，无 error/warning，仅有 Widget 测试使用现有 Flutter API 的 3 项 SDK 弃用 info。全仓静态检查无 error，仍有未改动文件的 5 项 warning 与其他 info；`git diff --check` 通过。
- 人工回归：更新运行包后保持三星在线，打开概览并刷新，确认 Android 与 One UI 各自显示对应版本；切换语言和主题、断线再连接，并检查旧缓存刷新后仍保留正确 One UI 信息。

### 底层原理与命令
1. **秒开设计（本地缓存）**：
   - 优先尝试从本地持久化（`SharedPreferences`）加载历史缓存的设备信息进行即时渲染，以防 ADB 刚连上时接口查询延迟导致页面白屏。
   - 随后异步发起 ADB 查询，并在获取到最新数据后静默刷新 UI，同步更新缓存。
   - 连接列表由 `deviceRegistryProvider` 维护轻量缓存，在线设备被发现后会立即异步读取 `getprop ro.build.version.release` 与 `getprop ro.build.version.sdk`，并持久化 `androidVersion`（格式 `Android <release> (API <sdk>)`）和 `sdkVersion`。后续再补齐 `serial`、`model`、`product` 和 Wi-Fi IP，且 USB/Wi-Fi 合并后会保留同一份版本缓存。
   - 概览页的 Android 版本展示优先复用 `deviceRegistryProvider` 的全局版本值，不再依赖概览页首次查询版本；其他业务逻辑应通过 `deviceAndroidVersionProvider(deviceId)` 或 `deviceSdkVersionProvider(deviceId)` 读取版本，避免重复执行版本查询命令。
   - 概览页“厂商系统”由 `DeviceInfoService` 已执行的整包 `getprop` 结果解析，不新增 ADB 子进程。`AndroidVersionHelper.getCustomOsVersion` 统一处理品牌 ROM 与显式刷机系统属性，具体属性、优先级和验证边界见 [Android 厂商系统版本识别](adb-custom-os-detection.md)；识别结果通过 `DeviceOverview.customOs` 缓存并展示，未命中时按用户要求由 l10n 显示“原生 Android / Stock Android”。
   - `androidVersion` 仅保留 Android release 与 API Level，厂商系统独立展示，避免同一信息在两个概览卡片重复出现。旧版 Overview 缓存没有 `customOs` 时按 `-` 兼容读取，设备在线刷新后自动补齐。
   - Overview UI 以 `DiscoveredDevice.isHarmony` 为纯血鸿蒙设备的 source-of-truth。HarmonyOS NEXT 将 HDC 已写入 `DeviceOverview.androidVersion` 的系统版本显示为“鸿蒙系统版本”，标题后的 info icon 直接以 HarmonyOS 为初始平台打开版本与 API 分布窗口，不展示 Android API mapping tooltip；同时不构建“厂商系统”字段，避免出现“原生 Android（或未检测到）”误导提示。Android 与 iOS 的现有版本展示不受影响。
2. **核心属性查询命令**：
   - **系统属性**：利用 `adb shell getprop <key>` 读取。
     - 品牌：`ro.product.brand`
     - 型号：`ro.product.model`
     - 系统版本：`ro.build.version.release`
     - API 级别：`ro.build.version.sdk`
   - **标识符**：Android ID 采用 `settings get secure android_id` 查询。
   - **处理器与内存**：解析 `/proc/cpuinfo` (处理器名称与核数) 及 `/proc/meminfo`。鸿蒙真机可能不开放 SoC 名称与 `/proc/cpuinfo`，此时只展示 `nproc` 逻辑核心数和 `const.product.cpu.abilist` CPU ABI，标题明确为“CPU 核心与架构”，禁止根据机型猜测芯片型号。`DeviceMemoryInfo` 从已有分组查询中解析 `MemTotal` 和 `MemAvailable`，已用内存为两者之差；旧内核无 `MemAvailable` 时，以 `MemFree + Buffers + Cached + SReclaimable - Shmem` 估算可用量并限制范围，字段不足则显示未知，不新增 ADB command 或后台轮询。`DeviceOverview.memory` 保留总量语义，新增 `memoryUsed` 存储当前已用量并同步 JSON 缓存；旧缓存和暂不支持的平台默认为 `-`，占用随概览刷新更新。参考 [Linux meminfo 文档](https://docs.kernel.org/filesystems/proc.html)。
   - **鸿蒙型号**：营销名称（如 `nova 12 Ultra`）与产品型号（如 `ADA-AL00U` / `BRA-AL00`）必须分开展示；产品型号统一取 `const.product.model`，不从连接 ID 或营销名称推断。
   - **存储空间**：运行 `df -h /data` 查询用户分区的总容量、已用空间与可用空间。
   - **屏幕参数**：
     - 分辨率：Android 运行 `wm size` 获取物理分辨率（`Physical size`）及当前缩放分辨率（`Override size`），HarmonyOS 解析 RenderService 的 `physical resolution`；设备原始值保持“宽 x 高”供投屏比例计算，概览显示统一转换为“高 x 宽”。
     - 屏幕密度与刷新率：运行 `wm density` 读取逻辑密度；读取 `/sys/class/graphics/fb0/measured_fps` 或 `dumpsys SurfaceFlinger` 帧率参数。
   - **网络状态**：
     - IP 地址：运行 `ip address show wlan0` 或 `ifconfig wlan0`，通过正则过滤 `inet` 后的网段。
     - MAC 地址：读取 `/sys/class/net/wlan0/address` 或 `getprop ro.boot.wifimacaddr`。

---

## 2. 控制 (Control Tab)

### 功能说明
提供与设备物理交互的面板。包含按键模拟操作（电源键、音量控制、返回键、Home键等）、嵌入式 Scrcpy 投屏启动器（配置分辨率、码率、帧率、置顶及息屏控制）、内嵌摄像头预览（`CameraPreviewDialog`，弹窗内选择前置/后置/前后双摄并手动启停，仅 macOS + Android 12+，详见 [内嵌摄像头预览](./adb-embedded-camera.md)）、保存的 Wi-Fi 密码管理器、以及证书快速导入工具。摄像头入口挂在快捷操作区，iOS 设备隐藏。

### Android 控制页布局

- 「设备操作」分为设备交互、系统开关、投屏与采集三组。组内控件水平和垂直间距均为 8，组间距为 12，七张功能卡之间为 16，单位均为 Flutter 逻辑像素。
- 系统高级设置按卡片可用宽度排版。内容区达到 700 时共用左侧标签列，更窄时标签移到控件上方。字体和分辨率的自定义输入与各自提交按钮一起换行，DPI 减号、数值和加号一起排列。
- 电源区域按可用宽度排列一至三列，长模式名称可以换行。设备离线仍使用整页交互保护，电源指令仍须确认。布局测试覆盖 1100 × 780 中文浅色、700 × 400 英文深色、表单提交及离线点击，见 `test/android_control_layout_test.dart`。
- macOS Debug 连接 Mi MIX 3 实测，宽窗可打开并取消「输入文本」、查询并关闭「前台窗口」；700 × 400 窄窗内两组自定义输入与各自的提交按钮同行，最后一项电源操作可滚动到。

### 底层原理与命令
1. **物理按键模拟**：
   - 基于 `adb shell input keyevent <KEYCODE>` 注入物理按键事件。例如：
     - 返回键：`input keyevent 4` (`KEYCODE_BACK`)
     - Home 键：`input keyevent 3` (`KEYCODE_HOME`)
     - 电源键：`input keyevent 26` (`KEYCODE_POWER`)
     - 音量加/减/静音：`input keyevent 24` / `25` / `164`
   - 投屏工具栏音量键支持长按快捷操作：长按音量+ 将媒体流设置到最大，长按音量- 将媒体流设置为 0。实现时优先读取 `deviceSdkVersionProvider(deviceId)`，再按 Android 版本选择底层命令：Android 11+ 使用 `cmd media_session volume --stream 3 --set <value>`，Android 8-10 使用 `media volume --stream 3 --set <value>`，Android 8 以下使用 `service call audio` 候选 transaction code。部分 Android 15 ROM 会让 `--set` 返回 0 但不改变当前输出设备音量，因此设置后必须通过 `--get` 回读边界；未生效时在单次 ADB 命令内批量注入 30 次音量 keyevent，最终结果才可驱动成功 Toast。
2. **Scrcpy 投屏集成 (External / Embedded)**：
   - **启动控制**：利用 `Process.start` 启动宿主机已安装的官方 `scrcpy` 执行文件，传入设备 ID 参数 `-s <deviceId>`。
   - **参数配制项**：通过命令行选项控制镜像属性：
     - 限制大小：`--max-size <1024/1920>`
     - 视频码率：`--video-bit-rate <4M/8M>`
     - 息屏投屏：`--stay-awake` (投屏时开启物理保持唤醒) 或通过控制端口发送指令将 Android 设备的物理屏幕熄灭。
     - 进程生命周期：通过 Riverpod `ref.onDispose` 统一关闭底层 `scrcpy` 进程，防止僵尸后台残留。
   - **手机快捷设置弹窗**：投屏独立窗口工具栏和控制 Tab 共用 `DeviceSettingsPopup`。弹窗通过 `deviceOverviewProvider` 读取当前字体缩放、显示密度、布局边界、点按反馈状态；写入侧复用 `DeviceActionService` 的 `setFontScale`、`setDisplayDensity`、`toggleLayoutBounds`、`setShowTouches`、`setDarkMode`，执行成功后刷新 `deviceOverviewProvider`，避免重复手写 adb 命令。弹窗内的“快捷跳转”复用已有 `openDeveloperSettings`、`openWifiSettings`、`openMainSettings`、`openDeviceInfoSettings`、`openLocaleSettings`、`openManageApplicationsSettings` 等 Android Settings Intent，作为轻量入口，不在 UI 层手写 `adb shell am start`。
   - **Android 前台窗口**：控制页和投屏工具栏共用一次 `dumpsys window | grep mCurrentFocus` 查询。弹窗居中展示可复制的 `包名/完整 Activity 类名`，窄窗口内自然换行，“关闭”按钮在正文下方居中对齐。以点开头的类名自动补全。多屏记录按原序去重，跳过空焦点与系统窗口；没有可识别组件时显示本地化提示。
   - **返回键长按强停**：投屏工具栏返回键短按仍发送 `KEYCODE_BACK`。长按时先通过 `dumpsys window | grep mCurrentFocus` 获取前台包名并在窗口内提示应用名；若继续按住且前台不是 HOME/Launcher，则执行 `am force-stop <package>`。桌面包通过系统 HOME resolve 和常见 launcher 包名识别，只提示“桌面”，不执行强停。
   - **电源键与关闭物理屏幕状态同步**：投屏工具栏的“关闭/开启设备屏幕”通过 scrcpy control message 设置 Android 物理屏幕模式，并用 `screenPowerOffProvider` 渲染 UI 状态。用户再点击电源键 (`KEYCODE_POWER`) 时，设备会离开该受控物理屏幕模式；因此电源键命令成功后必须同步将 `screenPowerOffProvider(deviceId)` 重置为 `false`，避免手机真实亮灭状态和软件图标状态不一致。
   - **截图服务按设备类型分流**：Screenshot Tab 和投屏工具栏必须以 `DiscoveredDevice.isHarmony` 为 source-of-truth。纯血 HarmonyOS NEXT 设备调用 `HdcService.captureScreenshot(deviceId)`，Android 设备调用 `AdbService.captureScreenshot(deviceId)`；不得把 HDC `connectKey` 传给 `adb -s`，否则会得到 `device '<connectKey>' not found`。
   - **快捷跳转反馈（2026-10-09）**：控制 Tab 的全部快捷跳转（含工程模式、自定义链接）和 `DeviceSettingsPopup` 的系统设置入口共用 `runDeeplinkAction`。使用本地化 `deeplinkSuccess` / `deeplinkFailed` 显示“跳转成功 / 跳转失败”，不在 Toast 中显示 `Starting: Intent` 或原始错误输出；沿用 `DashboardSnack` 成功/错误图标。非零退出码、输出中的明确 `Error:` / `Error type` / 异常行以及 Future 异常均显示失败；已运行 Activity 接收 Intent 的 Warning 仍视为成功。设备断连沿用 registry 同步，异步返回时检查 Context 生命周期；跳转不触发无关的设备概览刷新。
   - **验证与交接边界**：`test/deeplink_feedback_test.dart` 覆盖中英文成功/失败 Toast、零退出码错误、已有 Activity 的正常 Warning、URI 中含 Error 字样和执行异常。手动回归应验证控制 Tab、手机设置弹窗、自定义链接在可打开/不可打开目标、设备断开和中英文切换时的提示；未启动应用，未做真机验收。“跳转成功”表示启动命令执行成功，不代表已回读并确认目标页面实际可见。本次不修改 ADB 命令、工程模式候选回退、投屏流、主题或跨窗口语言同步机制。
3. **已存 Wi-Fi 密码读取 (需 Root)**：
   - 依次检测三代 Android 系统配置路径，以 `cat` 命令读取其内容并在 Host 端进行 XML/conf 解析：
     - Android 11+ 路径：`/data/misc/apexdata/com.android.wifi/WifiConfigStore.xml`
     - Android 10 路径：`/data/misc/wifi/WifiConfigStore.xml`
     - 旧版本 Linux conf 路径：`/data/misc/wifi/wpa_supplicant.conf`
   - 解析其中的 `<Network>` 结构块（或 `network={...}` 块），提取 `SSID`、`PreSharedKey`/`WEPKey` 以获取 Wi-Fi 密码。
4. **证书快速导入**：
   - 参见 [证书管理机制](./adb-cert-management.md)。用户证书调用 `com.android.certinstaller/.CertInstallerMain` Intent 调起系统安装；系统证书（需要 Root）使用 Subject Hash 命名并拷贝到 `/system/etc/security/cacerts/`。Android 10+ 使用 `tmpfs` 挂载，Android 14+ 需利用 `nsenter` 绑定挂载 Conscrypt APEX 目录。
5. **布局边界按钮状态**：
   - 控制 Tab 的按钮由 `deviceOverviewProvider(deviceId).layoutBoundsEnabled` 驱动。`toggleLayoutBounds` 执行结束后刷新该设备概览；回读为开启时显示主题色实心按钮，再次点击发送关闭命令，回读为关闭时恢复描边按钮。不能仅修改按钮内部状态，否则外部传入的旧 `value` 会覆盖本地状态，导致连续点击始终发送开启命令。
   - 刷新前检查页面仍挂载且设备在线；命令失败沿用现有错误提示，并回读实际状态，不直接假定开关成功。复用现有中英文文案及明暗主题配色，不新增轮询或修改投屏链路。
   - 真机回归：关闭状态点击后确认手机显示边界、按钮高亮；再次点击确认边界消失、按钮恢复描边；设备原本已开启时进入控制 Tab 应直接高亮。断连或命令失败时不应显示虚假的成功状态。本次仅做静态检查，未运行应用或完成真机验证。

---

## 3. 应用 (Apps Tab)

### 功能说明
管理 Android 设备上的所有已安装程序（包含用户应用与系统预装应用）。提供实时按拼音/首字母检索的列表及网格视图；支持提取应用高分辨率图标并进行渐进式增量渲染；提供一键启动、强行停止、清除应用数据、卸载软件以及检查与授予/撤销具体运行时敏感权限等功能。

Android、HarmonyOS 和 iOS 的应用列表与进程列表沿用同一边距：表格和右侧字母索引占满内容区，滚动视口底边贴合状态栏。Android 和 HarmonyOS 的应用网格同样贴边，工具栏两侧保留 16 个逻辑像素。

应用页安装入口按设备平台区分：Android 显示“安装 APK”，只选择 `.apk` 并调用 ADB 安装；HarmonyOS 显示“安装 HAP”，只选择 `.hap` 并调用 `HdcService.installApp`。安装成功后复用当前应用列表刷新流程。

HarmonyOS 列表先显示 `bm dump -a -l` 的基础名称，再以有限并发逐包调用 `bm dump -n` 补齐版本、目标 API 和安装时间；`du -sk` 仅读取安装目录占用，权限拒绝时显示“无权限”，不得把它伪装成包含应用数据与缓存的总占用。鸿蒙列表隐藏最低 SDK 列，单应用操作移入右键菜单，批量管理栏常驻且无选中应用时禁用批量动作；Android 列表交互保持原样。

鸿蒙应用右键菜单的“清除缓存”使用 `hdc shell bm clean -c -n <bundleName>`，仅清理缓存；“清除数据”继续使用 `bm clean -d`。执行前确认目标包名，通过格式校验防止 shell 参数注入，同一应用的缓存清理任务未完成时不重复执行。HDC 退出码为 0 但 `bm` 输出业务错误时也应按失败反馈。

### 底层原理与命令
1. **应用列表获取**：
   - 第三方应用列表：`adb shell pm list packages -f -3`
   - 系统预装应用：`adb shell pm list packages -f -s`
   - 返回的数据格式包含 APK 物理路径与包名，如 `package:/data/app/.../base.apk=com.example.app`。
   - **DEBUG 标识与筛选**：完整刷新或单应用刷新通过 `dumpsys package` 的 `DEBUGGABLE` 标志写入 `AdbPackage.debuggable`，表格、网格、详情页与 DEBUG 筛选统一读取此字段。`copyWith` 在补充名称、图标、签名或恢复展示缓存时必须保留该值，仅显式传入 `debuggable` 时覆盖，避免回落到构造默认值 `false`。
   - **旧缓存恢复与回归**：历史版本可能已将错误的 `false` 写入缓存；修复后点击“刷新全部应用图标”重新读取设备状态，或单击某个应用刷新该包。验证 DEBUG 包在图标加载完成、切换列表/网格、进入详情和重新进入 Tab 后仍保留标识与筛选结果，Release 包不显示标识。`test/app_management_service_test.dart` 覆盖设备状态覆盖旧缓存、展示信息合并及缓存回写读取链路；本修复不新增 ADB 调用、Provider 或 UI 样式。
2. **图标按需加载（性能优化）**：
   - **首屏秒开**：通过 `listPackages` 优先加载基础包名列表。
   - **默认不批量刷新图标**：切换到 Apps Tab 时只展示缓存或基础列表，避免进入页面就触发全设备 APK 图标提取。
   - **手动全量刷新**：点击“刷新全部应用图标”后，后台建立独立流任务 `enrichPackagesWithIconsProgressive`，通过 `pm path <package>` 定位 APK，并利用 Host 端工具读取 APK 的 Manifest 资源文件，提取图标字节流，分批 yield 刷新 UI。
   - **单应用详情刷新**：单击某个应用时只更新选中态，并调用 `getSinglePackageInfo` 刷新该包的详情、图标、签名与安装时间后回写列表缓存；双击才通过 `selectedAppPackageProvider` 进入应用详情页。
   - **详情页系统版本**：`dumpsys package` 的 `minSdk`、`targetSdk`、`maxSdk` 是 API level，不是 Android 主版本号。详情页经 `AndroidVersionHelper.formatApiLevel` 转成 `Android <版本> (API <级别>)`，例如 API 21 显示 Android 5.0、API 29 显示 Android 10；未知级别只保留 API 数字。`targetSdk` 标为“目标系统版本”，仅当 `maxSdk` 存在时展示“最大支持系统版本”。
   - **应用版本缺失**：部分调试 APK 未设置 `versionName`，设备 `dumpsys package` 会输出字面量 `versionName=null`，`versionCode` 也可能为默认值 `0`。解析时将前者还原为空值，列表/网格/详情页优先显示有效版本名，其次显示非零 `versionCode`，都不存在时显示 `-`；旧缓存读取同样归一化，避免显示字符串 `null`。
3. **生命周期与数据管理**：
   - **启动**：调用 `adb shell monkey -p <package> 1`（利用 monkey 启动默认 Activity）或 `am start -n <package>/<activity>`。
   - **停止**：`adb shell am force-stop <package>` 结束进程。
   - **清空数据**：`adb shell pm clear <package>` 重置应用状态（清空沙盒存储与数据库）。
   - **卸载**：`adb shell pm uninstall <package>`。
   - **备份/恢复应用数据**：由 `AppDataBackupService` 根据 Android API 级别和权限能力选择策略。
     - Android 11 及以下（API <= 30）：优先使用 legacy `adb backup -f <local.ab> -noapk <package>` 与 `adb restore <local.ab>`，需要用户在手机端确认，且应用 `allowBackup=false` 时可能得到空备份。
     - Android 12+（API >= 31）：legacy `adb backup` 已弱化/移除，优先使用 `adb exec-out run-as <package> tar -C /data/data/<package> -cf - .` 备份 debuggable 应用，恢复时使用 `adb exec-in run-as <package> tar -C /data/data/<package> -xf -`。
     - 非 debuggable 应用或正式包：通常需要 Root，Root fallback 会通过 `su -c tar` 在 `/data/local/tmp` 中中转 tar 包，并在恢复后执行 `chown` 与 `restorecon` 修复数据目录属主和 SELinux context。
4. **权限查看与动态配置**：
   - 查询权限：使用 `adb shell dumpsys package <package>` 输出应用的权限列表，解析 `requested permissions` 以及 `install permissions` / `runtime permissions`。
   - 动态赋权：`adb shell pm grant <package> <permission>`
   - 撤销权限：`adb shell pm revoke <package> <permission>`
5. **本地持久化缓存与秒开设计**：
   - **全量加载持久化**：手动全量刷新完成时，将包含图标本地路径、展示名、签名等已 enrichment 完整的应用列表序列化为 JSON 字符串并存入 `SharedPreferences` 本地。
   - **二次秒开**：当重新打开此设备或进入 Tab 时，若本地缓存存在且非空，直接读取并显示缓存数据，不自动重新批量刷新图标。
   - **主动清退与回写**：在手动刷新全部应用图标、拖拽 APK 执行安装、卸载应用或冻结/解冻应用时，主动清除本地的 SharedPreferences 缓存，再按当前操作重新读取元数据并回写缓存。

---

## 4. 文件 (Files Tab)

### 功能说明
设备沙盒与外部存储的文件浏览器，支持以表格和网格视图呈现，并按目录、链接、图片、视频、音频、文档、压缩包、Android 安装包、源码等类型显示差异化 icon。提供基础的目录跳转历史记录（前进、后退、返回上级目录、手动编辑绝对路径）、显示隐藏文件开关、目录与文件的增删查改。左侧快捷栏可直接访问 Internal Storage、DCIM、Download、Pictures、Music、Movies、Documents 等 Android 公共目录，也支持把当前目录保存为设备级常用文件夹；窄窗口会自动收缩为图标模式。支持设备间的双向文件传输：提供下载（Pull）到本地、上传（Push）到设备；并深度集成桌面拖拽功能（Drag & Drop）。

HarmonyOS 文件页默认进入 `/data/local/tmp/`，工具栏只保留可点击、可编辑的面包屑路径，不再重复显示固定路径 Chip。

文件页在窄窗口下将工具栏拆成导航/路径与筛选/操作两行；列表模式的表头和文件行共用横向滚动区域，最小内容宽度为 820px，避免固定列宽导致 `RenderFlex` 黄色溢出警告。网格模式继续使用窗口实际宽度。

### 底层原理与命令
1. **文件目录列表解析**：
   - 运行 `adb shell ls -la <path>`。
   - 对输出的 Unix 风格权限列表进行细致的正规表达式拆分，准确解析出：文件类型（`d` 目录 / `-` 普通文件 / `l` 链接文件）、大小、修改时间、文件名。
2. **文件管理命令**：
   - 创建文件夹：`adb shell mkdir -p <path>`
   - 删除目录或文件：`adb shell rm -rf <path>`
   - 拉取文件：`adb pull <remotePath> <localPath>`
   - 推送文件：`adb push <localPath> <remotePath>`
3. **桌面拖拽行为分类器（desktop_drop）**：
   - **APK 软件安装**：当拖入的文件以后缀 `.apk` 结尾时，系统判定为应用安装行为，后台异步执行 `adb install -r <apkPath>`。
   - **常规文件推送**：对于其他格式文件，判定为推送文件行为，执行 `adb push <filePath> <currentRemoteDirectory>`。
   - **状态反馈**：通过 `transferListProvider` 记录文件传输状态，提供全局浮动 loading 和 localized 成功/失败通知。
4. **公共目录快捷入口**：
   - Internal Storage 使用 `/storage/emulated/0`，其他入口分别映射到其下的 `DCIM`、`Download`、`Pictures`、`Music`、`Movies`、`Documents` 标准目录。
   - 点击快捷入口统一调用 `fileNavigationProvider.navigateTo()`，因此会复用现有前进、后退、面包屑和目录缓存链路，不创建额外 ADB 命令入口。
   - 自定义常用文件夹按当前 `deviceId` 保存到 SharedPreferences 的 `files.favoriteFolders.v1`，每台设备最多 20 个；添加、删除只维护本地快捷入口，不改动 Android 设备目录。
5. **文件类型 icon**：
   - 先按 `RemoteFileType` 区分目录和链接，普通文件再按小写扩展名映射图片、视频、音频、PDF、Office 文档、压缩包、APK/AAB 与源码等类别，未知扩展名回退为通用文件 icon。
   - icon 颜色优先使用 Flutter `ColorScheme` 语义色，兼容 Light/Dark mode；类型识别只参与 UI 展示，不改变文件操作和 ADB 命令。
6. **Desktop 选择与打开交互**：
   - 表格和网格视图都遵循“单击选择、双击打开”：单击只写入 `fileSelectionProvider` 并显示选中高亮，不触发 ADB 请求；双击目录才调用 `fileNavigationProvider.navigateTo()` 进入子目录，双击可预览文件时进入通用预览链路。
   - 选中记录同时包含 `deviceId` 和完整远程路径，避免不同设备或同名目录之间错误复用高亮状态。
7. **通用文件预览**：
   - 双击或选中文件后按 Space 时，`FilePreviewController` 使用参数数组启动 `adb -s <deviceId> pull <remotePath> <tempPath>`，拉取完成后通过 `HostPlatformService.openFile()` 交给 macOS、Windows 或 Linux 的系统默认应用打开；不使用 MTP，也不在 Flutter 内存中加载大文件内容。
   - Loading 遮罩支持按钮或 Esc 取消，取消时直接终止当前 ADB 子进程并删除残缺文件；单次拉取最多等待 5 分钟，Provider 销毁时也会回收进程。
   - 预览缓存位于 `${Directory.systemTemp}/AnyDeck/previews`，缓存键组合 `deviceId + remotePath + size + modifiedDate`，本地文件名附带散列前缀，避免跨设备、同名路径和远端文件更新后的错误复用；内存 LRU 最多保留 20 个文件，设置页现有缓存清理会覆盖该目录。
   - 本地缓存文件名会替换 Windows/macOS 不兼容字符；Windows 打开文件直接向 `explorer` 传递参数，不经过 `cmd /c`，避免远程文件名中的 shell 字符被解释执行。
8. **鸿蒙文件导出到手机文件管理**：
   - 鸿蒙文件页的文件和文件夹悬停操作提供“导出到手机文件管理”，目标为当前用户的 `Download` 目录；Android 文件页不展示此入口。
   - HarmonyOS 安全策略会拒绝 `shell cp` 从 `/data/local/tmp` 直接复制到用户文件目录。导出流程必须先通过 `hdc file recv` 拉取到桌面端独立临时目录，再通过 `hdc file send` 写回 `/storage/media/<userId>/local/files/Docs/Download/`，依靠 HDC 生成正确的 `file_manager` 属主和权限。
   - `<userId>` 优先从设备 `mount` 输出解析，解析失败时兼容主用户路径 `100`。文件与目录共用同一串行流程，单次最长等待 30 分钟；无论成功或失败都在 `finally` 中删除桌面端中转目录。
   - 该能力会占用一次远端文件大小的桌面临时空间，并产生设备→桌面→设备的双倍 USB 传输量；导出大目录时必须保留全局传输状态，禁止重复点击。

---

## 5. 日志 (Logcat Tab)

### 功能说明
实时的 Android 系统日志（Logcat）流监视器。提供日志级别的多色渲染；支持根据日志级别（V/D/I/W/E/F）、特定 Tag、包名（PID）以及任意关键词进行实时正则表达式检索过滤；支持暂停/继续（防进程泄漏）、快速清空日志缓存区以及导出当前日志文件。

紧凑视图的时间列使用 `ColorScheme.onSurfaceVariant`，随 Light/Dark Theme 切换；日志级别颜色仍按 Level 独立渲染。

### 底层原理与命令
1. **实时数据流订阅**：
   - 后台通过 `Process.start` 启动 `adb -s <deviceId> logcat -v threadtime`，返回标准输出流。
   - 监听 stdout，使用 `utf8.decoder` 转换为文本行，并按 `threadtime` 格式进行文本结构化拆分（解析出时间戳、PID、TID、LogLevel、Tag 以及日志主体内容）。
2. **内存保护与溢出规避**：
   - 为防止日志无限输出导致宿主机内存耗尽，在 Riverpod Controller (`LogcatController`) 中对缓存的日志列表长度设置了 1000 行的阈值限制，超出后自动从头部 pop 掉旧日志。
3. **无缝暂停与释放**：
   - **暂停**：UI 暂停消费 Stream，停止向前端追加列表元素，但保持底层进程继续读取，或在断开时主动终止进程，以确保良好的性能体验。
   - **释放**：利用 Widget 的生命周期或 Riverpod Provider `onDispose` 回调，强制执行 `process.kill()`。如果无响应，则使用 `ProcessSignal.sigkill` 强杀，严防 adb 进程后台残留引起系统发热。

---

## 6. 终端 (Terminal Tab)

### 功能说明
提供按行显示的交互式 adb shell 控制台，通过 PTY 展示设备真实提示符与命令回显，过滤基础 ANSI 控制序列；支持用户收藏常用命令以一键自动填入。它不是完整的全屏终端模拟器。

### 底层原理与命令
1. **进程交互通道**：
   - 启动命令：`Process.start('adb', ['-s', deviceId, 'shell', '-tt'])`，新建与重连均强制申请 PTY。
   - 管道互通：将 Flutter UI 终端视图的键盘捕获输入转换后，直接通过 `process.stdin.write` 写入进程；同时异步把 `process.stdout` 与 `process.stderr` 的流数据回显到 UI 终端面板。
2. **数据流控制**：
   - 监听进程的 `exitCode`，在进程退出时关闭终端会话并提示用户。
   - 常用命令记录（Favorite Commands）：保存在 SharedPreferences 中，支持管理和快捷输入。
   - 不再本地拼接 `$` 或重复追加命令；root 提示符、当前目录均采用设备回显。PTY 换行按流归一化，机制与回归边界见 [终端 PTY 与 root 提示符](adb-terminal-pty.md)。

---

## 7. 进程 (Processes Tab)

### 功能说明
系统级运行进程管理器，支持通过列表和搜索框定位消耗资源的进程。展示字段包含：PID、USER、CPU使用率、内存占用（RES/RSS 实际物理内存）、已执行时间以及进程名称/参数，支持按任意列名进行排序；右键进程行会选中目标并弹出“复制进程名”“停止该进程”菜单，顶部不再提供容易误触的叉号入口。

Android、HarmonyOS 和 iOS 进程表均铺满设备内容区，列表底部紧贴状态栏，表头和数据行共用列边界。工具栏两侧各留 16 个逻辑像素。表格按扣除侧栏后的可用宽度布局，低于最小列宽总和时才横向滚动（Android/HarmonyOS 为 820，iOS 为 1080）。

### 底层原理与命令
1. **单次非阻塞快照获取**：
   - 使用 `adb shell top -b -n 1`（`-b` batch mode 批处理模式，`-n 1` 执行一次后退出）。
   - HarmonyOS 使用 `hdc shell top -b -n 1` 同时读取 `%CPU`、`RES` 与 CPU 时间；设备不支持 `top` 或表格不可解析时回退 `hdc shell ps -ef`，此时 CPU 与内存保持未知。
   - 规避使用持续输出的 `top` 导致频繁解析阻塞 UI 线程。
2. **文本表格解析器**：
   - 根据返回的首行属性表头（PID、USER、RES/RSS、CPU、TIME、ARGS 等）所在的索引位置，动态定位数据列，避免在不同 ROM（其 top 格式可能有微小偏差）上发生错位。
   - 剔除 PID 非纯数字的噪音数据。
3. **应用名称与图标复用**：
   - 进程名先按第一个 `:` 提取主 package，例如 `com.tencent.mm:push` 归属 `com.tencent.mm`；展示时使用“应用名:子进程后缀”，第二行保留原始进程名。
   - 进程表与应用 Tab 共用 `PackageMetadataResolver`，优先读取当前设备元数据，缺失时复用全局内存、历史 `SharedPreferences` 和本地图标缓存；缓存异步预热完成后通过 `packageMetadataRevisionProvider` 刷新可见行。
   - 真实图标缺失或解码失败时，进程列表按设备平台选择 `android_default_app_icon` 或 `harmony_default_app_icon`。
   - 不为 3 秒进程轮询新增图标提取或 ADB package 查询，未命中应用元数据的 native/system 进程继续显示原始进程名和平台默认图标。
4. **右键进程操作**：
   - 在进程行的 `onSecondaryTapDown` 中使用全局指针坐标打开 context menu，并将右键目标作为后续确认与执行的唯一对象，避免自动刷新或旧选中态导致停止错误 PID。
   - “复制进程名”通过 `Clipboard.setData` 写入 `AdbProcess.name` 原始值，并复用 Dashboard 全局轻提示反馈复制结果。
   - 对符合包名格式的应用进程，优先执行 `adb shell am force-stop <package>`；命令失败或目标不是应用包时，回退到 `adb shell kill -9 <pid>`。

---

## 8. 网页调试 (Webpages Tab)

### 功能说明
面向混合开发（Hybrid）与移动端网页的调试分析工具。可自动扫描设备上所有的 debuggable WebView 或 Chrome 浏览器网页标签；在列表中显示其标题、原始链接、宿主包名与 PID，并判定连接状态；提供一键在宿主机 Chrome 浏览器中调起 Chrome DevTools 原生调试器、或在普通浏览器中直接打开 URL。

### 底层原理与命令
1. **调试套接字自动侦测**：
   - Android WebView 调试暴露的是 Linux Unix Sockets。运行 `adb shell cat /proc/net/unix`，寻找路径中以 `@` 开头并包含 `devtools_remote` 的套接字（如 `@webview_devtools_remote_1234`，其中 1234 为进程 PID）。
   - 解析 PID 并读取 `/proc/<pid>/cmdline` 获取对应应用的包名（如 `com.android.chrome` 或自定义 App）。
   - 默认采用 AYA Mode：只展示 `webview_devtools_remote_` socket 且 `type == page` 的网页目标，避免 Stetho/app target 干扰普通 H5 调试；用户开启“显示全部目标”后才展示全部 DevTools target。
2. **动态 TCP 端口映射代理**：
   - 检索本机可用端口（`ServerSocket.bind(..., 0)` 获取动态端口）。
   - 执行 `adb forward tcp:<localPort> localabstract:<socketName>` 将本地端口转发至手机套接字。
3. **调试协议请求获取**：
   - 发送 HttpClient GET 请求至 `http://127.0.0.1:<localPort>/json/list`（对极老版本 fallback 至 `/json`）。
   - 得到网页列表的 JSON 数组，包含：`title`、`url`、`webSocketDebuggerUrl`、`id` 等。
   - AYA 的实现直接请求 `/json`，因此本项目必须在 `/json/list` 返回非 200、非 JSON 数组或读取异常时继续 fallback 到 `/json`，否则部分手机 WebView/Chrome 目标会被误判为空。
   - “类型”列与 AYA 保持一致，始终显示 `/json` 返回的原始 `type`（通常为 `page`）；`attached` 仅作为连接状态元数据，不替换类型内容。
4. **远程调试器启动机制**：
   - 拼接 DevTools URL：
     - 优先使用设备返回的 `devtoolsFrontendUrl`，并把其中的 WebSocket endpoint 重写为本机 ADB forward 地址。
     - 设备未返回 frontend URL 时，使用 `https://chrome-devtools-frontend.appspot.com/serve_rev/.../inspector.html?ws=127.0.0.1:<localPort>/devtools/page/<id>` 兜底。
   - 跨平台调起浏览器进程：
     - macOS：`open -a "Google Chrome" <devtoolsUrl>`
     - Windows：`cmd /c start chrome <devtoolsUrl>`
     - Linux：`google-chrome <devtoolsUrl>`
   - DevTools 前端必须明确交给 Chrome 启动；仅“打开原网页”动作使用系统默认浏览器。网页 Tab 不再提供本地调试器开关，调试按钮 tooltip 会提示浏览器需要能够访问 Google，否则在线 DevTools 前端可能无法加载。
5. **垃圾端口自动回收**：
   - 当设备断开连接或用户切出该 Tab 时，自动遍历 `_forwardedPorts` 缓存，执行 `adb forward --remove tcp:<localPort>` 清理转发规则，释放网络端口资源。

---

## 9. 布局分析 (Layout Tab)

### 功能说明
Android 的可视化 UI 检查器（类似于 Android Studio Layout Inspector）。支持一键同步捕获设备当前界面的红框控件树与屏幕截图；可以在交互式画布上旋转和无极缩放截图；支持“点击屏幕元素”或“点击左侧树节点”双向选中控件；展示完整的 UI 树结构及节点的 class、resource-id、package、text、bounds 等属性；支持 px / dp 单位切换，并能保存当前的 layout 结构和图片到本地。

### 底层原理与命令
1. **UI 控件树提取与解析**：
   - 执行 `adb shell uiautomator dump /data/local/tmp/uidump.xml` 将 UI 层次树以 XML 格式存储到手机临时目录。
   - 执行 `adb shell cat /data/local/tmp/uidump.xml` 读取此 XML 内容，在 Flutter 中通过 XML 解析器构建 `LayoutNode` 对象树。
   - HarmonyOS 执行 `hdc shell uitest dumpLayout -p <temp.json>`，读取 JSON 后将 `type/id/bundleName/description/bounds` 映射为共享 `LayoutNode` 字段；临时文件在读取后删除，导出时转换为 XML 以复用现有工具链。
2. **原始屏幕截图截取**：
   - 异步并发执行 `adb exec-out screencap -p` 实时流输出 PNG 字节。由于使用 `exec-out` 直接走标准输出获取二进制，比先 `screencap` 再 `pull` 速度快 3 倍以上。
3. **坐标映射碰撞检测（交互核心）**：
   - **Bounds 解析**：解析 XML 中节点的 `bounds="[x1,y1][x2,y2]"` 属性。
   - **多维度坐标转换**：在 Flutter 自定义 Canvas 绘制时，根据设备的物理分辨率（从截图尺寸获取）、当前 UI 容器宽度、无极缩放变换矩阵（`TransformationController`）、旋转角度（0/90/180/270度）以及设备逻辑密度（计算 DP），计算节点在当前屏幕上的真实点击响应矩形区域，从而支持精确的鼠标 Hover 高亮与点击碰撞选中。

---

## 10. 性能监控 (Performance Tab)

### 功能说明
实时监控设备和运行应用的性能状态。提供美观的折线图以展现：整体与单核 CPU 使用率、RAM 物理内存使用占比及已用 MB、前台活动应用的实时渲染帧率（FPS）、以及设备的电池电量、温度与充电状态、开机时间。

### 底层原理与命令
1. **聚合指令秒级轮询（极致优化）**：
   - 为了彻底规避高频创建 ADB 命令行进程（每秒 6-7 次 adb 启动会吞噬宿主机大量 CPU 导致界面卡顿），将所有指标的 Shell 命令合并为单条长文本发送，通过 `echo "---"` 进行结果分割：
     ```bash
     cat /proc/uptime; echo "---"; dumpsys battery; echo "---"; cat /proc/meminfo; echo "---"; dumpsys window | grep mCurrentFocus; echo "---"; cat /proc/stat | grep "^cpu"; echo "---"; ...
     ```
   - 仅通过一次 ADB 交互即能读取到所有基础及高级性能指标。
2. **FPS 计算公式**：
   - 提取前台焦点 App 的包名：
     - 通过 `dumpsys window | grep mCurrentFocus` 获取到 `mCurrentFocus=Window{... u0 com.android.settings/com.android.settings.Settings}`，提取出包名。
   - 查询包名所关联的渲染帧数：
     - 运行 `dumpsys gfxinfo <packageName> | grep "Total frames rendered:"` 读取该 App 累积的渲染总帧数 $F_{total}$。
   - 计算 FPS：
     - 在两个连续的轮询周期（时间差为 $\Delta t$）中，计算渲染帧数的差值 $\Delta F = F_2 - F_1$。
     - $FPS = \frac{\Delta F}{\Delta t}$。若前台活动窗口无变化且无刷新，则帧率判定为 0。
3. **CPU 使用率算法 (Stat 累加值差值)**：
   - 读取 `/proc/stat` 获取系统的 cpu 总计时以及各核（cpu0, cpu1...）的时间片计数器。
   - 时间片总和 $Total = user + nice + system + idle + iowait + irq + softirq$。
   - 空闲时间 $Idle = idle + iowait$。
   - 在相邻的时间 $t_1, t_2$ 刻，计算差值：$\Delta Total = Total_2 - Total_1$，$\Delta Idle = Idle_2 - Idle_1$。
   - $Usage\% = (1 - \frac{\Delta Idle}{\Delta Total}) \times 100\%$。
4. **内存与核心频率**：
   - 内存：解析 `/proc/meminfo` 的 `MemTotal` (总内存) 与 `MemAvailable` / `MemFree` / `Cached` 等，计算得出已用物理内存。
   - 频率：读取 `/sys/devices/system/cpu/cpu*/cpufreq/scaling_cur_freq` 以获得核心当前工作频率。

---

## 11. 网络 (Network Tab)

### 功能说明
管理设备 HTTP 代理与正向、反向端口转发规则。允许查看、设置、清除当前 Android 设备的系统级 HTTP proxy；正向规则支持手动添加、查看、删除，反向规则另支持保存预设，并在目标设备连入网络或被选中时自动应用。标题旁的 `?` 说明方向与用途；正向实现细节见 [Android/HarmonyOS 正向端口转发](./adb-forward-port-mapping.md)。

### 底层原理与命令
1. **设备 HTTP 代理（Global Settings）**：
   - SDK 读取：`adb -s <deviceId> shell getprop ro.build.version.sdk`。用于确认设备系统版本，后续命令仍优先走跨版本更稳定的 `settings global`。
   - 当前代理读取：`adb -s <deviceId> shell settings get global http_proxy`。返回空值、`null` 或 `:0` 时视为未设置代理。
   - 代理设置：`adb -s <deviceId> shell settings put global http_proxy <host>:<port>`。
   - 代理清除：`adb -s <deviceId> shell settings put global http_proxy :0`。
   - 兼容补写：设置代理时同步维护 `global_http_proxy_host`、`global_http_proxy_port`、`global_http_proxy_exclusion_list`，用于覆盖部分旧系统或厂商 ROM 对 legacy key 的读取差异。
   - 默认输入：代理地址优先读取 SharedPreferences 中的 `network.device_proxy.host`；没有持久化记录时，使用宿主机当前非回环私有 IPv4。端口优先读取 `network.device_proxy.port`，缺省为 `8888`。
   - 持久化策略：仅在代理成功应用到设备后保存 host/port，作为所有设备共享的下次默认值，不按 deviceId 区分。
   - 能力边界：仅支持设备级 HTTP proxy，不支持账号密码、SOCKS、PAC 或单应用代理；极旧 ROM 或厂商拦截 `settings` 写入时，保留 ADB 原始错误给 UI 展示，不做 Root/sqlite 强制修改。
2. **反向端口映射（ADB Reverse）**：
   - 命令执行：`adb -s <deviceId> reverse tcp:<devicePort> tcp:<localPort>`。将手机端对 `<devicePort>` 的网络请求通过 USB 传输线反向代理转发至宿主机的 `<localPort>` 端口上。
   - 适用场景：适用于手机端混合 App / 调试网页访问电脑本地开发服务器（如前端 localhost:3000、React Native 8081 端口）。
3. **反向端口管理**：
   - 列表获取：`adb -s <deviceId> reverse --list`
   - 解析格式：如 `127.0.0.1 tcp:8081 tcp:8081` 拆分为本地端口与设备端口。
   - 移除规则：`adb -s <deviceId> reverse --remove tcp:<devicePort>`。
4. **自动应用逻辑**：
   - 监听 `selectedDeviceProvider` 设备状态流。
   - 当设备检测为 online 时，自动读取保存在 SharedPreferences 中的 `PortForwardPreset`，对于标记为 `autoApply = true` 的预设，循环在后台调用 `adb reverse`。

---

## 12. 设置 (Settings Tab)

### 功能说明
管理全局应用配置和偏好设置。包含常规设置（中英文语言切换、外观主题跟随系统/浅色/深色切换、截图及录屏默认保存路径配置、缓存清理）、投屏选项设置（窗口置顶显示、音频转发开启/关闭、传输码率与最大分辨率控制），以及「关于」分类（软件版本信息与在线检查更新、开发者选项、意见反馈）。

### 底层原理与机制
1. **全局偏好设置持久化 (AppSettings)**：
   - 数据实体由 `AppSettings` 类承载，控制状态使用 Riverpod Notifier `AppSettingsController` 进行统一管理。
   - 所有用户偏好选项（如主题模式、分辨率限制、是否音频转发等）皆通过 `SharedPreferences` 持久化存储在宿主机本地。
   - 在多窗口或子进程场景中，使用 `WindowMethodChannel` 跨引擎通知广播机制（如 `update_language`、`update_save_path`）实现全窗口的全局状态乐观更新。
2. **应用临时缓存清理机制**：
   - 临时图标缓存及预览文件通过 `CacheCleanupService` 进行深度清理。
   - 设置页“打开缓存”与“清空缓存”共用 `CacheCleanupService.cacheFolders()` 作为路径 source-of-truth；只存在一个目录时直接调用 `HostPlatformService.openDirectory()`，存在多个目录时按缓存用途与完整路径弹窗选择，不存在目录时仅提示且不创建空目录。
   - 统计缓存大小与文件数量，并通过 `replaceAll` 动态刷新 localized 文案提示清理成果。
3. **版本信息与交互式更新机制 (Update Dialog)**：
   - **当前版本渲染**：在界面“关于与支持”卡片下方追加版本 Tile 呈现静态常量版本（当前为 `v1.0.0`）。
   - **交互式更新检测器 (`_UpdateCheckDialog`)**：
     - **状态流转换**：`Checking`（动画旋转器） $\rightarrow$ `HasUpdate`（显示 v1.0.1 升级日志） $\rightarrow$ `Downloading`（展示进度百分比、动态速率及下载大小） $\rightarrow$ `Installing`（加载安装） $\rightarrow$ `Success`（更新成功）。
     - **动画支持**：旋转动画采用 `RotationTransition` 及 `AnimationController` 实现，以 2 秒为周期无限循环旋转；下载进度利用 `Timer.periodic` 步进更新。
      - **双语多态设计**：包含独立的中文与英文文案对照（如 `updateSuccessDesc` 与 `downloadComplete`），消除硬编码，在语言切换时自动更新相应状态文案。

---

## 附录 A. 鸿蒙 Tab 适配（Harmony Tab Adaptation）

### 适配范围
纯血 HarmonyOS NEXT 设备（`DiscoveredDevice.isHarmony == true`）通过 hdc 通道对齐安卓 tab 能力，已开放：主页(0)、控制(1)、应用(2)、文件(3)、日志(4)、终端(5)、进程(6)、网页调试(7)、截图(9)、设置(12)、帮助中心(13)、AI MCP(14)。不支持且已隐藏：HTTP 代理（无 hdc 对应命令）、单 App 投屏（鸿蒙无虚拟副屏 + `aa start --display` 公开机制）。

### 复用模式
采用"独立鸿蒙 tab 文件 + 复用安卓公共 UI 组件"的物理隔离策略：
- **UI 层**：每个鸿蒙 tab 是 thin wrapper（`HarmonyAppsTab`/`HarmonyLogcatTab`/`HarmonyTerminalTab`/`HarmonyProcessesTab`/`HarmonyWebpagesTab`），直接复用安卓同名 Tab 的完整 widget，不重复 UI 代码。
- **底层分流**：service/provider 方法增加 `isHarmony` 命名参数，按平台走 hdc 命令；`isHarmony` 由 `deviceRegistryProvider` 在 provider 层解析，或由 `widget.device.isHarmony` 在 UI 层传入。
- **rail/workspace/dashboard_screen**：`isToolEnabled` 与 tab 重定向白名单按鸿蒙能力集合收口；workspace 鸿蒙分支 switch case 指向 Harmony*Tab。

### 命令映射
| 功能 | 安卓命令 | 鸿蒙命令 |
|---|---|---|
| 应用列表 | `pm list packages -f -U` | `bm dump -a` / `bm dump -a -s`（系统应用） |
| 应用详情 | `dumpsys package <pkg>` | `bm dump -n <bundle>`（解析 bundleName/appName） |
| 启动应用 | `monkey -p <pkg> 1` | `aa start -b <bundle> -a EntryAbility` |
| 强停应用 | `am force-stop <pkg>` | `aa force-stop <bundle>` |
| 卸载应用 | `adb uninstall <pkg>` | `bm uninstall -n <bundle>` |
| 清除数据 | `pm clear <pkg>` | `bm clean -n <bundle> -d` |
| 冻结/解冻 | `pm disable-user` / `pm enable` | `bm disable -n` / `bm enable -n` |
| 日志 | `adb logcat -v threadtime` | `hdc hilog` |
| 进程列表 | `adb shell top -b -n 1` | `hdc shell top -b -n 1`，失败回退 `ps -ef` |
| 强停进程 | `am force-stop <pkg>` | `aa force-stop <bundle>` |
| 终端 | `adb shell -tt` | `hdc shell` |
| 终端命令执行 | 长驻 PTY，命令写入 stdin | 不支持 stdio TTY；每条命令独立执行 `hdc -t <device> shell <command>`，输出回写当前会话并按提交顺序排队 |
| 终端默认收藏 | `pm` / `dumpsys` / `screencap` / `getprop` / `logcat` / `ip` | `bm` / `hidumper` / `uitest` / `param` / `hilog` / `ifconfig`；用户自定义收藏跨平台保留，默认项删除状态按平台隔离 |
| Web socket 发现 | `adb shell cat /proc/net/unix`（匹配 `devtools_remote`） | `hdc shell cat /proc/net/unix`（匹配含 `devtools`，兼容 ArkWeb 命名） |
| Web 端口转发 | `adb forward tcp:<p> localabstract:<s>` | `hdc fport tcp:<p> localabstract:<s>` |
| 反向端口转发 | `adb reverse` | `hdc rport`（`rport ls` / `rport rm` / `rport tcp:<dev> tcp:<loc>`） |

### 关键文件
- 服务层：`lib/core/apps/app_management_service.dart`（isHarmony 分流 bm/aa）、`lib/core/web_debug/web_debug_service.dart`（isHarmony 分流 fport）、`lib/core/network/port_forward_command.dart`（adb reverse / hdc rport 收口适配层）、`lib/core/harmony/hdc_service_fport.dart`（`HdcServiceFport` extension 封装 fport/rport）
- 鸿蒙 tab wrapper：`lib/features/{apps,logcat,terminal,processes,webpages}/harmony_*.dart`
- 装配层：`lib/core/providers/app_providers.dart`（`appManagementServiceProvider`/`webDebugServiceProvider` 注入 hdc；`PackagesNotifier._isHarmony`）、`lib/core/providers/network_providers.dart`（`isHarmonyDevice` helper + `activePortForwardsProvider` 分流）
- 已知限制：鸿蒙应用列表的基础字段仍受 `bm dump -a -l` 输出限制；应用详情已改为独立 HarmonyOS 分析页，通过 `bm dump -n` 展示 Bundle、HAP、Ability、权限与 Metadata，失败时停留列表且禁止回退 ADB。基于 Android Companion 的使用统计入口在鸿蒙设备隐藏；APK 安装对鸿蒙不适用（需 HAP/HSP + `hdc install`）。
