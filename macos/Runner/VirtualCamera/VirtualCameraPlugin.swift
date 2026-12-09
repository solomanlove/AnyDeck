import Cocoa
import FlutterMacOS

/// 所有 Flutter Engine 共用原生协调器；关闭单个窗口不会销毁会议摄像头。
final class VirtualCameraPlugin: NSObject, FlutterPlugin {
  private static let activation = VirtualCameraActivation()
  private static let menu = VirtualCameraMenu()
  private static var labels: [String: String] = [:]
  private static var termination: NSObjectProtocol?
  private let coordinator = VirtualCameraCoordinator.shared
  private let previews: VirtualCameraPreviewTextures
  // lease 与 Engine 关联：不同窗口也无法同时抢占同一台手机的镜头。
  private static var previewLeases: [Int: (device: String, exclusive: Bool)] = [:]
  private static var nextLease = 1
  private var leases = Set<Int>()

  private init(_ registrar: FlutterPluginRegistrar) { previews = VirtualCameraPreviewTextures(registrar) }

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = VirtualCameraPlugin(registrar)
    let channel = FlutterMethodChannel(name: "anydeck/virtual_camera", binaryMessenger: registrar.messenger)
    registrar.addMethodCallDelegate(instance, channel: channel)
    if termination == nil {
      termination = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
        object: nil, queue: .main) { _ in
          VirtualCameraCoordinator.shared.workQueue.sync { VirtualCameraCoordinator.shared.shutdown() }
        }
      menu.selectFront = { front in
        let service = VirtualCameraCoordinator.shared
        service.workQueue.async {
          service.selectFront(front)
          let status = service.snapshot()
          DispatchQueue.main.async { updateMenu(status) }
        }
      }
      menu.stop = {
        let service = VirtualCameraCoordinator.shared
        service.workQueue.async {
          service.configure(nil, enabled: false)
          DispatchQueue.main.async { menu.update(enabled: false, front: false, labels: labels) }
        }
      }
    }
  }
  private static func updateMenu(_ status: [String: Any]) {
    menu.update(enabled: status["enabled"] as? Bool ?? false,
                front: status["front"] as? Bool ?? false, labels: labels)
  }
  private func respond(_ result: @escaping FlutterResult) {
    coordinator.workQueue.async {
      let snapshot = self.coordinator.snapshot(probe: true)
      DispatchQueue.main.async {
        var status = snapshot
        status["supported"] = true
        status["hostCanShare"] = VirtualCameraActivation.hasTeamSignature
        let installed = snapshot["installed"] as? Bool == true
        status["activation"] = VirtualCameraActivation.resolvedState(Self.activation.state, installed: installed)
        status["managementBlocker"] = VirtualCameraActivation.managementBlocker
        status["activationError"] = Self.activation.error
        Self.updateMenu(status)
        result(status)
      }
    }
  }
  deinit {
    let tokens = leases
    coordinator.workQueue.async { for token in tokens { Self.previewLeases.removeValue(forKey: token) } }
  }
  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    if call.method == "acquirePreview" {
      guard let args = call.arguments as? [String: Any], let device = args["deviceId"] as? String else {
        result(FlutterError(code: "invalid_argument", message: nil, details: nil)); return
      }
      let exclusive = args["exclusive"] as? Bool == true
      coordinator.workQueue.async {
        let state = self.coordinator.snapshot()
        let occupied = Self.previewLeases.values.contains { $0.device == device && ($0.exclusive || exclusive) }
        if occupied || (state["enabled"] as? Bool == true && state["deviceId"] as? String == device) {
          DispatchQueue.main.async { result(FlutterError(code: "virtualCameraPreviewBlocked", message: nil, details: nil)) }
        } else {
          let token = Self.nextLease; Self.nextLease += 1
          Self.previewLeases[token] = (device, exclusive); self.leases.insert(token)
          DispatchQueue.main.async { result(token) }
        }
      }
      return
    }
    if call.method == "releasePreview" {
      let token = (call.arguments as? [String: Any])?["token"] as? Int
      coordinator.workQueue.async {
        if let token, self.leases.remove(token) != nil { Self.previewLeases.removeValue(forKey: token) }
        DispatchQueue.main.async { result(nil) }
      }
      return
    }
    // 私下取景也可使用旋转，此操作只更新宿主的镜头偏好。
    if call.method == "rotateOutput" {
      guard let args = call.arguments as? [String: Any], let device = args["deviceId"] as? String,
            !device.isEmpty, let front = args["front"] as? Bool, let clockwise = args["clockwise"] as? Bool else {
        result(FlutterError(code: "invalid_argument", message: nil, details: nil)); return
      }
      VirtualCameraRotations.shared.rotate(.init(device: device, front: front), clockwise: clockwise)
      result(nil); return
    }
    guard #available(macOS 13.0, *) else {
      result(["supported": false, "installed": false, "enabled": false, "activation": "notInstalled"])
      return
    }
    switch call.method {
    case "status": respond(result)
    case "openOutputPreview":
      guard let args = call.arguments as? [String: Any], let client = args["client"] as? Int,
            let device = args["deviceId"] as? String, !device.isEmpty else {
        result(FlutterError(code: "invalid_argument", message: nil, details: nil)); return
      }
      previews.open(client: client, device: device, result: result)
    case "closeOutputPreview":
      if let client = (call.arguments as? [String: Any])?["client"] as? Int { previews.close(client) }
      result(nil)
    case "openSettings":
      let pane: String
      if #available(macOS 15.0, *) { pane = "com.apple.LoginItems-Settings.extension" }
      else { pane = "com.apple.preference.security" }
      guard let url = URL(string: "x-apple.systempreferences:\(pane)"), NSWorkspace.shared.open(url) else {
        result(FlutterError(code: "settings_open_failed", message: nil, details: nil)); return
      }
      result(nil)
    case "activate": Self.activation.request(activate: true); respond(result)
    case "deactivate":
      guard VirtualCameraActivation.managementBlocker == nil else { respond(result); return }
      coordinator.workQueue.async { self.coordinator.configure(nil, enabled: false) }
      Self.activation.request(activate: false); respond(result)
    case "configure":
      guard let args = call.arguments as? [String: Any], let enabled = args["enabled"] as? Bool else {
        result(FlutterError(code: "invalid_argument", message: "enabled required", details: nil)); return
      }
      var configuration: VirtualCameraCoordinator.Configuration?
      if enabled {
        guard VirtualCameraActivation.hasTeamSignature else {
          result(FlutterError(code: "virtualCameraHostSigningRequired", message: nil, details: nil)); return
        }
        guard let adb = args["adbPath"] as? String, let device = args["deviceId"] as? String,
              let jar = args["jarPath"] as? String, let front = args["front"] as? Bool,
              !device.isEmpty, !device.hasPrefix("-"), !device.contains("\0"),
              !adb.contains("\0"), !jar.contains("\0"),
              FileManager.default.isExecutableFile(atPath: adb), FileManager.default.fileExists(atPath: jar) else {
          result(FlutterError(code: "invalid_argument", message: "Valid camera configuration required", details: nil)); return
        }
        configuration = .init(adb: adb, device: device, jar: jar, front: front)
      }
      let labels = args["labels"] as? [String: String]
      let selected = configuration
      coordinator.workQueue.async {
        if enabled, let selected, Self.previewLeases.values.contains(where: { $0.device == selected.device }) {
          DispatchQueue.main.async { result(FlutterError(code: "virtualCameraPreviewBlocked", message: nil, details: nil)) }
          return
        }
        self.coordinator.configure(selected, enabled: enabled)
        // 仅在成功交接后更新设备名，其他窗口持有预览时仍显示原来的共享来源。
        if let labels { DispatchQueue.main.async { Self.labels = labels } }
        self.respond(result)
      }
    default: result(FlutterMethodNotImplemented)
    }
  }
}
