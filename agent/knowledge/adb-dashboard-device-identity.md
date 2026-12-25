# Knowledge: adb-dashboard-device-identity (Dashboard 设备身份入口)

## 目标

Dashboard 左侧导航顶部统一承担 App/设备身份入口：未选择设备时展示 App logo、应用名称与“万能控制台”副文案；选择设备后展示对应品牌 logo、设备名称及 USB/Wi-Fi 连接方式。

## 返回设备管理（2026-11-20）

- 设备身份区上方固定显示返回按钮。宽侧栏显示箭头和「返回设备管理」，窄侧栏显示箭头并提供相同含义的 Tooltip。按钮位于窗口拖拽区外，单击即可导航。
- 按钮和原有的设备头像共用设备管理路由。设备离线时也能返回，回到设备列表后按钮随设备身份区一同收起。
- 计算可见工具数量时预留按钮空间。矮窗口优先保留返回入口，底部工具可滚动访问。
- 回归用例覆盖中英文、1200×900 和 700×400 窗口下从离线设备返回列表，以及工具折叠顺序和选中态。

## App 身份副文案（2026-11-09）

- 宽侧栏在 AnyDeck 下方增加“万能控制台”（English：Universal Console），通过 `appTagline` 本地化键提供文案。两行文字左对齐，作为整体与 Logo 垂直居中，保留原 38px 身份区高度。
- 副文案使用 11px、主题 `onSurfaceVariant` 次级颜色；单行超长省略。窄侧栏继续仅显示 Logo，选中设备后的身份内容与导航行为沿用原实现。
- `test/dashboard_global_navigation_test.dart` 覆盖中英文、Light/Dark 和宽窄侧栏，验证副文案位置及文案整体与 Logo 的中心坐标。与真实 Dashboard 导航测试一起运行，18 项通过；未启动桌面 App。

## 交互与数据边界

1. 左侧身份区的点击逻辑将 `selectedToolTabProvider` 切换为 `-1`，清空 `selectedDeviceProvider` 并返回设备管理页面；设备管理页面统一展示 App logo 与应用名称 AnyDeck，侧边栏展示同级的【设备管理】与【模拟器列表】Tab，收起特定手机下的 Tab。
2. 品牌 logo 使用 `deviceOverviewProvider(deviceId)` 和 `BrandLogoHelper`，依次按品牌、制造商和通用图标查找。连接方式取自匹配的 `RegisteredDevice`，名称沿用设备列表的别名、商品名、型号或 ID 的顺序。
3. 未授权或离线设备继续使用外框状态色，但品牌 logo 始终保持原始颜色与不透明度，避免 Apple、Huawei 等白底 JPEG 素材灰化后失真。设备名旁的音频转发红点与头像共用 `matchedDevice.isOnline`，仅 Android 设备在线、SDK ≥ 30 且“音频转发”设置开启时显示。
4. 设备工具页不再渲染独立的顶部 `_SelectedDeviceHeader`，也不提供右上角叉号清空设备；切换设备统一返回设备管理列表操作。
5. 窄侧栏只显示当前身份 logo，宽侧栏同时显示设备名称和连接方式，避免影响工具项的自适应折叠规则。
6. 宽窄切换时，设备品牌图标均为 36×36 逻辑像素，导航项、「更多功能」和底部工具的图标均为 24×24。窄侧栏在 50×50 的点击区域内居中显示设备图标，并按该区域高度计算可见工具数量。
7. 「更多功能」弹出菜单中的工具图标为 20×20 逻辑像素。两种侧栏的「更多功能」和底部四个按钮均高 44，底部相邻图标的中心间距为 52。计算工具折叠数量时为底部预留四行，出现「更多功能」时再预留 48。

## 影响边界

- 调整主窗口 Dashboard 身份展示及其概览字段，不改变 ADB 命令、设备选择、投屏进程或多窗口 MethodChannel。
- 明暗主题颜色从 `ThemeData.colorScheme` 获取；USB/Wi-Fi 为协议名，不新增 l10n 文案。

## 内容区 Material 绘制层级（2026-09-14）

