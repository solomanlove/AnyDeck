# AnyDeck 折叠屏内外屏切换

## 目标与交互

- Android「控制 → 设备操作 → 投屏与采集」在「投屏」右侧提供切屏按钮，无需启动投屏。整机投屏工具栏提供相同操作。默认自动，不持久化手动选择。
- 图标描述当前屏幕：内屏使用横向平板轮廓，外屏使用手机轮廓；自动模式增加 `A` 角标。
- 点击切到当前实际屏幕的另一面，此后点击内外往返；长按恢复自动。
- Tooltip 随模式、实际屏幕、切换目标和错误变化，中英文使用统一 l10n 表。
- 用户实际折叠/展开手机会取消手动请求，回到自动。停止投屏、换线和关闭投屏会释放投屏窗口持有的请求。
- 仅在线 Android 控制页和 Android 整机投屏订阅能力。iOS、HarmonyOS、App 虚拟副屏没有此入口。

## 架构与代码落点

| 文件 | 职责 |
| --- | --- |
| `lib/core/foldable/foldable_screen_models.dart` | 物理屏角色、模式、能力、实际状态 |
| `lib/core/foldable/foldable_screen_parser.dart` | 运行时状态与双向布局解析 |
| `lib/core/foldable/foldable_screen_session.dart` | Helper 部署、JSON 协议、心跳、进程回收 |
| `lib/core/foldable/foldable_screen_service.dart` | 权限探测、状态请求、实际主屏确认及失败回滚 |
| `lib/core/foldable/foldable_screen_controller.dart` | 两个入口共用的 Riverpod 状态、防连点、低频刷新和会话归属判断 |
| `lib/core/foldable/foldable_screen_channel.dart` | 同一 ADB 连接的双向窗口通信 |
| `lib/app/widget/foldable_screen_button.dart` | 控制页文字按钮与投屏图标共用 Tooltip、交互和 Toast |
| `lib/features/control/widgets/android_control_quick_actions.dart` | 按在线状态及能力插入按钮，切屏期间禁止启动录屏 |
| `tool/foldable_screen_helper/` | 设备侧请求所有权、排他锁、断连与心跳超时清理 |

## 控制页与投屏窗口协作

- 控制页的按钮文字显示目标屏幕，如「切换到内屏」。图标和悬停提示指示当前屏幕。普通设备或能力未确认时不占用按钮间距。
- `controlFoldableScreenProvider` 按在线设备 ID 管理，切到其他工具时暂停状态轮询，保留手动请求供其他工具使用，返回时立即回读。设备离线、换设备或页面销毁时，最后一个监听释放后关闭本窗口的 Helper。
- 确认能力后，两个窗口通过 `any_deck/foldable_screen/<编码后的 deviceId>` 配对。点击或长按时分别发送 `toggle` 或 `automatic`。双方检查录屏、息屏和忙碌状态，优先交给已持有 Helper 的一方，否则由已配对的整机投屏窗口执行。控制页单独打开时直接执行。
- 各窗口从设备回读结果。对端交还执行权时暂时禁用冲突操作，收到 `finished` 后恢复，异常退出时最多等待 30 秒。响应丢失不重放切换。不同 ADB transport 不跨连接转发，设备端文件锁继续防止并发接管。

## 能力探测与兼容边界

首次并行读取 `cmd device_state print-states`、`cmd device_state state`、
`dumpsys display` 和 `dumpsys package com.android.shell`；单条最多 4 秒。
只在以下证据齐全时返回 capability：

1. 恰好两块完整的 `INTERNAL/BUILT_IN`、`local:` 物理屏，排除虚拟屏和外接屏。
2. 展开和闭合两种普通姿态下，logical display 0 均为 ON，并分别指向不同的已知内置屏。布局可以只列主屏，也可以同时列出另一块 OFF 的屏。单条记录必须属于完整列表，截断的双屏输出不作为切换依据。
3. 屏幕的显式 inner/outer/cover 名称与角色没有冲突。
4. Shell 具有 `android.permission.CONTROL_DEVICE_STATE`。

不使用厂商白名单，不把状态编号、逻辑 display ID 或面积大小当成通用内外屏规则。
TENT、HALF、REAR、CONCURRENT 等特殊状态不作为普通切换目标；三屏、缺失布局、
未知系统输出、权限缺失均隐藏入口。`DeviceStateToLayoutMap` 的 `StablePhysical{id=...}` 直接提供物理 ID。
ColorOS 的 `{port=..., model=...}` 通过 `DisplayDeviceInfo` 中的同一地址唯一关联到 `local:` 物理 ID。
Helper 明确报告 Hidden API/权限不支持后，本连接撤销能力并隐藏；临时失败保留已确认的入口供重试。

