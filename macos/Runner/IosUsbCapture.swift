import AVFoundation
import CoreMediaIO
import CoreVideo

/// iPhone USB 屏幕采集：AVFoundation 交付 CVPixelBuffer，只保留最新帧。
/// 通过物理 USB 身份和唯一 iOS 屏幕候选关联，不按名称选择摄像头。
final class IosUsbCapture: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate,
  AVCaptureFileOutputRecordingDelegate {
  private let queue = DispatchQueue(label: "anydeck.ios.usb.capture")
  private let frames = DispatchQueue(label: "anydeck.ios.usb.frames")
  private let lock = NSLock()
  private var session: AVCaptureSession?
  private var audioOutput: AVCaptureAudioPreviewOutput?
  private var movieOutput: AVCaptureMovieFileOutput?
  private var recordingCompletions: [URL: (String?, Error?) -> Void] = [:]
  /// USB 会话或系统主动结束时，把已完成的文件交还给窗口。
  var onRecordingSaved: ((String) -> Void)?
  private var audioEnabled = true
  private var hasAudioPreview = false
  // 仅采集队列读写，静音和首帧恢复期间保留当前设备的播放档位。
  private var volumePercent = 100
  private var pixel: CVPixelBuffer?
  private var count = 0
  private var lastFrame: TimeInterval = 0
  private var startedAt = Date().timeIntervalSince1970
  private var failure: String?
  private var stage = "created"
  private var discovered: [[String: Any]] = []
  private var usbSerials: [String] = []
  private var closed = false
  private var notificationPending = false
  private var recoveryAttempts = 0
  private var observers: [NSObjectProtocol] = []
  var onFrame: (() -> Void)?

  static func enableDevices() throws {
    var address = CMIOObjectPropertyAddress(
      mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyAllowScreenCaptureDevices),
      mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
      mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
    var value: UInt32 = 1
    let status = CMIOObjectSetPropertyData(CMIOObjectID(kCMIOObjectSystemObject),
      &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
    if status != noErr { throw NSError(domain: "IosUsbCapture", code: Int(status)) }
  }

  static func devices() -> [AVCaptureDevice] {
    // 旧 iPhone 暴露为 muxed 设备；保留兼容枚举，不能只查普通摄像头类型。
    var seen = Set<String>()
    return (AVCaptureDevice.devices(for: .muxed) + AVCaptureDevice.devices(for: .video))
      .filter { seen.insert($0.uniqueID).inserted }
  }

  /// 延迟枚举允许 iOSScreenCaptureAssistant 完成设备发现；启动工作不阻塞主线程。
  func start(udid: String, audioEnabled: Bool = true, completion: @escaping (Error?) -> Void) {
    lock.lock(); self.audioEnabled = audioEnabled; lock.unlock()
    queue.async { [self] in
      do {
        setStage("enablingDevices")
        try Self.enableDevices()
        setStage("discovering")
        var device: AVCaptureDevice?
        let deadline = Date().addingTimeInterval(8)
        repeat {
          if isClosed { return }
          let available = Self.devices()
          let identities = available.map(Self.describe)
          let physical = IosUsbDeviceSelection.connectedSerials()
          lock.lock(); discovered = identities; usbSerials = physical; lock.unlock()
          let id = try IosUsbDeviceSelection.selectID(udid: udid, usbSerials: physical, devices: identities)
          device = available.first { $0.uniqueID == id }
          if device == nil { Thread.sleep(forTimeInterval: 0.2) }
        } while device == nil && Date() < deadline
        guard let device else {
          throw NSError(domain: "IosUsbCapture", code: 1,
            userInfo: [NSLocalizedDescriptionKey: "iosUsbDeviceMissing"])
        }
        try startSession(device: device)
        scheduleFirstFrameRecovery(device: device, completion: completion)
        DispatchQueue.main.async { completion(nil) }
      } catch {
        setFailure(error.localizedDescription)
        DispatchQueue.main.async { completion(error) }
      }
    }
  }

  private func startSession(device: AVCaptureDevice) throws {
    let capture = AVCaptureSession()
    setStage(recoveryAttempts == 0 ? "creatingInput" : "recoveringCreatingInput")
    capture.beginConfiguration()
    let input = try AVCaptureDeviceInput(device: device)
    guard capture.canAddInput(input) else {
      throw NSError(domain: "IosUsbCapture", code: 2)
    }
    capture.addInput(input)
    setStage(recoveryAttempts == 0 ? "configuringOutput" : "recoveringOutput")
    let output = AVCaptureVideoDataOutput()
    output.alwaysDiscardsLateVideoFrames = true
    output.videoSettings = [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
      kCVPixelBufferIOSurfacePropertiesKey as String: [:],
      kCVPixelBufferMetalCompatibilityKey as String: true,
    ]
    output.setSampleBufferDelegate(self, queue: frames)
    guard capture.canAddOutput(output) else {
      throw NSError(domain: "IosUsbCapture", code: 3)
    }
    capture.addOutput(output)
    let audioPreview = AVCaptureAudioPreviewOutput()
    lock.lock(); let initialAudioEnabled = audioEnabled; lock.unlock()
    audioPreview.volume = initialAudioEnabled ? Float(volumePercent) / 100 : 0.0
    if capture.canAddOutput(audioPreview) {
      capture.addOutput(audioPreview)
      audioOutput = audioPreview
    }
    let movie = AVCaptureMovieFileOutput()
    if capture.canAddOutput(movie) {
      capture.addOutput(movie)
      movieOutput = movie
    }
    capture.commitConfiguration()
    session = capture
    observers.append(NotificationCenter.default.addObserver(
      forName: AVCaptureSession.runtimeErrorNotification, object: capture, queue: nil) { [weak self] note in
        self?.setFailure((note.userInfo?[AVCaptureSessionErrorKey] as? Error)?.localizedDescription
          ?? "iosUsbCaptureStopped")
      })
    observers.append(NotificationCenter.default.addObserver(
      forName: AVCaptureDevice.wasDisconnectedNotification, object: device, queue: nil) { [weak self] _ in
        self?.setFailure("iosUsbDeviceMissing")
      })
    lock.lock(); startedAt = Date().timeIntervalSince1970; lock.unlock()
    setStage(recoveryAttempts == 0 ? "startingSession" : "recoveringSession")
    capture.startRunning()
    let connected = audioOutput?.connection(with: .audio) != nil
    lock.lock(); hasAudioPreview = connected; lock.unlock()
    lock.lock(); if count == 0 { stage = recoveryAttempts == 0
      ? "waitingFirstFrame" : "waitingFirstFrameAfterRecovery" }; lock.unlock()
  }

  private func scheduleFirstFrameRecovery(
    device: AVCaptureDevice,
    completion: @escaping (Error?) -> Void
  ) {
    queue.asyncAfter(deadline: .now() + 6) { [weak self] in
      guard let self, !self.isClosed else { return }
      self.lock.lock(); let needsRecovery = self.count == 0 && self.recoveryAttempts == 0; self.lock.unlock()
      guard needsRecovery else { return }
      self.recoveryAttempts = 1
      self.setStage("resettingCaptureDevice")
      self.stopSession()
      do {
        Thread.sleep(forTimeInterval: 0.2)
        guard !self.isClosed else { return }
        let deadline = Date().addingTimeInterval(4)
        var refreshedDevice: AVCaptureDevice?
        repeat {
          refreshedDevice = Self.devices().first { $0.uniqueID == device.uniqueID }
          if refreshedDevice == nil { Thread.sleep(forTimeInterval: 0.2) }
        } while refreshedDevice == nil && Date() < deadline
        guard let refreshedDevice else {
          throw NSError(domain: "IosUsbCapture", code: 1,
            userInfo: [NSLocalizedDescriptionKey: "iosUsbDeviceMissing"])
        }
        try self.startSession(device: refreshedDevice)
      } catch {
        self.setFailure(error.localizedDescription)
        DispatchQueue.main.async { completion(error) }
      }
    }
  }

  private func stopSession() {
    // AVFoundation 会在后台完成写盘，即使此时切换采集源也等待各文件的最终委托。
    if movieOutput?.isRecording == true { movieOutput?.stopRecording() }
    session?.stopRunning()
    session = nil
    lock.lock(); hasAudioPreview = false; lock.unlock()
    audioOutput = nil
    movieOutput = nil
    observers.forEach { NotificationCenter.default.removeObserver($0) }
    observers.removeAll()
  }

  /// 使用同一 USB 采集会话在 macOS 侧保存视频，避免 Dart 逐帧拷贝。
  func startRecording(path: String, completion: @escaping (Error?) -> Void) {
    queue.async { [self] in
      guard !isClosed, session?.isRunning == true, let movieOutput,
            !movieOutput.isRecording else {
        DispatchQueue.main.async {
          completion(NSError(domain: "IosUsbCapture", code: 10,
            userInfo: [NSLocalizedDescriptionKey: "iosUsbRecordingUnavailable"]))
        }
        return
      }
      let url = URL(fileURLWithPath: path)
      do {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
          withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: path) {
          throw NSError(domain: "IosUsbCapture", code: 11,
            userInfo: [NSLocalizedDescriptionKey: "iosUsbRecordingFileExists"])
        }
        movieOutput.startRecording(to: url, recordingDelegate: self)
        DispatchQueue.main.async { completion(nil) }
      } catch {
        DispatchQueue.main.async { completion(error) }
      }
    }
  }

  func stopRecording(completion: @escaping (String?, Error?) -> Void) {
    queue.async { [self] in
      guard let movieOutput, movieOutput.isRecording, let url = movieOutput.outputFileURL?.standardizedFileURL,
            recordingCompletions[url] == nil else {
        DispatchQueue.main.async {
          completion(nil, NSError(domain: "IosUsbCapture", code: 12,
            userInfo: [NSLocalizedDescriptionKey: "iosUsbRecordingUnavailable"]))
        }
        return
      }
      recordingCompletions[url] = completion
      movieOutput.stopRecording()
    }
  }

  func fileOutput(_ output: AVCaptureFileOutput,
                  didFinishRecordingTo outputFileURL: URL,
                  from connections: [AVCaptureConnection], error: Error?) {
    queue.async { [self] in
      // 旧采集源的迟到回调只能结束自己的文件。AVFoundation 也可能携带可播放的结束原因。
      let completion = recordingCompletions.removeValue(forKey: outputFileURL.standardizedFileURL)
      let saved = error == nil ||
        (error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool == true
      DispatchQueue.main.async { [self] in
        if let completion {
          completion(saved ? outputFileURL.path : nil, saved ? nil : error)
        } else if saved {
          onRecordingSaved?(outputFileURL.path)
        }
      }
    }
  }

  /// 动态更新 iOS USB 投屏音频转发开关（通过调节 AVCaptureAudioPreviewOutput 音量实现实时静音/恢复）
  func setAudioEnabled(_ enabled: Bool) {
    lock.lock(); audioEnabled = enabled; lock.unlock()
    queue.async { [weak self] in
      guard let self else { return }
      self.lock.lock(); let target = self.audioEnabled; self.lock.unlock()
      self.audioOutput?.volume = target ? Float(self.volumePercent) / 100 : 0.0
    }
  }

  /// 连续点击按队列顺序逐档调整，只影响 USB 预览，不改录音轨或系统音量。
  func adjustVolume(increase: Bool, completion: @escaping (Int?) -> Void) {
    queue.async { [self] in
      lock.lock(); let active = audioEnabled && hasAudioPreview && !closed; lock.unlock()
      guard active, let output = audioOutput else {
        DispatchQueue.main.async { completion(nil) }
        return
      }
      volumePercent = min(100, max(0, volumePercent + (increase ? 10 : -10)))
      output.volume = Float(volumePercent) / 100
      let applied = Int((output.volume * 100).rounded())
      DispatchQueue.main.async { completion(applied) }
    }
  }

  private var isClosed: Bool {
    lock.lock(); defer { lock.unlock() }
    return closed
  }

  private func setFailure(_ message: String) {
    lock.lock(); failure = message; lock.unlock()
  }

  private func setStage(_ value: String) {
    lock.lock(); stage = value; lock.unlock()
  }

  /// 只记录设备身份和能力，不采集或保存屏幕内容。
  static func describe(_ device: AVCaptureDevice) -> [String: Any] {
    ["id": device.uniqueID, "name": device.localizedName,
     "model": device.modelID, "manufacturer": device.manufacturer,
     "transport": device.transportType, "type": device.deviceType.rawValue,
     "video": device.hasMediaType(.video), "muxed": device.hasMediaType(.muxed),
     "connected": device.isConnected, "suspended": device.isSuspended]
  }

  func diagnostics() -> [String: Any] {
    var value = status()
    lock.lock(); value["devices"] = discovered; value["usbSerials"] = usbSerials; lock.unlock()
    value["cameraAuthorization"] = AVCaptureDevice.authorizationStatus(for: .video).rawValue
    return value
  }

  func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                     from connection: AVCaptureConnection) {
    guard let image = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
    lock.lock()
    if closed { lock.unlock(); return }
    pixel = image
    stage = "streaming"
    count += 1
    lastFrame = Date().timeIntervalSince1970
    let notify = !notificationPending
    notificationPending = true
    lock.unlock()
    // 主线程繁忙时合并通知，只保留最新帧，不能让通知队列随视频时长增长。
    if notify {
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        self.lock.lock()
        self.notificationPending = false
        let active = !self.closed
        self.lock.unlock()
        if active { self.onFrame?() }
      }
    }
  }

  func copyPixel() -> Unmanaged<CVPixelBuffer>? {
    lock.lock(); defer { lock.unlock() }
    return pixel.map { Unmanaged.passRetained($0) }
  }

  /// 供低频状态轮询与 CLI PoC 使用；不复制图像数据。
  func status() -> [String: Any] {
    lock.lock(); defer { lock.unlock() }
    let now = Date().timeIntervalSince1970
    return ["width": pixel.map { CVPixelBufferGetWidth($0) } ?? 0,
            "height": pixel.map { CVPixelBufferGetHeight($0) } ?? 0,
            "frames": count, "fps": Double(count) / max(0.001, now - startedAt),
            "stage": stage,
            "audioPreviewActive": audioEnabled && hasAudioPreview && !closed,
            "recoveryAttempts": recoveryAttempts,
            "frameAgeMs": lastFrame == 0 ? -1 : (now - lastFrame) * 1000,
            "error": failure ?? "", "closed": closed]
  }

  func stop() {
    lock.lock(); closed = true; pixel = nil; lock.unlock()
    queue.async { [self] in
      stopSession()
    }
  }
}