- 应用详情组件列表的 `ListTile` 带长按复制操作。原 `_WechatStyleShell` 的玻璃背景 `Container` 位于列表与最近的 `Material` 之间，其 `DecoratedBox` 会遮挡列表底色和水波纹，触发 `ListTile background color or ink splashes may be invisible`。
- `lib/features/overview/dashboard_shell.dart` 在背景容器内、内容 `Column` 外统一增加 `Material(type: MaterialType.transparency)`，让各 Tab 的列表共用背景上方的绘制层，保留原有明暗主题背景色、左边框、模糊与内容间距。
- 此次只调整主窗口内容区绘制层级，无新增依赖、可见文案、Provider、ADB 命令或跨窗口通信，长按复制回调保持原样。
- 验证：`flutter analyze --no-pub lib/features/overview/dashboard_shell.dart` 与 `git diff --check` 通过；全仓 `flutter analyze --no-pub` 仍有 53 项无关现有诊断，主要错误来自 `test/apps_tab_filter_test.dart` 的旧构造参数与缺失测试桩，本次修改文件无诊断。
- 手动回归：在明暗主题下打开应用详情组件列表，滚动并长按复制名称，确认无上述断言、交互反馈可见且复制正常；切换其他列表 Tab，检查玻璃背景和左边框。本次未启动桌面项目，实际画面与交互待手动验证。

## 品牌与制造商兜底（2026-09-14）

- `DeviceInfoService` 复用已有整批 `getprop` 结果，分别读取 `ro.product.brand` / `ro.product.vendor.brand` 与 `ro.product.manufacturer` / `ro.product.vendor.manufacturer`，不增加 ADB 查询或后台进程。
- `DeviceOverview.manufacturer` 参与 `toJson`、`fromJson` 和 `copyWith`；旧缓存缺少字段时取 `-`，沿现有 Provider 的“缓存先展示、在线再查询”流程补齐，离线恢复保留两个原始字段。
- `BrandLogoHelper.getBrandLogoAsset(brand, manufacturer: manufacturer)` 集中处理展示回退，不用制造商覆盖原始品牌，也不新增 `Meitu → Xiaomi` 的全局别名。
- MI CC 9 Meitu Edition 已实测返回 `brand=Meitu`、`manufacturer=Xiaomi`：当前没有美图图标时使用小米 logo，概览品牌继续显示 `Meitu`。其他美图设备若制造商也为 `Meitu`，继续使用通用图标。
- 已识别品牌优先于制造商，例如 `Google / Samsung` 仍使用 Google 图标；图标归类不参与 SDK、ROM 或投屏能力判断。
- 本次修改涉及概览数据模型、采集、共享图标 helper 与侧栏调用，不新增依赖、Provider、MethodChannel、可见文案或主题样式。

### 验证与回归

- 定向测试：`flutter test test/brand_logo_helper_test.dart test/device_overview_test.dart`，10 项全部通过，覆盖品牌优先、制造商兜底、大小写/空值、旧缓存补齐、离线恢复、序列化与 `copyWith`。
- 静态检查：本次 6 个 Dart 文件定向 `flutter analyze` 通过；全仓 `flutter analyze` 有 53 项无关现有问题，包括 `apps_tab_filter_test.dart` 的旧构造参数及缺失测试桩，以及其他模块的 warning/info，本次修改文件无诊断。
- 手动回归：更新应用后选择美图版手机，等待概览刷新，检查侧栏小米 logo 与概览 `Meitu` 同时保留；切换 Tab、断线后恢复缓存，并检查普通 Xiaomi、Apple、HUAWEI 图标及明暗主题。
- 验证边界：ADB 属性已真机读取；桌面应用不启动，实际侧栏渲染与交互仍需手动回归。

## 模拟器列表同级入口（2026-09-29）

