# AnyDeck 局域网鸿蒙设备共享

## 使用条件与步骤

1. 两台电脑均配置好 HDC 并运行支持鸿蒙分享码的 AnyDeck。分享端先通过 USB 或无线 HDC 连上手机，确认目标为 Connected。手机需要开启 HDC TCP 调试，USB 场景也需要设备端监听。可通过 AnyDeck 的鸿蒙无线连接功能开启，分享操作不会自行切换 tmode。
2. 分享端在设备右键菜单选择「共享设备」，选择局域网地址和时长，点击「开始共享」，仅向可信接收者提供分享码。
3. 接收端在「连接共享设备」输入分享码。若手机提示调试授权，请核对并确认接收方。设备管理中应出现在线鸿蒙设备，共享历史中可复制当前目标的 shell 命令。
4. 命令行和 DevEco Studio 需与接收端 AnyDeck 使用同一个 HDC Server。用 `hdc list targets -v` 确认当前动态回环地址，在 DevEco Studio 的设备列表中选择对应目标。重连后地址可能变化。
5. 停止共享会关闭隧道，删除规则使旧分享码失效。手机原有的 TCP 调试监听和已授权电脑记录独立于分享码，如需撤销，请在手机上关闭调试或撤销授权。

## 实现与边界

- 复用 [Android 共享](adb-lan-device-sharing.md) 的 TLS 指纹、随机令牌、单接收者、时限、私有存储、Wi-Fi 自动准备与 UDP 重定位。Android 使用 v1，HDC 使用 v2，握手校验版本。分享规则按平台与物理身份匹配，HDC 在恢复及接收者通过认证时复核序列号。
- HDC 由主窗口的 DeviceShareService 管理。无线源使用已连接设备的 IPv4 地址和端口。USB 源读取 `param get persist.hdc.port`，仅在认证后用 `hdc -t <设备> fport tcp:<临时端口> tcp:<设备端口>` 转发，结束时按两个节点删除规则。手机系统需允许访问监听端口和 fport。端口机制参考 [OpenHarmony hdcd TCP 实现](https://github.com/openharmony/developtools_hdc/blob/master/src/daemon/daemon_tcp.cpp)。
- 接收端仅监听 127.0.0.1，由本机 HDC 通过 tconn 发起设备协议握手。两端以最多 64 KiB 的块双向转发并等待 flush，不解析应用数据，不把分享端整台 HDC Server 暴露给接收方。只有本地连接已建立且目标状态为 Connected 才保存接收历史。
- HdcService 将进程内共享目标标记为 anydeck_shared_device，保留 isHarmony，复用已有设备发现、命令和投屏路由。禁止二次共享。关闭时断开对应 tconn，不重启系统服务。HDC 可能在详细列表保留 Offline 记录，AnyDeck 只采纳 Connected 目标。
- 同一物理序列号同时存在本地 HDC 和共享回环时，设备列表优先显示本地通道。本地行的命令和断开操作只使用本地连接，共享会话仍可从共享历史单独断开。本地通道全部离线后，仍在线的共享目标恢复显示。共享行右键「断开共享设备」仅关闭匹配当前设备 ID 的会话，避免批量断开其他连接。

## 验证与回归

在 macOS 上将 hdc 放入 PATH 后运行下列命令。集成测试使用独立 TMPDIR 与 HDC Server 端口，并在本机 IPv4 地址上短暂模拟无线设备。

```sh
ANYDECK_TEST_HDC=1 flutter test --no-pub test/device_share*test.dart test/device_context_action_test.dart test/device_list_context_menu_test.dart
```

HDC 3.2.0f 集成测试在同一台 Mac 启动两个独立的真实 HDC Server，以回环目标模拟手机 USB 连接和 hdcd。分享端执行实际的序列号与端口查询、fport 创建及删除。接收端通过 AnyDeck 的 TLS 隧道注册系统目标，检查设备发现、型号、禁止转分享、断开状态，并在第二条 fport 转发 300000 字节期间并发执行 Shell 查询，再校验同一连接仍可传输及转发规则已清理。额外用本机 IPv4 和回环测试无线数据通道、无效端口、协议不符、设备身份变化、共享撤销、自动准备及历史重连。

### 单机真机预检

在 macOS 上先核实设备已授权且已开启 HDC TCP 调试。将下方占位符替换成目标行第一列的完整 USB 标识或 IPv4:端口。未指定目标时跳过，指定离线目标时在创建共享前失败。

```sh
hdc list targets -v
ANYDECK_HDC_SHARE_DEVICE='<已授权的目标>' flutter test --no-pub test/device_share_hdc_device_test.dart -r expanded
```

测试仅在本机回环地址共享，使用独立的接收端 HDC Server。按手机提示确认授权后，核对共享目标身份、应用列表、日志、截图解码、临时文件往返和撤销后原连接状态。截图和测试文件暂存于手机 `/data/local/tmp` 及本机临时目录，测试结束时尝试清理。不安装应用，不执行触控操作，不自动开启调试端口。异常断线时需检查清理结果。

### 跨机与 IDE 验收

真机验收需两台电脑，分别使用 USB 和无线源，验证授权同意与拒绝、拔线及到期清理、投屏和控制、文件双向传输、应用安装、日志、终端，以及 DevEco Studio 识别、运行和断点调试。模拟端无法证明具体手机系统对调试端口的限制或 IDE 兼容性。