稳定期间每 3 秒只查询一次小型状态输出；committed state 改变才重新读 display dump。
普通手机探测结束后不常驻轮询。查询失败只在有效投屏或控制页可见期间重试。关闭、换线后丢弃迟到结果。

## 请求、确认与清理

主屏投屏继续采集 `display_id=0`。系统状态改变会重新绑定该逻辑屏对应的物理屏，
不能用 scrcpy 的 display 0/1 固定表示内/外屏。

设备侧以 `app_process` 运行独立 DEX JAR，调用 Hidden API
`DeviceStateManagerGlobal.requestState()`；不使用 system_server 的全局 Shell override。
制品按 SHA-256 命名，避免不同窗口覆盖正在使用的 JAR。

会话启动时用 `adb features` 确认传输类型。声明 `shell_v2` 的连接使用 `adb shell -T`，仅支持 PTY 的连接使用
`adb shell -tt`，关闭回显并在启动 Helper 前忽略 `SIGHUP`，让设备端处理 EOF 或心跳超时。
缓存制品以 `sha256sum` 的实际摘要为准，兼容只返回 Shell 文本的旧连接。

```text
探测 → 点击 → 确认无外部 override → Helper 握手/设备级锁
     → 请求目标状态 → 回读 committed/override/物理屏 ON/真实 logical0
     → 成功更新图标；失败关闭自身 Helper，释放请求并重新确认实际状态
```

- 使用 `FLAG_CANCEL_WHEN_BASE_CHANGES`，实际折叠变化会取消手动覆盖。
- 切换操作串行、防重复；切换前拦截录屏的启动/运行/停止状态和物理息屏状态。
- 切换期间录屏和物理息屏按钮禁用，避免尺寸变化破坏 MP4 或产生屏幕亮灭竞争。
- 请求确认预算为 8 秒，单条查询仍有独立超时；不能只以命令退出码 0 判定成功。
- 保留现有 socket、decoder、Texture；已有 Viewer 按新视频帧尺寸更新画面与触控，
  不为切屏新增整会话重启。
- 宿主每 3 秒发送 ping；stdin EOF、close、正常 shutdown、12 秒无心跳均主动 cancel。
- Helper 请求前、清理前核对 override PID；外部工具接管后不主动取消外部请求。
- Helper 退出和宿主进程销毁都有超时与强制终止兜底。

Android 的 cancel API 不携带 token，PID 查询与 cancel 间仍有外部抢占窗口。
设备侧 SIGKILL 不执行 finally/shutdown，部分系统允许 sticky request；不能承诺系统强杀时
必定恢复。不能对不明归属的残留请求无条件执行全局 reset。

## 验证与复现

```bash
python3 script/build_foldable_screen_helper.py
python3 tool/foldable_screen_helper/test_snapshot.py
flutter test --no-pub test/foldable_screen_parser_test.dart \
  test/foldable_screen_service_test.dart test/foldable_screen_session_test.dart \
  test/foldable_screen_controller_test.dart test/mirror_foldable_screen_button_test.dart \
  test/foldable_screen_channel_test.dart test/android_control_layout_test.dart
```

显式真机操作需要指定当前在线 transport；普通测试会跳过真机用例：

```bash
ANYDECK_FOLDABLE_DEVICE=DEVICE_ID flutter test --no-pub test/foldable_screen_device_test.dart
python3 tool/foldable_screen_helper/test_device.py --device DEVICE_ID --state STATE_ID
```

自动测试覆盖编号变化、逻辑主屏重绑定、特殊状态排除、未知能力隐藏、外部请求、
命令成功但主屏未变、物理屏 OFF、失败回滚、迟到工厂与请求、停止与重连轮询、
协议退出、自动/手动图标、中英文和明暗主题，以及真实工具栏的录屏/息屏互斥。
关联回归覆盖截图、几何与触控、窗口比例、通道恢复、快捷键和 iOS/HarmonyOS 工具栏。

2026-11-16 在 Samsung SM-F9710 完成真实 service 调用验收：

- 自动内屏 → 手动外屏 → 手动内屏 → 恢复自动全部通过。
- 对应截图尺寸为 `1248×1972`、`1848×2448`，未保存截图内容。
- 持有实际外屏请求后，stdin EOF 约 0.1 秒释放；停止心跳约 12.9 秒释放。
  两例均回到 committed=base OPENED，且没有 override 残留。
- 空请求握手、设备锁竞争、协议错误和 host 所有权解析均通过。

同日构建 macOS Debug，并在独立三星投屏窗口完成真实 GUI 验收：

- 普通点击完成自动内屏 → 手动外屏 → 手动内屏；两种轮廓图标与实际屏幕一致。
- Tooltip 正确显示自动/手动、当前内屏/外屏、下一次切换目标及长按说明。
- 长按出现“已恢复自动切屏”，恢复 `A` 角标与自动 Tooltip；回读 committed=base OPENED，
  `mOverrideState=Optional.empty`、`Override Request active: false`。
