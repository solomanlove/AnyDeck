// 固定环境变量，不依赖本机 SDK。
import 'package:any_deck/core/process/windows_device_tools.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Windows 识别 Go 别名、SDK 和带空格的 DevEco 路径', () {
    const env = {
      'GOBIN': 'C:/Go 工具',
      'DEVECO_STUDIO_HOME': 'C:/IDE 工具',
      'OHOS_SDK_HOME': 'D:/Sdk',
    };
    expect(windowsDeviceTools('ios', env), [
      'C:/Go 工具/ios.exe',
      'C:/Go 工具/go-ios.exe',
    ]);
    expect(
      windowsDeviceTools('hdc', env),
      containsAll([
        'D:/Sdk/toolchains/hdc.exe',
        'C:/IDE 工具/sdk/default/openharmony/toolchains/hdc.exe',
      ]),
    );
    expect(windowsDeviceTools('adb', env), isEmpty);
    expect(
      windowsDeviceTools('ios', const {'IOS_PATH': 'relative.exe'}),
      isEmpty,
    );
  });
}
