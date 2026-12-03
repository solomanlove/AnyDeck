import CoreImage
import CoreVideo
import Foundation
import ImageIO

/// 将快门按下时保留的解码帧按预览方向写成 JPEG，调用方在后台队列执行。
enum CameraPhotoWriter {
  private static let context = CIContext(options: [.cacheIntermediates: false])
  private static let orientations: [CGImagePropertyOrientation] = [.up, .right, .down, .left]

  static func save(_ pixel: CVPixelBuffer, directory: URL, front: Bool, quarterTurns: Int) throws -> URL {
    guard orientations.indices.contains(quarterTurns) else { throw CocoaError(.coderInvalidValue) }
    let image = CIImage(cvPixelBuffer: pixel).oriented(orientations[quarterTurns])
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    let quality = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
    guard let jpeg = context.jpegRepresentation(of: image, colorSpace: colorSpace, options: [quality: 0.92]) else {
      throw CocoaError(.fileWriteUnknown)
    }
    let lens = front ? "front" : "back"
    let timestamp = Int64(Date().timeIntervalSince1970 * 1000)
    let filename = "photo_\(lens)_\(timestamp)_\(UUID().uuidString).jpg"
    let file = directory.appendingPathComponent(filename)
    // 独立文件名支持多窗口同时拍照，原子写入成功后才向界面返回路径。
    try jpeg.write(to: file, options: .atomic)
    return file
  }
}
