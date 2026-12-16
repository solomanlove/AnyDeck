import Cocoa
import FlutterMacOS

/// AnyDeck 主引擎和主窗口专属通道。子窗口仍由 desktop_multi_window 创建并启动。
extension MainFlutterWindow {
  func startFlutter(appDelegate: AppDelegate) {
    guard contentViewController == nil else { return }
    // 在 Flutter Engine/插件访问 AVFoundation 前开放 iPhone 屏幕采集设备。
    // 延迟到投屏启动时才开放，可能使进程缓存不含 iPhone 的设备列表。
    do {
      try IosUsbCapture.enableDevices()
    } catch {
      NSLog("[IosUsbCapture] Failed to enable screen devices before Flutter startup: \(error)")
    }
    let flutterViewController = FlutterViewController()
    // 在视图挂载前显式启动，避免 viewWillAppear 自动启动与首次插件广播的先后顺序不确定。
    guard flutterViewController.engine.run(withEntrypoint: nil) else {
      NSLog("[AnyDeck] 主窗口 Flutter Engine 启动失败")
      NSApp.terminate(nil)
      return
    }
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: false)

    let messenger = flutterViewController.engine.binaryMessenger
    BluetoothFileExchangeBridge.register(on: messenger)
    configureWindowChannel(messenger)
    appDelegate.configureApkChannel(messenger)
    if #available(macOS 10.14, *) {
      NotificationBridgeService.shared.setup(messenger: messenger)
    }
    AutoStartBridgeService.shared.setup(messenger: messenger)
    HostNetworkBridgeService.shared.setup(messenger: messenger)
    DlnaPlayerBridgeService.shared.setup(messenger: messenger)
    DlnaPlayerBridgeService.airplay.setup(messenger: messenger)

    // desktop_multi_window 注册时会立即向主引擎发送 onWindowsChanged。
    RegisterGeneratedPlugins(registry: flutterViewController)
    RustTexturePlugin.register(with: flutterViewController.registrar(forPlugin: "RustTexturePlugin"))
    IosUsbCapturePlugin.register(with: flutterViewController.registrar(forPlugin: "IosUsbCapturePlugin"))
    VirtualCameraPlugin.register(with: flutterViewController.registrar(forPlugin: "VirtualCameraPlugin"))
  }

  private func configureWindowChannel(_ messenger: FlutterBinaryMessenger) {
    let hotKey = MainWindowHotKey(window: self)
    let windowChannel = FlutterMethodChannel(
      name: "any_deck/window",
      binaryMessenger: messenger
    )
    windowChannel.setMethodCallHandler { [weak self] call, result in
      if call.method == "setMainWindowHotKey", let args = call.arguments as? [String: Any] {
        result(hotKey.update(args))
      } else if call.method == "setWindowTitle" {
        guard let title = call.arguments as? String else {
          result(
            FlutterError(
              code: "invalid_argument",
              message: "setWindowTitle requires a string title",
              details: nil
            )
          )
          return
        }
        self?.syncSystemTitle(title)
        result(nil)
      } else if call.method == "setMenuLanguage" {
        guard let langCode = call.arguments as? String else {
          result(
            FlutterError(
              code: "invalid_argument",
              message: "setMenuLanguage requires a string languageCode",
              details: nil
            )
          )
          return
        }
        self?.syncMenuLanguage(langCode)
        result(nil)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
