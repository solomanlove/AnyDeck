import CoreMediaIO
import CoreVideo
import XCTest
@testable import AnyDeck

/// 使用明确指定的签名和视频来源验证系统扩展。真机用例仅在使用者单独启用后运行。
final class RunnerTests: XCTestCase {
  /// 在未打开系统读写端时检查私下纹理的完整画面、四角方向和留边。
  func testPrivateSettingsPreviewFitsCompleteImage() throws {
    let rotations = try isolatedRotations()
    let lens = VirtualCameraRotations.Lens(device: "pattern", front: true)
    let renderer = try VirtualCameraPrivateFrameRenderer(lens: lens, rotations: rotations)
    defer { renderer.texture.close() }
    // 数组顺序对应输出的左上、右上、左下、右下，独立于 Core Image 的坐标系。
    let corners = [[0, 1, 2, 3], [2, 0, 3, 1], [3, 2, 1, 0], [1, 3, 0, 2]]
    for (width, height) in [(360, 640), (1280, 540), (1280, 720)] {
      let input = try quadrantFrame(width, height)
      for (turn, indices) in corners.enumerated() {
        let image = try privatePreview(input, renderer: renderer)
        let (w, h) = turn.isMultiple(of: 2) ? (width, height) : (height, width)
        try assertFitted(image, width: w, height: h, corners: indices)
        rotations.rotate(lens, clockwise: true)
      }
    }
  }

  private func assertFitted(_ image: CVPixelBuffer, width: Int, height: Int, corners: [Int]) throws {
    XCTAssertEqual(CVPixelBufferGetWidth(image), 1280)
    XCTAssertEqual(CVPixelBufferGetHeight(image), 720)
    XCTAssertNotNil(CVPixelBufferGetIOSurface(image))
    let scale = min(1280.0 / Double(width), 720.0 / Double(height))
    let w = Int(Double(width) * scale), h = Int(Double(height) * scale)
    for (index, corner) in corners.enumerated() {
      let x = (1280 - w) / 2 + w * (index % 2 == 0 ? 1 : 3) / 4
      let y = (720 - h) / 2 + h * (index < 2 ? 1 : 3) / 4
      XCTAssertEqual(try pixel(image, x, y), quadrantColors[corner])
    }
    if w < 1280 {
      XCTAssertEqual(try pixel(image, 0, 360), 0xff000000)
      XCTAssertEqual(try pixel(image, 1279, 360), 0xff000000)
    }
    if h < 720 {
      XCTAssertEqual(try pixel(image, 640, 0), 0xff000000)
      XCTAssertEqual(try pixel(image, 640, 719), 0xff000000)
    }
  }

  /// 通过真实共享协调器向扩展提供可预测的图案，避免测试使用手机传感器。
  private final class PatternSession: VirtualCameraSession {
    var status: UInt8 = 1
    var frames: UInt64 = 0
    var image: CVPixelBuffer?
    func copyFrame() -> CVPixelBuffer? { image }
    func stop() { status = 2 }
    func release() {}
  }

