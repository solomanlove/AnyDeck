/// Flutter 在构建时从 --build-name 或 pubspec.yaml 注入当前安装包的版本。
const appBuildVersion = String.fromEnvironment('FLUTTER_BUILD_NAME');
