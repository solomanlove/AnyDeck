import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'virtual_camera_controller.dart';
import 'windows_camera.dart';

/// 系统输出的纹理和实际像素宽高。Dart 只负责等比布局，像素始终在原生层。
typedef VirtualCameraPreviewFrame = ({int textureId, int width, int height});

int _nextPreviewClient = 0;

/// 一个可见设备面板对应一个原生读端租约。页面退出或启动超时后按同一个令牌释放。
final virtualCameraOutputPreviewProvider = FutureProvider.autoDispose
    .family<VirtualCameraPreviewFrame, String>((ref, deviceId) async {
      if (Platform.isWindows) {
        ref.watch(virtualCameraProvider.select((s) => (s.deviceId, s.front)));
        return WindowsCamera.instance.preview(deviceId);
      }
      final channel = ref.watch(virtualCameraChannelProvider);
      final client = ++_nextPreviewClient;
      final end = Completer<Map<Object?, Object?>?>();
      final deadline = Timer(const Duration(seconds: 5), () {
        end.completeError(TimeoutException('openOutputPreview'));
      });
      var closed = false;
      void close() {
        if (closed) return;
        closed = true;
        unawaited(
          channel
              .invokeMethod<void>('closeOutputPreview', {'client': client})
              .catchError((Object _) {}),
        );
      }

      ref.onDispose(() {
        deadline.cancel();
        close();
        if (!end.isCompleted) end.complete(null);
      });
      try {
        final value = await Future.any([
          channel.invokeMapMethod<Object?, Object?>('openOutputPreview', {
            'deviceId': deviceId,
            'client': client,
          }),
          end.future,
        ]);
        if (value
            case {
              'textureId': final int texture,
              'width': final int w,
              'height': final int h,
            }
            when texture >= 0 && w > 0 && h > 0) {
          return (textureId: texture, width: w, height: h);
        }
        throw StateError('Invalid camera preview texture');
      } catch (_) {
        close();
        rethrow;
      } finally {
        deadline.cancel();
      }
    }, retry: (_, _) => null);
