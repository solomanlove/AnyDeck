// 每个 Flutter 引擎单独注册纹理和会话清理回调。
#ifndef RUNNER_RUST_TEXTURE_PLUGIN_H_
#define RUNNER_RUST_TEXTURE_PLUGIN_H_

#include <flutter/flutter_engine.h>

void RegisterRustTextures(flutter::FlutterEngine* engine);

#endif
