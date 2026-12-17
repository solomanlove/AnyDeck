#pragma once

#include <flutter_linux/flutter_linux.h>

// 为每个 Flutter Engine 单独注册投屏纹理和会话释放回调。
void register_rust_texture(FlPluginRegistry* registry);
