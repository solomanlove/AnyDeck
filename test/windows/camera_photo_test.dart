// 合成左右双色帧，验证前后镜头保存方向和字节范围，不启动摄像头。
import 'dart:typed_data';

import 'package:any_deck/core/scrcpy/windows_camera_photo.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  for (final front in [true, false]) {
    test('Windows JPEG 保留画幅并匹配预览旋转 front=$front', () {
      final original = Uint8List(32 * 16 * 4 + 16);
      final rgba = Uint8List.sublistView(original, 16);
      for (var i = 0; i < 32 * 16; i++) {
        rgba[i * 4 + (i % 32 < 16 ? 0 : 2)] = 255;
        rgba[i * 4 + 3] = 255;
      }
      final jpeg = encodeWindowsCameraPhoto(rgba, 32, 16, front);
      final decoded = img.decodeJpg(jpeg)!;
      expect((decoded.width, decoded.height), (16, 32));
      final top = decoded.getPixel(8, 5);
      final bottom = decoded.getPixel(8, 26);
      expect(top.b > top.r, front);
      expect(bottom.r > bottom.b, front);
    });
  }
  test('无效帧被拒绝，不产生空照片', () {
    expect(
      () => encodeWindowsCameraPhoto(Uint8List(7), 2, 1, false),
      throwsFormatException,
    );
  });
}
