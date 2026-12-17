# AnyDeck 设备批量管理工具栏

## 需求与交互

2026-11-18：设备管理进入批量模式后，直接显示以下单行操作：

`全选(x) → 开始镜像 → 截屏 → 录屏 → 安装App → 推送文件 → 执行脚本 → 定时任务 → 删除设备`

- `x` 为所有已选注册设备数量；全选 Checkbox 仅修改当前筛选结果，并保留部分选中的三态。
- 选择范围、已选总数与筛选隐藏的已选数量通过全选区域的 Tooltip 说明。
- 列表模式在原表头位置显示工具栏，隐藏设备名称、连接状态、系统版本与操作表头；退出管理恢复表头并清空选择。
- 设备墙和空筛选结果继续提供工具栏；窄窗口横向滚动，保持按钮顺序和单行布局。
- 设备管理标题、筛选栏、列表内容和设备墙共用 `_DeviceTableLayout.insetFor`。窗口宽度不超过 490px 时左右各留 10px，其他窗口各留 28px。
- 列表背景和点击区铺满工作区，表头、数据行和批量栏在内部留白。设备墙在滚动视口内留白，扣除左右间距后计算列宽；批量栏外框与卡片边界对齐。全选框和首列勾选框共用 `DeviceWallCard.selectionSize` 和 `insetFor`。
- 运行 `script/flutter.sh test --no-pub test/device_list_spacing_test.dart` 核对列表内容、设备墙边缘和复选框中心线。

普通表头与批量栏占据同一位置及高度，全选与逐行复选框共用竖直对齐线。进入批量模式时保留独立连接状态列与系统版本列的位置，窄屏继续折行。批量入口按两种文案中较宽的一种预留空间，切换时搜索框保持原位。

## 设备墙批量模式的视觉层次

- 工具栏保留操作顺序和横向滚动，用线框图标和竖线分开全选、镜像与采集、应用与任务、删除。列表模式保留原文字按钮。
- `DeviceWallCard` 在批量模式使用面板底色和细边框，勾选后使用中性选中底色和加粗边框。隐藏操作区时一并移除按钮占位。
- 复选框和连接徽标使用卡片完整内容宽度。单行显示连接方式，超长时省略并通过 Tooltip 和读屏提供完整说明，避免双通道设备预览下移。
- 使用 `script/flutter.sh test --no-pub test/device_wall_card_test.dart test/device_batch_toolbar_test.dart test/device_wall_workspace_navigation_test.dart` 验证卡片布局、操作入口与选择行为。

## 实现与执行边界

| 位置 | 职责 |
| --- | --- |
| `lib/features/devices/dashboard_devices_batch_bar.dart` | 全选三态、计数 Tooltip、直接操作按钮、平台能力和执行防重入 |
| `lib/features/devices/dashboard_devices_view.dart` | 在列表表头位置切换批量工具栏，保留设备墙和空结果入口 |
| `lib/features/devices/dashboard_devices_panel.dart` | 管理模式和批量操作执行状态 |
| `lib/app/l10n/tables/app_l10n_device_workspace.dart` | 中英文计数与紧凑操作文案 |

按钮沿用 `_executeWorkspaceBatch` 与既有批量处理器，不新增 CLI 或依赖：
镜像面向在线设备；截屏、录屏、安装、推送和定时任务面向在线 Android；脚本支持在线 Android/HarmonyOS，仍由 ADB/HDC 执行；删除允许离线设备，保留原确认流程。
执行期间禁用批量动作，并在 `finally` 中检查 `mounted` 后复位，阻止直接按钮重复提交。
背景使用工作区中性色 `appColors.subtleSurface`，普通操作文字及交互反馈使用 `ColorScheme.onSurface`，全选 Checkbox 同样采用中性色；删除保留 error 语义色。配色随 Light/Dark 自动适配，不受用户主题主色影响；无新增 Provider 或跨 Isolate 通信。

