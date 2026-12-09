import Cocoa
import FlutterMacOS
import CoreVideo
import AVFoundation

/// 桥接 Rust 解码纹理与 Flutter，按需从当前帧拍照或录制 AirPlay 视频。
final class RustTexturePlugin: NSObject, FlutterPlugin {
  private typealias CopyPixel = @convention(c) (UInt64) -> UnsafeMutableRawPointer?
  private typealias FrameCount = @convention(c) (UInt64) -> UInt64
  private typealias Release = @convention(c) (UInt64) -> Void
  private let registry: FlutterTextureRegistry
  private let registrar: FlutterPluginRegistrar
  private var tracked = Set<UInt64>()
  private var textures: [Int64: RustPixelTexture] = [:]
  private var privatePreviews: [Int64: VirtualCameraPrivateFrameRenderer] = [:]
  private var recorders: [UInt64: AirplayTextureRecorder] = [:]
  private var closing = false
  private lazy var photoQueue = DispatchQueue(label: "com.github.anydeck.camera-photo", qos: .userInitiated)
  private var timer: Timer?
  private var frameCount: FrameCount?
  private var frameGates: [Int64: TextureFrameGate] = [:]
  private var timerInterval: TimeInterval?
  private var copyPixel: CopyPixel?
  private var releaseSession: Release?
  private var library: UnsafeMutableRawPointer?