  /// 只有系统摄像头空闲时才发送测试图。使用设置页的两个实际读端逐行比对全部像素。
  func testSettingsPreviewMatchesSystemOutput() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["ANYDECK_CAMERA_LIVE_TEST"] == "1",
                      "需显式启用已安装扩展的专项测试")
    let sink = VirtualCameraSink()
    guard sink.discover() else { return XCTFail("未发现 AnyDeck Camera") }
    try XCTSkipUnless(sink.demand() == 0, "摄像头正在被其他应用使用")
    let inputs = try [quadrantFrame(360, 640), quadrantFrame(1280, 540)]
    let rotations = try isolatedRotations()
    let config = VirtualCameraCoordinator.Configuration(adb: "", device: "pattern", jar: "", front: true)
    let renderer = try VirtualCameraPrivateFrameRenderer(lens: config.lens, rotations: rotations)
    defer { renderer.texture.close() }
    // 模拟先在私下预览中左转，随后以这个方向开启共享。
    rotations.rotate(config.lens, clockwise: false)
    let first = try privatePreview(inputs[0], renderer: renderer)
    XCTAssertEqual(sink.demand(), 0, "私下取景不能启动系统读端")
    let texture = VirtualCameraPreviewTexture(), token = UUID()
    let secondTexture = VirtualCameraPreviewTexture(), secondToken = UUID()
    let worker = VirtualCameraCoordinator.shared.workQueue
    try worker.sync { try VirtualCameraPreviewSource.shared.subscribe(token, onFrame: texture.update) }
    defer { worker.sync { VirtualCameraPreviewSource.shared.unsubscribe(token) }; texture.close() }
    try worker.sync { try VirtualCameraPreviewSource.shared.subscribe(secondToken, onFrame: secondTexture.update) }
    defer { worker.sync { VirtualCameraPreviewSource.shared.unsubscribe(secondToken) }; secondTexture.close() }

    let session = PatternSession()
    var starts = 0
    let service = VirtualCameraCoordinator(output: sink, automaticTimer: false, rotations: rotations) { _ in
      starts += 1
      return session
    }
    service.configure(config, enabled: true)
    defer { service.shutdown() }
    for index in 0..<8 {
      let input = inputs[index / 4]
      if index > 0 { rotations.rotate(config.lens, clockwise: true) }
      let reference = index == 0 ? first : try privatePreview(input, renderer: renderer)
      session.image = input
      let deadline = ProcessInfo.processInfo.systemUptime + 5
      var matched = false
      repeat {
        session.frames += 1
        service.tick(now: ProcessInfo.processInfo.systemUptime)
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 1.0 / 30))
        if let frame = texture.copyPixelBuffer()?.takeRetainedValue() { matched = samePixels(reference, frame) }
      } while !matched && ProcessInfo.processInfo.systemUptime < deadline
      guard matched else { return XCTFail("私下取景与系统扩展逐像素比对失败") }
      if index == 0 {
        let second = try XCTUnwrap(worker.sync { secondTexture.copyPixelBuffer()?.takeRetainedValue() })
        XCTAssertTrue(samePixels(reference, second))
        // 一个窗口停止取景，另一个窗口仍应收到下一幅测试图和待机帧。
        worker.sync { VirtualCameraPreviewSource.shared.unsubscribe(secondToken) }
      }
      print("AnyDeck settings preview: \(CVPixelBufferGetWidth(input))x\(CVPixelBufferGetHeight(input)), \(((index + 3) % 4) * 90)°, all pixels match")
    }
    XCTAssertEqual(starts, 1, "连续旋转不得重启镜头或重新连接会议")
    // 写端停止后，设置预览也应同步显示系统的待机帧。
    service.configure(nil, enabled: false)
    let deadline = ProcessInfo.processInfo.systemUptime + 4
    var standby = false
    repeat {
      RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
      if let frame = texture.copyPixelBuffer()?.takeRetainedValue() {
        standby = try pixel(frame, 640, 360) == 0xff202020
      }
    } while !standby && ProcessInfo.processInfo.systemUptime < deadline
    XCTAssertTrue(standby, "设置预览应收到系统待机画面")
  }

  private let quadrantColors: [UInt32] = [0xffff0000, 0xff00ff00, 0xff0000ff, 0xffffffff]

  private func quadrantFrame(_ width: Int, _ height: Int) throws -> CVPixelBuffer {
    var result: CVPixelBuffer?
    XCTAssertEqual(CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &result), kCVReturnSuccess)
    let image = try XCTUnwrap(result)
    CVPixelBufferLockBaseAddress(image, [])
    defer { CVPixelBufferUnlockBaseAddress(image, []) }
    let bytes = try XCTUnwrap(CVPixelBufferGetBaseAddress(image))
    for y in 0..<height {
      let row = bytes.advanced(by: CVPixelBufferGetBytesPerRow(image) * y).assumingMemoryBound(to: UInt32.self)
      let offset = y < height / 2 ? 0 : 2
      row.initialize(repeating: quadrantColors[offset], count: width / 2)
      (row + width / 2).initialize(repeating: quadrantColors[offset + 1], count: width - width / 2)
    }
    return image
  }

  private func isolatedRotations() throws -> VirtualCameraRotations {
    let suite = "anydeck.test.rotation." + UUID().uuidString
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
    return VirtualCameraRotations(defaults: defaults)
  }

  private func privatePreview(_ input: CVPixelBuffer, renderer: VirtualCameraPrivateFrameRenderer) throws -> CVPixelBuffer {
    let ready = expectation(description: "私下取景的首帧")
    renderer.texture.onFrame = { ready.fulfill() }
    renderer.submit { Unmanaged.passRetained(input) }
    wait(for: [ready], timeout: 5)
    return try XCTUnwrap(renderer.texture.copyPixelBuffer()?.takeRetainedValue())
  }

  private func pixel(_ image: CVPixelBuffer, _ x: Int, _ y: Int) throws -> UInt32 {
    CVPixelBufferLockBaseAddress(image, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
    let bytes = try XCTUnwrap(CVPixelBufferGetBaseAddress(image))
    return bytes.load(fromByteOffset: y * CVPixelBufferGetBytesPerRow(image) + x * 4, as: UInt32.self)
  }

  /// 比较可见像素，忽略 CoreVideo 为行对齐预留的字节。
  private func samePixels(_ a: CVPixelBuffer, _ b: CVPixelBuffer) -> Bool {
    let width = CVPixelBufferGetWidth(a), height = CVPixelBufferGetHeight(a)
    guard width == CVPixelBufferGetWidth(b), height == CVPixelBufferGetHeight(b),
          CVPixelBufferGetPixelFormatType(a) == kCVPixelFormatType_32BGRA,
          CVPixelBufferGetPixelFormatType(b) == kCVPixelFormatType_32BGRA else { return false }
    CVPixelBufferLockBaseAddress(a, .readOnly); CVPixelBufferLockBaseAddress(b, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(b, .readOnly); CVPixelBufferUnlockBaseAddress(a, .readOnly) }
    guard let aa = CVPixelBufferGetBaseAddress(a), let bb = CVPixelBufferGetBaseAddress(b) else { return false }
    for y in 0..<height where memcmp(aa + y * CVPixelBufferGetBytesPerRow(a),
                                    bb + y * CVPixelBufferGetBytesPerRow(b), width * 4) != 0 { return false }
    return true
  }

  func testInstalledCameraDeliversChangingFrames() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["ANYDECK_CAMERA_LIVE_TEST"] == "1",
                      "需显式启用已安装扩展的专项测试")
    let output = VirtualCameraSink()
    guard output.discover() else { return XCTFail("未发现 AnyDeck Camera") }
    try XCTSkipUnless(output.demand() == 0, "摄像头正在被其他应用使用")
    try output.open()
    defer { output.close() }

    try withSourceQueue(output) { queue in
      let formatter = try VirtualCameraFrameFormatter()
      for color: UInt32 in [0xff1274b8, 0xffc53e29] {
        let image = try colorFrame(color)
        let timeout = ProcessInfo.processInfo.systemUptime + 4
        var received = false
        repeat {
          let now = CMClockGetTime(CMClockGetHostTimeClock())
          _ = try output.write(formatter.sample(image, time: now))
          RunLoop.current.run(until: Date(timeIntervalSinceNow: 1.0 / 30))
          while let pointer = CMSimpleQueueDequeue(queue) {
            let sample = Unmanaged<CMSampleBuffer>.fromOpaque(pointer).takeRetainedValue()
            if let pixel = CMSampleBufferGetImageBuffer(sample) {
              CVPixelBufferLockBaseAddress(pixel, .readOnly)
              let value = CVPixelBufferGetBaseAddress(pixel)?.load(as: UInt32.self)
              CVPixelBufferUnlockBaseAddress(pixel, .readOnly)
              if value == color { received = true }
            }
          }
        } while !received && ProcessInfo.processInfo.systemUptime < timeout
        guard received else { return XCTFail("系统读端未收到本轮测试颜色") }
      }
    }
  }

  /// 先由已打开的会议预览触发手机采集，再从系统读端抽样验证，结束时释放镜头。
  func testMeetingPreviewWithPhone() throws {
    let env = ProcessInfo.processInfo.environment
    try XCTSkipUnless(env["ANYDECK_PHONE_PREVIEW_TEST"] == "1", "需显式允许会议本地预览实测")
    let device = try XCTUnwrap(env["ANYDECK_TEST_PHONE"])
    let adb = try XCTUnwrap(env["ANYDECK_TEST_ADB"])
    let frameworks = try XCTUnwrap(Bundle.main.privateFrameworksURL)
    let jar = frameworks.appendingPathComponent("App.framework/Resources/flutter_assets/assets/scrcpy/scrcpy-server.jar").path
    XCTAssertTrue(FileManager.default.fileExists(atPath: jar))
    let source = VirtualCameraSink()
    guard source.discover(), source.demand() > 0 else { return XCTFail("请先打开已获准实测的会议本地视频预览") }
    let service = VirtualCameraCoordinator.shared
    let config = VirtualCameraCoordinator.Configuration(adb: adb, device: device, jar: jar, front: env["ANYDECK_TEST_LENS"] == "front")
    service.workQueue.sync { service.configure(config, enabled: true) }
    defer { service.workQueue.sync { service.configure(nil, enabled: false) } }
    let deadline = ProcessInfo.processInfo.systemUptime + 75
    var state: [String: Any] = [:]
    repeat {
      RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
      state = service.workQueue.sync { service.snapshot() }
    } while state["streaming"] as? Bool != true && ProcessInfo.processInfo.systemUptime < deadline
    guard state["streaming"] as? Bool == true else {
      return XCTFail("未向会议送出手机首帧，读端需求 \(state["clients"] ?? 0)，错误 \(state["error"] ?? "")")
    }
    print("AnyDeck phone preview: external reader triggered production camera frames")
    try withSourceQueue(source) { queue in
      var distinct = Set<[UInt8]>()
      var received = 0, pictureFrames = 0, brightest = 0
      let finish = ProcessInfo.processInfo.systemUptime + 15
      repeat {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.08))
        while let pointer = CMSimpleQueueDequeue(queue) {
          let sample = Unmanaged<CMSampleBuffer>.fromOpaque(pointer).takeRetainedValue()
          guard let image = CMSampleBufferGetImageBuffer(sample), let levels = self.sampleLuma(image),
                let low = levels.min(), let high = levels.max() else { continue }
          received += 1; brightest = max(brightest, Int(high))
          if Int(high) - Int(low) >= 12 {
            pictureFrames += 1
            if distinct.count < 3 { distinct.insert(levels) }
          }
        }
      } while ProcessInfo.processInfo.systemUptime < finish
      print("AnyDeck phone preview: received=\(received) scene=\(pictureFrames) distinct=\(distinct.count) peak=\(brightest)")
      XCTAssertGreaterThanOrEqual(distinct.count, 2, "应收到有亮度差异且发生变化的手机画面，可将镜头朝向明亮场景重测")
    }
  }

  /// 仅统计画面中部亮度，避开留黑边，无需保存照片或录像。
  private func sampleLuma(_ pixel: CVPixelBuffer) -> [UInt8]? {
    guard CVPixelBufferGetPixelFormatType(pixel) == kCVPixelFormatType_32BGRA,
          CVPixelBufferLockBaseAddress(pixel, .readOnly) == kCVReturnSuccess else { return nil }
    defer { CVPixelBufferUnlockBaseAddress(pixel, .readOnly) }
    guard let address = CVPixelBufferGetBaseAddress(pixel) else { return nil }
    let width = CVPixelBufferGetWidth(pixel), height = CVPixelBufferGetHeight(pixel)
    let bytes = address.assumingMemoryBound(to: UInt8.self), stride = CVPixelBufferGetBytesPerRow(pixel)
    var levels = [UInt8]()
    for row in 1...8 {
      for col in 1...12 {
        let offset = row * height / 9 * stride + col * width / 13 * 4
        levels.append(UInt8((Int(bytes[offset]) + 2 * Int(bytes[offset + 1]) + Int(bytes[offset + 2])) / 4))
      }
    }
    return levels
  }

  private func withSourceQueue(_ output: VirtualCameraSink, read: (CMSimpleQueue) throws -> Void) throws {
    var retained: Unmanaged<CMSimpleQueue>?
    let status = CMIOStreamCopyBufferQueue(output.source, { _, _, _ in }, nil, &retained)
    let queue = try XCTUnwrap(retained?.takeRetainedValue())
    defer {
      var ignored: Unmanaged<CMSimpleQueue>?
      CMIOStreamCopyBufferQueue(output.source, nil, nil, &ignored)
      _ = ignored?.takeRetainedValue()
    }
    XCTAssertEqual(status, noErr)
    guard CMIODeviceStartStream(output.device, output.source) == noErr else {
      return XCTFail("系统摄像头读端启动失败")
    }
    defer {
      CMIODeviceStopStream(output.device, output.source)
      while let pointer = CMSimpleQueueDequeue(queue) {
        Unmanaged<CMSampleBuffer>.fromOpaque(pointer).release()
      }
    }

    try read(queue)
  }

  private func colorFrame(_ color: UInt32) throws -> CVPixelBuffer {
    var pixel: CVPixelBuffer?
    let attributes = [kCVPixelBufferIOSurfacePropertiesKey as String: [:]] as CFDictionary
    XCTAssertEqual(CVPixelBufferCreate(nil, AnyDeckCameraContract.width, AnyDeckCameraContract.height,
      kCVPixelFormatType_32BGRA, attributes, &pixel), kCVReturnSuccess)
    let image = try XCTUnwrap(pixel)
    CVPixelBufferLockBaseAddress(image, [])
    defer { CVPixelBufferUnlockBaseAddress(image, []) }
    let bytes = try XCTUnwrap(CVPixelBufferGetBaseAddress(image)).assumingMemoryBound(to: UInt32.self)
    bytes.initialize(repeating: color, count: CVPixelBufferGetBytesPerRow(image) * CVPixelBufferGetHeight(image) / 4)
    return image
  }
}