## 筛选、视图与批量选中统一灰色（2026-11-19）

- 设备状态筛选、设备墙/列表切换与批量管理入口的选中态使用 `ThemeData.deviceSelectionBackground` 中性背景及 `onSurface` 前景，未选中态保持普通灰色；批量入口选中边框使用 `deviceSelectionBorder`。搜索焦点边框与分组文件夹、菜单勾选也改为中性色。
- 设备列表行与设备墙卡片的批量选中背景共用上述规则，卡片边框不再使用主色。背景、边框统一复用 `AppThemeColors` 的灰色语义值，不修改用户主色或侧栏主题。
- 全选、列表设备与设备墙的 Checkbox 均显式设置中性填充、勾选及交互色；`deviceSelectionCheckboxSide` 统一处理选中与未选中边框，避免全局 CheckboxTheme 的品牌色边框残留。
- 测试同时覆盖绿色/蓝色主题、Light/Dark、设备墙/列表，检查选中和未选中样式、分组图标、设备高亮与 Checkbox 实际绘制；原计数、三态、筛选、清空和平台能力不变。
- 6 份相关测试共 81 项通过；全仓静态分析无 error，5 项既有 warning 保持不变，`git diff --check` 通过。未启动完整 App，无新增依赖、Provider 或窗口通信。

## 批量截图与录屏的文件保存路径

- 设备管理的截屏和录屏在批次开始时读取「设置 → 存储与缓存 → 文件保存 → 保存路径」。目录为空或已删除时，沿用单设备的规则，优先使用 Downloads，再回退到用户主目录。
- 批量截图和定时截图共用 `HostPlatformService.saveScreenshot`。定时任务在触发时读取当前目录，创建任务后可以关闭弹窗或更改设置。截图和录屏文件名使用设备 ID 和时间戳，同型号设备可以分别保存。
- 电脑录屏在目标目录内完成 MP4 写入，设备录屏停止后由 ADB 拉取到该目录。进度弹窗显示每台设备的实际保存路径，关闭弹窗会保留已保存的视频。
- `test/device_batch_capture_save_test.dart` 从批量工具栏验证重复截图、目录回退、两种录屏后端、单台收尾失败以及定时任务执行前更换目录。

## 测试与验证

- `test/device_batch_toolbar_test.dart`：中英文、Light/Dark、宽窄窗口与放大字号、固定顺序、横向滚动、表头替换、全选三态及平台禁用、定时任务直达。
- `test/device_list_spacing_test.dart`：在普通列表和批量模式之间切换，检查左右边距、列位置、表头和首行高度、搜索框位置以及复选框对齐。
- `test/dashboard_device_workspace_test.dart`：跨视图和筛选保留勾选，隐藏数量 Tooltip 与退出清空。
- `test/batch_script_tool_path_test.dart`：直接入口仍使用用户配置的 ADB/HDC 路径，iOS 脚本禁用。
- `test/devices_audit_theme_test.dart`：直接定时任务入口与主题色。
- 回归设备响应式、列表排序、分组、右键菜单及共享 fixture 的既有测试。
- 满宽与中性配色回归覆盖 Light/Dark、绿色/蓝色主题、列表/设备墙，检查边界、居左起点、文字与 Hover/按压反馈，以及全选 Checkbox 的配色。

验证使用 `script/flutter.sh test --no-pub` 和 `script/flutter.sh analyze --no-pub --no-fatal-infos --no-fatal-warnings`；不启动完整 App，不操作真实设备。

首轮 14 份相关测试共 142 项全部通过，其中新增工具栏回归 22 项；全仓 analyze 无 error，保留 5 项既有 warning 和 SDK 弃用等 info，未新增 warning。

满宽与中性配色调整追加 8 项回归，5 份相关测试合计 69 项全部通过；全仓 analyze 无 error，仍仅保留上述既有 warning 和 info。修改的 Dart 文件均少于 500 行，格式检查及 `git diff --check` 通过；未启动完整 App。
