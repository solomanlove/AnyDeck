import AVFoundation
import Foundation

/// 直接驱动生产采集委托的结束回调，验证可播放文件上报和失败文件过滤。
@main
struct IosRecordingSavedTest {
  static func main() {
    let capture = IosUsbCapture()
    let output = AVCaptureMovieFileOutput()
    var delivered: [String] = []
    capture.onRecordingSaved = { delivered.append($0) }
    let failed = NSError(domain: AVFoundationErrorDomain, code: -1)
    let playable = NSError(domain: AVFoundationErrorDomain, code: -2,
      userInfo: [AVErrorRecordingSuccessfullyFinishedKey: true])
    let samples: [(String, Error?)] = [("failed", failed), ("complete", nil), ("playable", playable)]
    for (name, error) in samples {
      capture.fileOutput(output, didFinishRecordingTo: URL(fileURLWithPath: "/tmp/\(name).mov"),
        from: [], error: error)
    }
    let deadline = Date().addingTimeInterval(3)
    while delivered.count < 2 && Date() < deadline {
      RunLoop.main.run(until: Date().addingTimeInterval(0.01))
    }
    precondition(delivered == ["/tmp/complete.mov", "/tmp/playable.mov"])
    print("USB 录屏完成回调通过")
  }
}