- 设备管理模式的左侧导航增加模拟器列表（`selectedToolTabProvider = -2`），与设备管理（`-1`）并列，无需连接或选中设备。选择任一管理入口均清空设备选择，并标记用户主动清空，避免设备自动选择覆盖当前页面。
- 主窗口 `IndexedStack` 增加模拟器页面，直接复用 `EmulatorListPanel(isStandalone: true)` 的完整列表布局；该参数仅选择布局，不创建窗口。仅进入 Tab 时挂载列表，离开后释放页面订阅，不在启动时额外扫描模拟器。
- 模拟器页面使用自身标题和操作栏，外壳不重复显示设备管理标题栏；设备管理右上角重复的模拟器按钮已移除，系统菜单的独立窗口入口保留。iOS、HarmonyOS 与离线设备工具回退仅作用于非负工具索引，不覆盖全局管理页面。
- 不新增依赖、Provider、文案或跨窗口协议，复用 `emulators` 中英文文案、已有明暗主题及启动、清除、删除、刷新等操作，不修改 ADB 或投屏实现。
- 手动回归：未连接设备时切换两个管理 Tab；启动模拟器后确认列表状态更新，返回设备管理选择设备；从设备身份入口返回后切换模拟器；检查窄窗口、明暗主题、中英文及独立窗口入口。桌面项目未启动，实际交互待验证。
- 自动验证：本次 4 个 Dart 文件定向 `flutter analyze --no-pub` 无新增诊断，仅有 `dashboard_screen.dart:54` 原有 unused import 警告；`git diff --check` 通过。既有 `widget_test.dart` 的 `shows AnyDeck shell in Chinese by default` 用例因找不到“设备标识”失败，已在修改前 HEAD 代码上复现相同断言，不属于本次改动引入的问题。

## 设备列表次行精简与 Logo 圆角（2026-10-06）

- `dashboard_devices_rows.dart` 的设备标识列首行继续使用 `device.displayName` 和标签；次行只展示 Wi-Fi IP 与网段提示，移除 `connectionMethodDisplay` 拼接的实际型号 / 序列号，无 IP 时隐藏次行。实际型号、序列号继续保存在模型中，可通过编辑设备信息查看。
- `DeviceStatusAvatar` 原先只有 `BoxDecoration.borderRadius`，并未裁剪子图片，小米 SVG 自带圆角，而 Apple / Huawei 位图的白底直角仍会外露。Logo 容器增加 `Clip.antiAlias`，统一按现有 16 logical pixels 圆角裁剪背景和图片；状态点继续位于外层 Stack，不被裁剪。
- 保留名称回退、品牌选择、资源原色、离线灰度 / 透明度、连接状态点与网段判断；不改动侧栏、编辑弹窗、设备数据、ADB / 投屏、多窗口协议，不新增文案或后台任务。
- 定向静态检查两个修改文件无新增诊断，仅存在原有 `avatarBorder` unused local variable；`git diff --check` 通过。
- 现有图片资源与网段提示测试共 12 项通过。品牌 helper 的 4 项测试失败：旧用例仍期望小米 PNG 及 Meitu 无匹配，而当前 helper 已返回 SVG 并匹配 Meitu；测试、helper 与资源常量均与 HEAD 一致，本次未修改这些既有差异。
- 手动回归：检查有 / 无自定义名、有 / 无 IP 的设备行；在明暗主题、在线 / 离线状态下检查 Xiaomi、Apple、Huawei Logo 圆角和右下角状态点，并确认编辑弹窗仍可查看型号 / 序列号。按约定未启动桌面项目，真实窗口视觉效果待验收。

## 设备列表与身份区共用 Logo（2026-10-24）

- 设备列表和选中设备后的左侧身份区统一使用 `DeviceStatusAvatar`，由 `RegisteredDevice`、`deviceOverviewProvider` 与 `BrandLogoHelper` 决定同一品牌资源及回退顺序；身份区不再单独解析 Logo 或绘制头像。
- Logo 裁剪圆角统一采用 `AppThemeSizes.radiusSmall`（4 logical pixels），避免 16px 裁剪使 Apple、Huawei 位图和 Xiaomi SVG 显得过圆。状态点保留在裁剪层外，列表默认展示状态 Tooltip；身份区关闭内部 Tooltip，保留外层包含连接方式的提示。
- 身份区尚未从注册表匹配到设备时，临时 `RegisteredDevice` 继续携带 iOS / HarmonyOS 平台标志，避免首帧 Logo 与列表不同。未新增资源、文案、Provider、ADB 命令或跨窗口协议。
- 自动验证：定向 `flutter analyze --no-pub` 仅报告 `dashboard_screen.dart` 既有 `liquid_glass_background.dart` 未使用 import；本次修改的 Widget 无诊断。`git diff --check` 通过。未运行桌面项目。
- 手动回归：在设备列表选中 Apple、Huawei、Xiaomi 及未知品牌设备，对比左侧身份区 Logo、圆角和状态点；覆盖宽 / 窄侧栏、在线 / 离线、Light / Dark，以及概览数据尚未到达的首帧。