- 内屏编码 `1080×814`、外屏编码 `682×1080`；窗口随画面比例适配。
  同一轮截图中的内屏窗口为 `1604×1222`、外屏为 `1038×1600`（包含工具栏，Retina 像素）；
  切换过渡短暂保留旧布局，稳定后无持续大黑边或拉伸。
- 验收修复 `MirrorWindowFrameAdapter` 将位置误当作正尺寸的问题：目标位置为零或负数时，
  仍完成比例计算，再使用既有原点边界收敛；保留非有限坐标拒绝与尺寸校验。
- 所有切换沿用同一 scrcpy PID、会话与 Texture，日志只有一次 Texture 注册，尺寸在
  `1080×814 ↔ 682×1080` 间更新；画面动画和滚动持续刷新，未发生整会话重启。
  静止画面的 `FPS=0` 属于可变帧率表现，不能单独判定断流。
- 内屏桌面点击、设置双栏导航和列表拖动，以及外屏上滑、设置单栏点击和滚轮滚动均通过；
  外屏点击“日期和时间”准确打开目标页，未修改手机设置项。
- 本轮 7 个 Flutter 测试文件共 86 项通过，installer/embed 构建脚本 33 项通过；
  frame adapter 定向分析无 error/warning，仅有当前 Flutter SDK 的弃用 info。

私有 Share Core 锁定版本远程不可取回，本轮按授权显式跳过，未改版本锁或使用其他版本替代。
仅 Debug 验收构建支持以下开关；默认流程仍安装并校验锁定制品，Release/Profile 拒绝跳过：

```bash
ANYDECK_SKIP_SHARE_CORE=1 flutter build macos --debug --no-pub
```

当前 Flutter 3.50 / macOS 27 在 CUA 查询 Dashboard 的 TextField Accessibility 时触发
`-[AXPlatformNodeCocoa startEditing]: unrecognized selector`，本轮使用独立投屏入口完成验收，
未将 Dashboard 启动路径判为通过，也未扩大修改 Flutter 引擎。
宿主 Flutter 3.50 / Dart 3.14；定向分析无新增 error/warning，全量分析存在仓库原有
5 条 warning 和 SDK 引入的 API 弃用 info，未进行无关修复或依赖升级。

### OPPO Find N5 真机验证（2026-12-11）

- `PKH110` 的 ColorOS 16.0.10 将 `CLOSED=0` 映射到外屏，将 `OPENED=3` 映射到内屏。ADB 命令和 AnyDeck 服务均完成内屏 → 外屏 → 内屏 → 自动。用 `dumpsys display` 与 `wm size` 回读确认了逻辑屏 0、主屏亮灭和 `2248×2480` ↔ `1140×2616` 的尺寸变化。
- 在该机型手动调试时可用 `adb -s SERIAL shell cmd device_state state 0` 切外屏，`state 3` 切内屏，`state reset` 恢复自动。状态编号以所连设备的 `print-states` 与布局为准。
- 在加入 `SIGHUP` 处理前模拟 PTY 客户端强制退出，观测窗结束时仍有本次覆盖请求。随后远程 ADB 离线。本地 PTY 已验证屏蔽 `SIGHUP` 后能进入 EOF 清理。真机状态复查和断连重测需等原设备重新上线，桌面投屏画面和触控待验收。

### 荣耀 PNM-AN10 只读验证（2026-12-15）

- `cmd device_state print-states` 与 `dumpsys display` 显示，`STATE_FLAT=1` 对应内屏 `2172×2352`，`STATE_CLOSED=4` 对应外屏 `1080×2420`。两种姿态各自只列一条 `dispId: 0(ON)`，地址使用 `StablePhysical`。默认布局同时列出两屏，不能作为切换目标。
- 旧版 `FoldableScreenService.probe()` 在该机返回 `null`。兼容单条布局后，同一连接识别出自动模式、当前外屏。用真实 ADB 和 Controller 挂载按钮的 Widget 测试确认外屏图标、自动角标和切换提示均可见。
- 探测依据是姿态布局，即使设备休眠也能识别主屏。实际切换仍须确认目标物理屏点亮且已绑定 logical display 0。本轮未唤醒手机或下发切屏请求，桌面投屏窗口中的双向切换、恢复自动及触控待真机验证。
- 控制页按钮使用同一真机的 ADB 只读探测结果，在未初始化投屏的 Widget 测试中显示「切换到内屏」。中英文完整控制页使用模拟 Helper 验证点击、录屏互斥和长按恢复。两个窗口的打开顺序、会话复用和回包丢失使用模拟桌面通道验证，实际双窗口联动待验收。