  init(registrar: FlutterPluginRegistrar) {
    self.registrar = registrar
    registry = registrar.textures
    super.init()
    if let env = ProcessInfo.processInfo.environment["ANYDECK_DEVICE_BRIDGE"], !env.isEmpty {
      library = dlopen(env, RTLD_NOW | RTLD_GLOBAL)
    }
    if library == nil, let frameworks = Bundle.main.privateFrameworksPath {
      library = dlopen("\(frameworks)/libanydeck_device_bridge.dylib", RTLD_NOW | RTLD_GLOBAL)
    }
    if library == nil {
      let pwdPath = "\(FileManager.default.currentDirectoryPath)/macos/Libs/libanydeck_device_bridge.dylib"
      library = dlopen(pwdPath, RTLD_NOW | RTLD_GLOBAL)
    }
    if library == nil {
      library = dlopen("@rpath/libanydeck_device_bridge.dylib", RTLD_NOW | RTLD_GLOBAL)
    }
    if let library {
      if let count = dlsym(library, "anydeck_decoded_frames") {
        frameCount = unsafeBitCast(count, to: FrameCount.self)
      }
      if let copy = dlsym(library, "anydeck_copy_pixel_buffer"),
         let release = dlsym(library, "anydeck_release") {
        copyPixel = unsafeBitCast(copy, to: CopyPixel.self)
        releaseSession = unsafeBitCast(release, to: Release.self)
        NSLog("[RustTexturePlugin] Successfully loaded libanydeck_device_bridge.dylib symbols")
      } else {
        NSLog("[RustTexturePlugin] Failed to dlsym anydeck_copy_pixel_buffer or anydeck_release")
      }
    } else {
      let err = dlerror().map { String(cString: $0) } ?? "unknown"
      NSLog("[RustTexturePlugin] Failed to dlopen libanydeck_device_bridge.dylib: \(err)")
    }
    for name in [NSWindow.didChangeOcclusionStateNotification,
                 NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification,
                 NSWindow.didBecomeKeyNotification] {
      NotificationCenter.default.addObserver(self, selector: #selector(windowVisibilityChanged(_:)),
                                            name: name, object: nil)
    }
    NotificationCenter.default.addObserver(self, selector: #selector(windowClosing(_:)),
                                          name: NSWindow.willCloseNotification, object: nil)
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = RustTexturePlugin(registrar: registrar)
    let channel = FlutterMethodChannel(name: "anydeck/rust_texture", binaryMessenger: registrar.messenger)
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  private func extractHandle(_ arguments: [String: Any]?) -> UInt64? {
    if let num = arguments?["handle"] as? NSNumber {
      return num.uint64Value
    }
    if let u = arguments?["handle"] as? UInt64 {
      return u
    }
    if let i = arguments?["handle"] as? Int64 {
      return UInt64(bitPattern: i)
    }
    if let i = arguments?["handle"] as? Int {
      return UInt64(i)
    }
    return nil
  }

  private func extractTextureId(_ arguments: [String: Any]?) -> Int64? {
    if let num = arguments?["textureId"] as? NSNumber {
      return num.int64Value
    }
    if let i = arguments?["textureId"] as? Int64 {
      return i
    }
    if let i = arguments?["textureId"] as? Int {
      return Int64(i)
    }
    return nil
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let arguments = call.arguments as? [String: Any]
    let handle = extractHandle(arguments)
    let textureId = extractTextureId(arguments)

    if call.method == "track" {
      guard let handle else {
        result(FlutterError(code: "INVALID_ARGUMENT", message: "Missing or invalid handle", details: nil))
        return
      }
      guard releaseSession != nil else {
        result(FlutterError(code: "RUST_LIBRARY_MISSING", message: "Rust device bridge is unavailable", details: nil))
        return
      }
      tracked.insert(handle)
      result(nil)
    } else if call.method == "untrack" {
      if let handle {
        tracked.remove(handle)
        finishRecording(recorders.removeValue(forKey: handle))
        reconcileTimer()
      }
      result(nil)
    } else if call.method == "saveCameraPhoto" {
      saveCameraPhoto(textureId, arguments: arguments, result: result)
    } else if call.method == "startRecording" {
      guard let handle, let path = arguments?["path"] as? String, !path.isEmpty,
            textures.values.contains(where: { $0.handle == handle }), recorders[handle] == nil else {
        result(FlutterError(code: "airplayRecordingUnavailable", message: nil, details: nil))
        return
      }
      do {
        let recorder = try AirplayTextureRecorder(path: path)
        recorders[handle] = recorder
        reconcileTimer()
        result(nil)
      } catch {
        result(FlutterError(code: "airplayRecordingFailed", message: error.localizedDescription, details: nil))
      }
    } else if call.method == "stopRecording" {
      guard let handle, let recorder = recorders.removeValue(forKey: handle) else {
        result(FlutterError(code: "airplayRecordingUnavailable", message: nil, details: nil))
        return
      }
      reconcileTimer()
      recorder.stop { [weak self] path, error in
        if let error {
          result(FlutterError(code: "airplayRecordingFailed", message: error.localizedDescription, details: nil))
        } else {
          if self?.closing != false { RecordingSavedNotice.publish(path, from: nil) }
          result(path)
        }
      }
    } else if call.method == "register" || call.method == "registerCameraOutput" {
      guard let handle else {
        NSLog("[RustTexturePlugin] register called with missing/invalid handle: \(String(describing: arguments))")
        result(FlutterError(code: "INVALID_ARGUMENT", message: "Missing or invalid handle", details: nil))
        return
      }
      guard let copyPixel else {
        NSLog("[RustTexturePlugin] register called but copyPixel is nil")
        result(FlutterError(code: "RUST_LIBRARY_MISSING", message: "Rust device bridge is unavailable", details: nil))
        return
      }
      let texture = RustPixelTexture(handle: handle, copy: copyPixel)
      let id: Int64
      if call.method == "registerCameraOutput" {
        guard let device = arguments?["deviceId"] as? String, !device.isEmpty,
              let front = arguments?["front"] as? Bool else {
          result(FlutterError(code: "invalid_argument", message: nil, details: nil)); return
        }
        do {
          let preview = try VirtualCameraPrivateFrameRenderer(lens: .init(device: device, front: front))
          id = registry.register(preview.texture)
          preview.texture.onFrame = { [weak self] in self?.registry.textureFrameAvailable(id) }
          privatePreviews[id] = preview
        } catch {
          result(FlutterError(code: "virtualCameraPreviewUnavailable", message: nil, details: nil)); return
        }
      } else {
        id = registry.register(texture)
      }
      textures[id] = texture
      NSLog("[RustTexturePlugin] Registered texture id=\(id) for handle=\(handle)")
      // 注册后立即触发一帧通知，加速首帧渲染呈现
      notifyFrame(id, texture)
      reconcileTimer()
      result(id)
    } else if call.method == "cameraOutputSize" {
      guard let id = textureId, let pixel = privatePreviews[id]?.texture.copyPixelBuffer()?.takeRetainedValue() else {
        result(nil); return
      }
      result(["width": CVPixelBufferGetWidth(pixel), "height": CVPixelBufferGetHeight(pixel)])
    } else if call.method == "unregister" {
      if let id = textureId {
        frameGates.removeValue(forKey: id)
        if let texture = textures.removeValue(forKey: id) {
          privatePreviews.removeValue(forKey: id)?.texture.close()
          registry.unregisterTexture(id)
          if !textures.values.contains(where: { $0.handle == texture.handle }) {
            finishRecording(recorders.removeValue(forKey: texture.handle))
          }
        }
      }
      reconcileTimer()
      result(nil)
    } else {
      result(FlutterMethodNotImplemented)
    }
  }

  private func saveCameraPhoto(_ textureId: Int64?, arguments: [String: Any]?, result: @escaping FlutterResult) {
    guard let directory = arguments?["directory"] as? String, !directory.isEmpty,
          let front = arguments?["front"] as? Bool, let turns = arguments?["quarterTurns"] as? Int else {
      result(FlutterError(code: "cameraPhotoSaveFailed", message: nil, details: nil))
      return
    }
    guard let id = textureId, let texture = textures[id], let raw = copyPixel?(texture.handle) else {
      result(FlutterError(code: "cameraPhotoNoFrame", message: nil, details: nil))
      return
    }
    // 在主队列保留快门按下时的帧，随后切换镜头或关闭预览也能完成本次后台写入。
    let frame = Unmanaged<CVPixelBuffer>.fromOpaque(raw).takeRetainedValue()
    let folder = URL(fileURLWithPath: directory, isDirectory: true)
    photoQueue.async {
      do {
        let file = try CameraPhotoWriter.save(frame, directory: folder, front: front, quarterTurns: turns)
        DispatchQueue.main.async { result(file.path) }
      } catch {
        DispatchQueue.main.async {
          result(FlutterError(code: "cameraPhotoSaveFailed", message: nil, details: nil))
        }
      }
    }
  }

  private var windowVisible: Bool {
    guard let window = registrar.view?.window else { return true }
    return window.isVisible && !window.isMiniaturized && window.occlusionState.contains(.visible)
  }

  /// 私下预览由格式化纹理在转换完成后通知 Flutter，其余纹理照常发布原帧。
  private func notifyFrame(_ id: Int64, _ texture: RustPixelTexture) {
    if let preview = privatePreviews[id] {
      preview.submit(texture.copyPixelBuffer)
    } else { registry.textureFrameAvailable(id) }
  }

  /// 停帧只读帧计数，不通知 Raster；隐藏且没有录制时完全停止定时唤醒。
  private func reconcileTimer() {
    let visible = windowVisible
    let interval = TextureFrameGate.interval(hasTextures: !textures.isEmpty,
      visible: visible, recording: !recorders.isEmpty)
    if interval == timerInterval { return }
    timer?.invalidate()
    timer = nil
    timerInterval = interval
    guard let interval else { return }
    let ticker = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
      guard let self else { return }
      for (id, texture) in self.textures {
        let count = self.frameCount?(texture.handle)
        if self.frameGates[id, default: TextureFrameGate()].shouldNotify(count, visible: self.windowVisible) {
          self.notifyFrame(id, texture)
        }
        // 录制单独按时间采样，静止画面也保留正确的视频时长。
        self.recorders[texture.handle]?.append(texture: texture)
      }
    }
    RunLoop.main.add(ticker, forMode: .common)
    timer = ticker
  }

