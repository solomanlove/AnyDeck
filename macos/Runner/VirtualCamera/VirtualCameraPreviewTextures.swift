import Cocoa
import CoreVideo
import FlutterMacOS

/// 每个 Engine 只管理自己注册的预览纹理，停止预览不关闭系统摄像头的共享。
final class VirtualCameraPreviewTextures {
  private let registrar: FlutterPluginRegistrar
  private let coordinator = VirtualCameraCoordinator.shared
  private struct Entry {
    let id: Int64
    let token: UUID
    let texture: VirtualCameraPreviewTexture
    var awaitingFrame: FlutterResult?
  }
  private var entries: [Int: Entry] = [:]
  private var windowObserver: NSObjectProtocol?

  init(_ registrar: FlutterPluginRegistrar) {
    self.registrar = registrar
    windowObserver = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification,
      object: nil, queue: .main) { [weak self] note in
      guard let self, let closing = note.object as? NSWindow, closing === self.registrar.view?.window else { return }
      self.closeAll()
    }
  }

  func open(client: Int, device: String, result: @escaping FlutterResult) {
    guard entries[client] == nil else {
      result(FlutterError(code: "virtualCameraPreviewUnavailable", message: nil, details: nil)); return
    }
    let texture = VirtualCameraPreviewTexture()
    let id = registrar.textures.register(texture)
    let token = UUID()
    entries[client] = Entry(id: id, token: token, texture: texture, awaitingFrame: result)
    texture.onFrame = { [weak self, weak texture] in
      guard let self else { return }
      // 收到扩展的首帧才把纹理交给 Dart，打开读端本身并不表示已有画面。
      if let reply = self.entries[client]?.awaitingFrame,
         let frame = texture?.copyPixelBuffer()?.takeRetainedValue() {
        self.entries[client]?.awaitingFrame = nil
        reply(["textureId": id, "width": CVPixelBufferGetWidth(frame), "height": CVPixelBufferGetHeight(frame)])
      }
      self.registrar.textures.textureFrameAvailable(id)
    }
    let coordinator = self.coordinator
    coordinator.workQueue.async { [weak self, weak texture] in
      do {
        guard coordinator.isSharing(device) else {
          throw VirtualCameraFailure("virtualCameraPreviewShareRequired")
        }
        try VirtualCameraPreviewSource.shared.subscribe(token) { [weak texture] image in
          if coordinator.isSharing(device) { texture?.update(image) }
        }
      } catch {
        DispatchQueue.main.async { [weak self] in
          guard let self, self.entries[client]?.token == token else { return }
          self.close(client, error: FlutterError(code: (error as? VirtualCameraFailure)?.key ?? "virtualCameraPreviewUnavailable",
                                                 message: nil, details: nil))
        }
      }
    }
  }

  func close(_ client: Int, error: FlutterError? = nil) {
    guard let entry = entries.removeValue(forKey: client) else { return }
    Self.release(entry, registrar: registrar, error: error)
  }

  private static func release(_ entry: Entry, registrar: FlutterPluginRegistrar, error: FlutterError? = nil) {
    entry.texture.close()
    registrar.textures.unregisterTexture(entry.id)
    VirtualCameraCoordinator.shared.workQueue.async { VirtualCameraPreviewSource.shared.unsubscribe(entry.token) }
    entry.awaitingFrame?(error)
  }

  private func closeAll() { for key in Array(entries.keys) { close(key) } }

  deinit {
    if let windowObserver { NotificationCenter.default.removeObserver(windowObserver) }
    // 最后一份插件引用可能随工作队列的调用释放，纹理注册表仍需在平台线程清理。
    let remaining = Array(entries.values), registrar = self.registrar
    guard !remaining.isEmpty else { return }
    let cleanup = { for entry in remaining { Self.release(entry, registrar: registrar) } }
    if Thread.isMainThread { cleanup() } else { DispatchQueue.main.async(execute: cleanup) }
  }
}

/// Flutter 光栅线程直接取得最近一帧。主线程通知合并，窗口繁忙时也不会积压像素缓冲。
final class VirtualCameraPreviewTexture: NSObject, FlutterTexture {
  var onFrame: (() -> Void)?
  private let lock = NSLock()
  private var latest: CVPixelBuffer?
  private var closed = false
  private var pending = false

  func update(_ image: CVPixelBuffer) {
    lock.lock()
    guard !closed else { lock.unlock(); return }
    latest = image
    let notify = !pending
    pending = true
    lock.unlock()
    if notify {
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        self.lock.lock(); self.pending = false; self.lock.unlock()
        self.onFrame?()
      }
    }
  }

  func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
    lock.lock(); defer { lock.unlock() }
    return latest.map { Unmanaged.passRetained($0) }
  }

  func close() {
    onFrame = nil
    lock.lock(); closed = true; latest = nil; lock.unlock()
  }
}

/// 私下取景只处理已解码的手机像素，复用系统写端的格式化器，始终不连接 CMIO sink。
final class VirtualCameraPrivateFrameRenderer {
  let texture = VirtualCameraPreviewTexture()
  private let formatter: VirtualCameraFrameFormatter
  private let lens: VirtualCameraRotations.Lens
  private let rotations: VirtualCameraRotations
  private let worker = DispatchQueue(label: "anydeck.camera.private-preview", qos: .userInitiated)
  private let available = DispatchSemaphore(value: 1)

  init(lens: VirtualCameraRotations.Lens, rotations: VirtualCameraRotations = .shared) throws {
    self.lens = lens
    self.rotations = rotations
    formatter = try VirtualCameraFrameFormatter()
  }

  /// 保留原始帧后才异步转换，设备句柄可安全释放；忙时丢弃这一帧，不积压缓冲。
  func submit(_ copy: () -> Unmanaged<CVPixelBuffer>?) {
    guard available.wait(timeout: .now()) == .success else { return }
    guard let raw = copy()?.takeRetainedValue() else { available.signal(); return }
    worker.async { [self] in
      defer { available.signal() }
      if let output = try? formatter.image(raw, orientation: rotations.orientation(for: lens)) { texture.update(output) }
    }
  }
}
