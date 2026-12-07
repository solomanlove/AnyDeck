import CoreMediaIO
import CoreVideo
import XCTest
@testable import AnyDeck

/// 使用明确指定的签名和视频来源验证系统扩展。真机用例仅在使用者单独启用后运行。
final class RunnerTests: XCTestCase {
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
