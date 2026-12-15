import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show KeyEventResult, debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/app_providers.dart';
import '../../../core/scrcpy/embedded_scrcpy_service.dart';
import '../../../core/scrcpy/scrcpy_keycode_helper.dart';
import '../whiteboard/mirror_whiteboard_controller.dart';

/// 输入失败或需用户手动粘贴时的本地化提示。正常输入不显示提示。
enum MirrorInputNotice {
  empty('clipboardEmpty'),
  readFailed('mirrorClipboardReadFailed'),
  tooLarge('mirrorClipboardTooLarge'),
  failed('mirrorTextInputFailed'),
  manualPaste('mirrorPasteManually');

  const MirrorInputNotice(this.key);
  final String key;
}

/// 绑定当前投屏设备。键盘、输入法和工具栏粘贴共用同一套平台路由。
class MirrorInputController {
  const MirrorInputController(
    this._ref,
    this.deviceId, {
    this.isHarmony = false,
    this.isIos = false,
    this.whiteboard,
  });

  final WidgetRef _ref;
  final String deviceId;
  final bool isHarmony;
  final bool isIos;
  final MirrorWhiteboardController? whiteboard;

  bool get blocked => whiteboard?.active ?? false;

  /// 触控与键盘控制报文沿用各自的投屏会话，白板绘制时阻断设备输入。
  Future<bool> sendControl(Uint8List message, {String? tag}) async {
    if (blocked) return false;
    final success = isHarmony
        ? await _ref
              .read(harmonyMirrorServiceProvider)
              .sendControl(deviceId: deviceId, controlMessage: message)
        : await _ref
              .read(embeddedScrcpyServiceProvider)
              .sendControl(deviceId: deviceId, controlMessage: message);
    if (tag != null) {
      debugPrint('[EmbeddedScrcpy] sendControl $tag success = $success');
    }
    return success;
  }

  /// 关闭输入法同步后，Android 直接转发物理键，保留英文输入和组合键。
  KeyEventResult sendKey(KeyEvent event, {bool syncInput = true}) {
    final key = event.logicalKey;
    final code = ScrcpyKeycodeHelper.getAndroidKeycode(key);
    final keyboard = HardwareKeyboard.instance;
    final forwardKey =
        (!syncInput && !isHarmony) ||
        ScrcpyKeycodeHelper.isControlKey(key) ||
        keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed;
    if (code == null || !forwardKey) return KeyEventResult.ignored;
    final message = ScrcpyKeycodeHelper.serializeKeyCodeEvent(
      action: event is KeyUpEvent ? 1 : (event is KeyRepeatEvent ? 2 : 0),
      keycode: code,
      repeat: event is KeyRepeatEvent ? 1 : 0,
      metaState: ScrcpyKeycodeHelper.getAndroidMetaState(event),
    );
    sendControl(message, tag: 'KeyCode');
    return KeyEventResult.handled;
  }

  /// 鸿蒙控制通道不支持字母键码，关闭同步后仅接受物理按键的可打印 ASCII。
  String? harmonyKeyText(KeyEvent event) {
    final character = event.character;
    if (!isHarmony || event is KeyUpEvent || character == null) return null;
    return character.length == 1 && ScrcpyKeycodeHelper.canInjectText(character)
        ? character
        : null;
  }

  /// 仅在用户主动粘贴时读取电脑剪贴板，读取期间失焦或换设备则放弃。
  Future<MirrorInputNotice?> paste({required bool Function() isCurrent}) async {
    if (blocked) return null;
    final String? text;
    try {
      text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    } catch (_) {
      return MirrorInputNotice.readFailed;
    }
    if (!isCurrent() || blocked) return null;
    if (text == null || text.isEmpty) return MirrorInputNotice.empty;
    return sendText(text);
  }

  /// 只接收已提交的文本。保留整段空白、标点及 Emoji，不向日志写入正文。
  Future<MirrorInputNotice?> sendText(String text) async {
    if (blocked || text.isEmpty) return null;
    try {
      if (isIos) {
        final ok = await _ref
            .read(iosControlProvider(deviceId).notifier)
            .perform('text', {'text': text});
        return ok ? null : MirrorInputNotice.failed;
      }
      if (isHarmony) {
        // HOScrcpy 的 type 9 用于通知栏，文本必须走已有 HDC 输入通道。
        final result = await _ref
            .read(hdcServiceProvider)
            .inputText(deviceId, text);
        return result.isSuccess ? null : MirrorInputNotice.failed;
      }
      if (ScrcpyKeycodeHelper.canInjectText(text)) {
        final ok = await sendControl(
          ScrcpyKeycodeHelper.serializeTextEvent(text),
        );
        return ok ? null : MirrorInputNotice.failed;
      }

      // scrcpy 4.0 在 API 24 起支持粘贴键。子窗口可能还没有 SDK 缓存，
      // 此时由 server 自行判断，不在每次选词时请求 ADB。
      final sdk = _ref.read(deviceSdkVersionProvider(deviceId));
      final manual = sdk != null && sdk > 0 && sdk < 24;
      final Uint8List message;
      try {
        message = ScrcpyKeycodeHelper.serializeSetClipboard(
          text,
          paste: !manual,
        );
      } on ArgumentError {
        return MirrorInputNotice.tooLarge;
      }
      if (!await sendControl(message)) return MirrorInputNotice.failed;
      return manual ? MirrorInputNotice.manualPaste : null;
    } catch (_) {
      return MirrorInputNotice.failed;
    }
  }
}