  @objc private func windowVisibilityChanged(_ notification: Notification) {
    if let window = registrar.view?.window,
       notification.object as? NSWindow === window { reconcileTimer() }
  }

  @objc private func windowClosing(_ notification: Notification) {
    if let window = registrar.view?.window, notification.object as? NSWindow === window { cleanup() }
  }

  /// 纹理释放或窗口关闭也可能生成完整的 MOV，此时没有主动停止的 Dart 调用者。
  private func finishRecording(_ recorder: AirplayTextureRecorder?) {
    recorder?.stop { [weak self] path, error in
      guard error == nil else { return }
      RecordingSavedNotice.publish(path, from: self?.closing == false ? self?.registrar : nil)
    }
  }

  private func cleanup() {
    closing = true
    timer?.invalidate()
    timer = nil
    timerInterval = nil
    frameGates.removeAll()
    for recorder in recorders.values { finishRecording(recorder) }
    recorders.removeAll()
    for preview in privatePreviews.values { preview.texture.close() }
    privatePreviews.removeAll()
    for id in textures.keys { registry.unregisterTexture(id) }
    for handle in tracked { releaseSession?(handle) }
    tracked.removeAll()
    textures.removeAll()
  }

  deinit {
    NotificationCenter.default.removeObserver(self)
    cleanup()
    // Rust 的清理线程可能仍在执行，进程退出前不卸载 dylib。
  }
}

/// 直接录制 Rust Texture 的 CVPixelBuffer，避免将 AirPlay 视频帧送入 Dart。
private final class AirplayTextureRecorder {
  private let url: URL
  private var writer: AVAssetWriter?
  private var input: AVAssetWriterInput?
  private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
  private var startedAt: TimeInterval?
  private var lastFrame: TimeInterval = 0
  private var failure: Error?
  private var stopped = false