## 2026-10-31 列表体验修复

设备列表新增在线数量、搜索、在线筛选和文字状态；名称优先使用别名或已缓存的商品名，型号/ID 保留在 Tooltip。详见 [AD-010](adb-product-review-fixes.md)。

## 设备列表统计与筛选栏样式（2026-11-01）

- 根据设备管理截图，调整 `DeviceListFilters`：总数、在线、离线/不可用分成独立标签，搜索和“仅在线”靠右；左右 28px、上下 12px 留白与一级标题保持对齐。状态同时提供文字与圆点，屏幕阅读器仍读取完整数量摘要。
- 宽窗口为搜索和筛选保留固定空间，左侧统计可换行；可用宽度低于 820px 时分两行，低于 360px 时搜索与按钮再分行。阈值随文字缩放增大，避免英文或放大字体挤压输入框。
- 搜索框显示短提示“搜索设备”，Tooltip 说明名称、型号、IP、序列号和备注范围。通过 `ValueListenableBuilder` 监听已有 controller，仅非空时展示清除按钮；清除仍触发原搜索回调。controller 的创建、释放和筛选状态仍由宿主持有。
- 所有颜色与圆角复用 `ColorScheme`、`AppThemeColors`、`AppThemeSizes`；在线标签与已选筛选使用主题容器色，搜索和筛选统一描边、圆角及高度。没有新增 Provider、后台扫描、ADB/HDC 命令、持久化或跨窗口协议。
- 验证：`device_list_filters_test.dart` 5 项与真实 Dashboard 的 `dashboard_shell_navigation_test.dart` 1 项通过；覆盖 zh/en、Light/Dark、920/720/360px、1.6 倍文字、输入清除、在线筛选及缩放后保留查询。定向静态检查无诊断，并导出实际 Widget 渲染图检查。未启动桌面 App；系统字体、鼠标 Hover 与真实窗口效果仍以运行包验收为准。

## 仅在线筛选图标（2026-11-06）

- “仅在线”使用简洁的三横线筛选图标，并关闭 `FilterChip` 自动绘制的选中勾号，避免勾号与自定义图标叠加。选中态图标跟随文字使用 `onPrimaryContainer`，未选中态使用 `onSurfaceVariant`。
- 筛选回调、文案、布局和搜索状态保持原有逻辑；`device_list_filters_test.dart` 5 项通过，选中态检查不再叠加勾号。定向 `flutter analyze --no-pub` 无诊断，并检查了 Light 模式的选中与未选中 Widget 渲染图。

## 设备操作列水波纹圆角（2026-11-16）

- 需求：设备行的共享、投屏、无线连接 / 断开和编辑按钮使用圆角矩形交互反馈，替换默认圆形水波纹。
- 实现：`dashboard_devices_rows.dart` 的 `_buildActionsCell` 使用局部 `IconButtonTheme`，复制继承的 `ButtonStyle` 并仅覆盖 `shape` 为 `RoundedRectangleBorder(borderRadius: AppThemeSizes.radiusSmall)`，统一为 4 logical pixels 圆角。嵌套的 `DeviceShareControls` 与 `AdbWirelessControls` 一并继承，避免分散配置；AirPlay 按钮沿用自身已有的圆角 `InkWell`。
- 边界：仅调整操作列交互形状，保留图标、颜色、尺寸、Tooltip、禁用状态和回调；不新增文案、依赖、Provider、后台命令或跨窗口协议，不涉及投屏数据流。
- 自动回归：`flutter --no-version-check test --no-pub test/device_list_action_buttons_test.dart test/device_list_context_menu_test.dart test/adb_wireless_controls_test.dart test/dashboard_header_bar_test.dart`，25 项通过。新增用例覆盖 Light/Dark、中英文、三平台、在线 / 离线与模拟器，检查实际 `InkResponse` 的圆角边界、水波纹启用、离线共享禁用及编辑弹窗。点击测试需等待设备行双击手势仲裁窗口结束。
- 静态检查：两个修改 / 新增 Dart 文件的定向 `dart analyze` 无 error / warning，仅有当前 SDK 对测试中 Flutter UI import 的两项弃用 info；全仓 `flutter analyze --no-pub` 仍有 5 项未改动文件的 warning 与 716 项 info，无 error。`git diff --check` 通过。
- 人工回归：在 Light/Dark/System 下悬停并点击设备行各操作，确认反馈限定在圆角矩形内，点击行为正常。按约定未启动桌面 App，真实窗口视觉待运行包验收。

