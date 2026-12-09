import Foundation
import SystemExtensions
import Security

/// 激活状态与系统异步批准保持一致；应用安装路径、签名失败均保留明确错误状态。
final class VirtualCameraActivation: NSObject, OSSystemExtensionRequestDelegate {
  private(set) var state = "notInstalled"
  private(set) var error: String?
  private var pendingActivation: Bool?

  /// 升级时旧 CMIO 设备仍可能可见，不能覆盖新扩展的待批准/待重启状态。
  static func resolvedState(_ activation: String, installed: Bool) -> String {
    if activation == "needsApproval" || activation == "needsReboot" { return activation }
    return installed ? "ready" : activation
  }

  func request(activate: Bool) {
    guard pendingActivation == nil else { return }
    if let blocker = Self.managementBlocker {
      error = blocker; return
    }
    pendingActivation = activate; error = nil
    let request = activate
      ? OSSystemExtensionRequest.activationRequest(forExtensionWithIdentifier: AnyDeckCameraContract.extensionID, queue: .main)
      : OSSystemExtensionRequest.deactivationRequest(forExtensionWithIdentifier: AnyDeckCameraContract.extensionID, queue: .main)
    request.delegate = self
    OSSystemExtensionManager.shared.submitRequest(request)
  }
  /// ad-hoc 构建没有开发团队，不能作为新版扩展的视频写入者。
  static let hasTeamSignature = (signingInfo?[kSecCodeInfoTeamIdentifier as String] as? String)?.isEmpty == false
  /// 扩展管理要求带安装权限且位于应用程序目录，共享视频只需要匹配扩展的团队签名。
  static var managementBlocker: String? {
    guard hasTeamSignature, hasInstallEntitlement else { return "virtualCameraSigningRequired" }
    guard Bundle.main.bundleURL.deletingLastPathComponent().path == "/Applications" else {
      return "virtualCameraApplicationsRequired"
    }
    return nil
  }
  private static var hasInstallEntitlement: Bool {
    let entitlements = signingInfo?[kSecCodeInfoEntitlementsDict as String] as? [String: Any]
    return entitlements?["com.apple.developer.system-extension.install"] as? Bool == true
  }
  private static let signingInfo: [String: Any]? = {
    var running: SecCode?
    var code: SecStaticCode?
    var info: CFDictionary?
    guard SecCodeCopySelf([], &running) == errSecSuccess, let running,
          SecCodeCopyStaticCode(running, [], &code) == errSecSuccess, let code,
          SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess
    else { return nil }
    return info as? [String: Any]
  }()
  func requestNeedsUserApproval(_ request: OSSystemExtensionRequest) { state = "needsApproval" }
  func request(_ request: OSSystemExtensionRequest, didFinishWithResult result: OSSystemExtensionRequest.Result) {
    // 注册成功后 CMIO 可能尚未发布设备，此时保留手动移除再安装的入口。
    state = result == .willCompleteAfterReboot ? "needsReboot" :
      (pendingActivation == true ? "registered" : "notInstalled")
    pendingActivation = nil
  }
  func request(_ request: OSSystemExtensionRequest, didFailWithError failure: Error) {
    pendingActivation = nil; state = "error"; error = "virtualCameraActivationFailed"
    NSLog("[AnyDeckCamera] activation failed: %@", failure.localizedDescription)
  }
  func request(_ request: OSSystemExtensionRequest, actionForReplacingExtension existing: OSSystemExtensionProperties,
               withExtension ext: OSSystemExtensionProperties) -> OSSystemExtensionRequest.ReplacementAction { .replace }
}
