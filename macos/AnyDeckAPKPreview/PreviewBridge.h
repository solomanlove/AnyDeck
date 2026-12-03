// Quick Look 只传入用户选中的本地路径；返回的 JSON 由 Rust 负责释放。
#ifndef ANYDECK_APK_PREVIEW_BRIDGE_H
#define ANYDECK_APK_PREVIEW_BRIDGE_H
#include <stdbool.h>

char * _Nonnull anydeck_apk_preview_json(const char * _Nullable path,
    bool (* _Nonnull stopped)(const void * _Nonnull), const void * _Nonnull context);
void anydeck_apk_preview_free(char * _Nonnull json);
#endif