## 设备操作按钮水波纹内边距（2026-11-16）

- 需求：圆角矩形水波纹与图标之间保留适量留白，避免反馈边界紧贴图标。
- 原因与实现：投屏、编辑和各平台连接 / 断开按钮原有 `padding: EdgeInsets.zero` 及空 `BoxConstraints`，导致水波纹仅包裹图标。移除这些局部配置，统一复用 `IconButton` 默认的 8px 内边距和最小尺寸，与共享按钮一致；原局部 `IconButtonTheme` 的 4px 圆角继续生效。
- 边界：图标尺寸、颜色、回调及禁用状态沿用原配置；不新增公共样式、文案、Provider、进程或跨窗口协议，AirPlay 自有按钮保持原有内边距。
- 验证：`flutter --no-version-check test --no-pub test/device_list_action_buttons_test.dart test/adb_wireless_controls_test.dart test/device_list_context_menu_test.dart test/device_share_widget_test.dart test/dashboard_header_bar_test.dart`，29 项通过。Light/Dark 用例比较实际 `InkResponse` 与 `Icon` 的四边距离，确保至少 8px，并点击图标左侧内边距确认编辑弹窗正常打开且不触发行跳转。
- 3 个修改 Dart 文件定向 `flutter analyze --no-pub --no-fatal-infos` 无 error / warning，仅有 4 项 SDK 弃用 info；`git diff --check` 通过。未启动桌面 App，真实鼠标 Hover 与水波纹动画待运行包验收。

## 设备编辑图标跟随主题色（2026-11-17）

- 原因：设备操作列的 `CupertinoIcons.pencil` 单独使用固定蓝色，与投屏、连接按钮的主题主色不一致。
- 实现：`dashboard_devices_rows.dart` 的编辑图标统一读取 `Theme.of(context).colorScheme.primary`，覆盖 Android、HarmonyOS、iOS 及离线设备和模拟器；主题切换沿用现有 Widget 重建机制。
- 边界：只调整编辑图标颜色，沿用布局、Tooltip、弹窗回调和显隐条件；断开、禁用、在线状态继续保持各自语义色，不新增文案、Provider、设备命令或跨窗口协议。
- 回归：`device_list_action_buttons_test.dart` 新增六种主题色 × Light/Dark 的真实设备行断言，比较编辑图标与当前主色及相邻投屏、连接图标；复用已有圆角、内边距与编辑回调测试。测试 fixture 仅新增默认绿色的可选 `themeColor` 参数。
- 验证：上述测试连同 `device_list_context_menu_test.dart`、`adb_wireless_controls_test.dart`、`device_share_widget_test.dart`、`device_theme_color_test.dart` 共 47 项通过。3 个修改 Dart 文件的定向 analyze 无 error / warning，仅保留 5 项 SDK 弃用 info；新测试格式与 `git diff --check` 通过。未启动桌面 App。

## Android 真机跨通道保留品牌和商品名（2026-11-26）

- 同一台 Android 真机拔掉 USB 后，设备管理列表和设备墙继续展示已识别的商品名和品牌 Logo。用户设置的设备别名仍优先用于名称展示。
- `cachedDeviceIdentity` 使用注册表提供的硬件序列号共享商品名、品牌和制造商。先读取序列号对应的概览记录，缺字段时从序列号一致的旧通道记录补齐。原始硬件型号作为商品名的回退，未知序列号的设备继续读取当前通道缓存。
- 复用 `devices.overview.<id>` 的现有字段，无需迁移已有数据。设备列表在切换前后订阅同一份物理设备身份，连接状态、IP、截图和设备命令仍跟随当前通道。身份显示继续只读缓存，已完成的在线概览查询会刷新共享身份。

## ColorOS 商品名与侧栏身份（2026-12-11）

- `DeviceInfoService.loadOverview` 从现有 `getprop` 结果读取 `ro.vendor.oplus.market.name`，分别保存商品名与 `ro.product.model`。Find N5 真机采集得到 `OPPO Find N5` 和 `PKH110`。
- `_RailIdentity` 通过 `cachedDeviceIdentity` 订阅商品名，用 `DeviceListPresentation.name` 解析文本和 Tooltip。在线刷新概览后，名称同步更新至侧栏、设备列表与设备墙。
- 通过属性解析和侧栏 Widget 回归测试，覆盖商品名回写及型号保留。