  init(path: String) throws {
    url = URL(fileURLWithPath: path)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
      withIntermediateDirectories: true)
    if FileManager.default.fileExists(atPath: path) {
      throw NSError(domain: "AirplayTextureRecorder", code: 1,
        userInfo: [NSLocalizedDescriptionKey: "airplayRecordingFileExists"])
    }
  }

  func append(texture: RustPixelTexture) {
    guard !stopped, failure == nil else { return }
    let now = ProcessInfo.processInfo.systemUptime
    if now - lastFrame < 1.0 / 30.0 { return }
    lastFrame = now
    guard let retained = texture.copyPixelBuffer() else { return }
    let pixel = retained.takeRetainedValue()
    do {
      if writer == nil { try configure(pixel: pixel, startedAt: now) }
      guard let writer, let input, let adaptor else { return }
      if writer.status == .failed {
        failure = writer.error
        return
      }
      guard input.isReadyForMoreMediaData else { return }
      let time = CMTime(seconds: now - (startedAt ?? now), preferredTimescale: 600)
      if !adaptor.append(pixel, withPresentationTime: time) {
        failure = writer.error ?? NSError(domain: "AirplayTextureRecorder", code: 2)
      }
    } catch { failure = error }
  }

  private func configure(pixel: CVPixelBuffer, startedAt: TimeInterval) throws {
    let width = CVPixelBufferGetWidth(pixel)
    let height = CVPixelBufferGetHeight(pixel)
    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
      AVVideoCodecKey: AVVideoCodecType.h264,
      AVVideoWidthKey: width,
      AVVideoHeightKey: height,
      AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: min(width * height * 4, 20_000_000)],
    ])
    input.expectsMediaDataInRealTime = true
    guard writer.canAdd(input) else {
      throw NSError(domain: "AirplayTextureRecorder", code: 3)
    }
    writer.add(input)
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input,
      sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: width,
        kCVPixelBufferHeightKey as String: height,
      ])
    guard writer.startWriting() else {
      throw writer.error ?? NSError(domain: "AirplayTextureRecorder", code: 4)
    }
    writer.startSession(atSourceTime: .zero)
    self.writer = writer
    self.input = input
    self.adaptor = adaptor
    self.startedAt = startedAt
  }

  func stop(completion: @escaping (String?, Error?) -> Void) {
    guard !stopped else { completion(nil, failure); return }
    stopped = true
    guard let writer, let input else {
      try? FileManager.default.removeItem(at: url)
      completion(nil, failure ?? NSError(domain: "AirplayTextureRecorder", code: 5,
        userInfo: [NSLocalizedDescriptionKey: "airplayRecordingNoFrames"]))
      return
    }
    guard writer.status == .writing else {
      try? FileManager.default.removeItem(at: url)
      completion(nil, failure ?? writer.error)
      return
    }
    input.markAsFinished()
    writer.finishWriting { [self] in
      DispatchQueue.main.async { [self] in
        let error = self.failure ?? writer.error
        if writer.status != .completed || error != nil {
          try? FileManager.default.removeItem(at: self.url)
          completion(nil, error ?? NSError(domain: "AirplayTextureRecorder", code: 6))
        } else {
          completion(self.url.path, nil)
        }
      }
    }
  }
}

/// Rust 返回 retain 后的 CVPixelBuffer，由 Flutter 消费后释放，零拷贝显示。
private final class RustPixelTexture: NSObject, FlutterTexture {
  let handle: UInt64
  private let copy: @convention(c) (UInt64) -> UnsafeMutableRawPointer?
  private var hasCopiedFirstFrame = false
  init(handle: UInt64, copy: @escaping @convention(c) (UInt64) -> UnsafeMutableRawPointer?) {
    self.handle = handle
    self.copy = copy
  }
  func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
    guard let buffer = copy(handle) else { return nil }
    if !hasCopiedFirstFrame {
      hasCopiedFirstFrame = true
      NSLog("[RustTexturePlugin] First pixel buffer copied successfully for handle=\(handle) buffer=\(buffer)")
    }
    return Unmanaged<CVPixelBuffer>.fromOpaque(buffer)
  }
}

/// 帧通知和唤醒策略独立于 Flutter Engine，便于用原生单元测试验证停帧与隐藏场景。
struct TextureFrameGate {
  private var lastFrame: UInt64?

  mutating func shouldNotify(_ count: UInt64?, visible: Bool) -> Bool {
    guard visible else { return false }
    guard let count else { return true } // 兼容尚无帧计数接口的旧底座。
    let changed = lastFrame != count
    lastFrame = count
    return changed
  }

  static func interval(hasTextures: Bool, visible: Bool, recording: Bool) -> TimeInterval? {
    guard hasTextures && (visible || recording) else { return nil }
    return visible ? 1.0 / 60.0 : 1.0 / 30.0
  }
}
