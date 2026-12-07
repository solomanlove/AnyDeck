import CoreMediaIO
import CoreVideo
import XCTest
@testable import AnyDeck

/// 在实际签名的主应用中验证系统扩展，只向空闲的 AnyDeck Camera 发送合成色帧。
final class RunnerTests: XCTestCase {
  func testInstalledCameraDeliversChangingFrames() throws {
    try XCTSkipUnless(ProcessInfo.processInfo.environment["ANYDECK_CAMERA_LIVE_TEST"] == "1",
                      "需显式启用已安装扩展的专项测试")
    let output = VirtualCameraSink()
    guard output.discover() else { return XCTFail("未发现 AnyDeck Camera") }
    try XCTSkipUnless(output.demand() == 0, "摄像头正在被其他应用使用")
    try output.open()
    defer { output.close() }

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
