// Windows 与 Linux 快门只传递句柄，冻结当前帧并在独立 Isolate 完成旋转与 JPEG 编码。
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:image/image.dart' as img;

import 'rust_device_bridge.dart';
import 'scrcpy_camera_options.dart';

/// 纹理被注销或取不到画面时返回 null，保存异常交给相机控制器处理。
Future<String?> saveWindowsCameraPhoto(
  int handle,
  String directory,
  bool front,
) async {
  final library = RustDeviceBridge.instance.library;
  final acquire = library
      .lookupFunction<
        Pointer<Void> Function(
          Uint64,
          Pointer<Pointer<Uint8>>,
          Pointer<UintPtr>,
          Pointer<UintPtr>,
        ),
        Pointer<Void> Function(
          int,
          Pointer<Pointer<Uint8>>,
          Pointer<UintPtr>,
          Pointer<UintPtr>,
        )
      >('anydeck_windows_acquire');
  final release = library
      .lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('anydeck_windows_drop_frame');
  final pixels = calloc<Pointer<Uint8>>();
  final size = calloc<UintPtr>(2);
  Pointer<Void> lease = nullptr;
  try {
    lease = acquire(handle, pixels, size, size + 1);
    if (lease == nullptr) return null;
    // 只把不可变的地址和尺寸传入工作线程。预览关闭也不会提前释放租约。
    final address = pixels.value.address;
    final width = size[0], height = size[1];
    return await _saveSnapshot(address, width, height, directory, front);
  } finally {
    if (lease != nullptr) release(lease);
    calloc.free(pixels);
    calloc.free(size);
  }
}

/// GTK 纹理的宽高是 uint32_t，Windows 使用 size_t，不能混用 FFI 签名。
/// 与预览共用只读帧，在编码工作线程完成后再交还 Rust。
Future<String?> saveLinuxCameraPhoto(
  int handle,
  String directory,
  bool front,
) async {
  final library = RustDeviceBridge.instance.library;
  final acquire = library.lookupFunction<
    Pointer<Void> Function(Uint64, Pointer<Pointer<Uint8>>, Pointer<Uint32>, Pointer<Uint32>),
    Pointer<Void> Function(int, Pointer<Pointer<Uint8>>, Pointer<Uint32>, Pointer<Uint32>)
  >('anydeck_acquire_rgba');
  final release = library.lookupFunction<
    Void Function(Pointer<Void>), void Function(Pointer<Void>)
  >('anydeck_release_rgba');
  final pixels = calloc<Pointer<Uint8>>();
  final size = calloc<Uint32>(2);
  Pointer<Void> lease = nullptr;
  try {
    lease = acquire(handle, pixels, size, size + 1);
    if (lease == nullptr) return null;
    return await _saveSnapshot(pixels.value.address, size[0], size[1], directory, front);
  } finally {
    if (lease != nullptr) release(lease);
    calloc.free(pixels);
    calloc.free(size);
  }
}

Future<String> _saveSnapshot(
  int address,
  int width,
  int height,
  String directory,
  bool front,
) => Isolate.run(() async {
  final data = Pointer<Uint8>.fromAddress(address)
      .asTypedList(width * height * 4);
  final bytes = encodeWindowsCameraPhoto(data, width, height, front);
  final folder = await Directory(directory).create(recursive: true);
  final name =
      'photo_${front ? "front" : "back"}_${DateTime.now().microsecondsSinceEpoch}_${Random.secure().nextInt(1 << 32)}.jpg';
  final output = File('${folder.path}/$name');
  await output.create(exclusive: true);
  try {
    await output.writeAsBytes(bytes, flush: true);
    return output.path;
  } catch (_) {
    if (await output.exists()) await output.delete();
    rethrow;
  }
});

/// 与 Flutter 预览采用一致的镜头旋转方向，保持原始有效像素。
Uint8List encodeWindowsCameraPhoto(
  Uint8List rgba,
  int width,
  int height,
  bool front,
) {
  if (width <= 0 || height <= 0 || rgba.length != width * height * 4) {
    throw const FormatException('Invalid RGBA frame');
  }
  final image = img.Image.fromBytes(
    width: width,
    height: height,
    bytes: rgba.buffer,
    bytesOffset: rgba.offsetInBytes,
    numChannels: 4,
    order: img.ChannelOrder.rgba,
  );
  final turns = ScrcpyCameraOptions.previewQuarterTurns(front: front);
  return img.encodeJpg(img.copyRotate(image, angle: turns * 90), quality: 92);
}