### 旧版 ColorOS 商品名（2026-12-14）

- OPPO R15 真机的 `getprop` 返回 `ro.oppo.market.name=OPPO R15` 和 `ro.product.model=PACT00`。此前漏读前者，导致概览的名称和型号都显示 `PACT00`。
- `DeviceInfoService.loadOverview` 在 `ro.vendor.oplus.market.name` 之后、型号回退之前读取 `ro.oppo.market.name`，复用现有查询。在线刷新概览即可更新名称缓存，品牌和型号仍各自独立。
- `device_overview_test.dart` 使用真机属性验证商品名、品牌、型号和缓存。概览与侧栏 Widget 测试通过，未启动桌面 App 验收。

## 三星商品名与四列摘要（2026-12-14）

- 三星 SM-F9710 的 `getprop` 缺少商品名。`SamsungProductName.probe` 在概览已有的基础查询中检查 `/system/etc/floating_feature.xml` 是否可读，通过 `grep -m 1` 只取 `SEC_FLOATING_FEATURE_SETTINGS_CONFIG_BRAND_NAME` 所在行，不增加 ADB 请求。
- `DeviceInfoService.loadOverview` 保留现有商品名属性的优先级。三星设备可从上述 XML 读取出厂名称，不采用用户可修改的 `device_name`。配置不可读、字段残缺或值为占位符时回退到型号。概览和侧栏沿用已有缓存。
- `_OverviewIdentityCard` 将四列宽度按 10、8、7、7 分配，商品名获得更多空间，型号宽度保持不变。序列号和 Android ID 仍可点击复制完整值。
- 通过 Wi-Fi 连接真机，禁用旧缓存回退后读到 `Galaxy Z Fold8`、`samsung` 和 `SM-F9710`，按硬件序列号回读名称一致。用 macOS 字体在 916 逻辑像素宽的概览 Widget 上验证商品名和型号均未截断，未启动桌面 App。

## 设备列表默认显示商品名（2026-12-14）

- 列表、设备墙、搜索和排序使用 `deviceListNameProvider`。自定义别名优先，其次为商品名、型号和设备 ID。旧编辑框保存的默认型号或 ID 按未设置别名处理，兼容 ADB 型号中的空格、下划线和连字符。编辑框只将别名填入输入框，默认名称作为提示，未改名时跳过别名写入。
- 设备管理订阅在线 Android 真机且缺少商品名时，`deviceListNameProbeProvider` 等待无线准备完成，先检查同一序列号的缓存。仍缺失时用一次 ADB Shell 查询筛选 `getprop` 属性和三星配置，复用完整概览的 `AndroidDeviceIdentity` 解析。手动刷新可以重试。后台注册表、离线设备、共享设备和模拟器不触发该查询。
- `DeviceOverviewCache.updateIdentity` 只合并采集到的身份字段，保留完整概览与采集时间。写入后刷新当前通道和物理序列号订阅。仅编辑标签、切换视图或搜索不会重复发起查询。
- iOS 按 ProductType 匹配已有机型表，未知设备保留型号标识。新增 [iPhone9,2 对应的 iPhone 7 Plus](https://ipsw.me/iPhone9,2/)，规格见 [Apple 技术规格](https://support.apple.com/en-gb/111953)。设备昵称仍用于 iOS 概览。
- 真机验证覆盖 USB 的 Redmi K40、OPPO R15 和无线的 Galaxy Z Fold8。使用隔离缓存测试列表名称，无需打开概览。回归测试覆盖别名、标签、旧缓存、重新订阅、断开与手动重试。

## 启动默认显示在线设备

设备面板创建时，`_DeviceListPanelState._filter` 初始化为 `DeviceStatusFilter.online`。设备墙和列表共用该筛选，不改变设备注册表或 ADB 扫描。查看离线设备或启动未运行的模拟器时，可切换到「全部」或「离线」。空结果页清除筛选仍显示全部设备。

运行以下测试验证启动筛选、手动切换和离线模拟器入口。

```sh
script/flutter.sh test --no-pub test/dashboard_device_responsive_test.dart test/device_list_filters_test.dart
```
