import CoreGraphics
import CoreVideo
import Foundation
import ImageIO

/// 用四个不同颜色的象限核对实际 JPEG 的像素方向及分辨率。
@main
struct CameraPhotoWriterTest {
  static func makeFrame() -> CVPixelBuffer {
    var buffer: CVPixelBuffer?
    let attrs = [kCVPixelBufferIOSurfacePropertiesKey as String: [:]] as CFDictionary
    precondition(CVPixelBufferCreate(nil, 96, 64, kCVPixelFormatType_32BGRA, attrs, &buffer) == kCVReturnSuccess)
    let pixel = buffer!
    CVPixelBufferLockBaseAddress(pixel, [])
    defer { CVPixelBufferUnlockBaseAddress(pixel, []) }
    let bytes = CVPixelBufferGetBaseAddress(pixel)!.assumingMemoryBound(to: UInt8.self)
    for y in 0..<64 {
      for x in 0..<96 {
        let i = y * CVPixelBufferGetBytesPerRow(pixel) + x * 4
        bytes[i] = y >= 32 && x < 48 ? 255 : 0
        bytes[i + 1] = x >= 48 ? 255 : 0
        bytes[i + 2] = (x < 48 && y < 32) || (x >= 48 && y >= 32) ? 255 : 0
        bytes[i + 3] = 255
      }
    }
    return pixel
  }

  static func checkColor(_ image: CGImage, x: Int, y: Int, rgb: [Int]) {
    let sample = image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1))!
    var bytes = [UInt8](repeating: 0, count: 4)
    bytes.withUnsafeMutableBytes { storage in
      let context = CGContext(data: storage.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                              bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
      context.draw(sample, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    }
    for c in rgb.indices { precondition(abs(Int(bytes[c]) - rgb[c]) < 20, "JPEG 方向或像素颜色错误") }
  }

  static func main() throws {
    let files = FileManager.default
    let directory = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try files.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: directory) }
    let frame = makeFrame()
    for front in [false, true] {
      let file = try CameraPhotoWriter.save(frame, directory: directory, front: front, quarterTurns: front ? 3 : 1)
      precondition(file.lastPathComponent.hasPrefix(front ? "photo_front_" : "photo_back_"))
      let source = CGImageSourceCreateWithURL(file as CFURL, nil)!
      precondition((CGImageSourceGetType(source) as String?) == "public.jpeg")
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
      precondition(image.width == 64 && image.height == 96)
      checkColor(image, x: 16, y: 24, rgb: front ? [0, 255, 0] : [0, 0, 255])
      checkColor(image, x: 48, y: 24, rgb: front ? [255, 255, 0] : [255, 0, 0])
      checkColor(image, x: 16, y: 72, rgb: front ? [255, 0, 0] : [255, 255, 0])
      checkColor(image, x: 48, y: 72, rgb: front ? [0, 0, 255] : [0, 255, 0])
    }
    _ = try CameraPhotoWriter.save(frame, directory: directory, front: true, quarterTurns: 3)
    let photos = try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
    precondition(photos.count == 3, "连拍应生成独立文件")
    // 已有文件不可作为目录，保存失败也应保留之前拍摄的照片。
    do {
      _ = try CameraPhotoWriter.save(frame, directory: photos[0], front: false, quarterTurns: 1)
      preconditionFailure("无效目录应报告写入失败")
    } catch {
      precondition(CGImageSourceCreateWithURL(photos[0] as CFURL, nil) != nil)
    }
    print("前后镜头 JPEG 的方向、像素、尺寸、连拍文件与写入失败验证通过")
  }
}
