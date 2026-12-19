// Linux 投屏纹理。Rust 持有解码会话，GTK 只在新帧到达时通知 Flutter。
#include "rust_texture.h"

#include <map>
#include <set>

extern "C" {
uint64_t anydeck_decoded_frames(uint64_t handle);
const void* anydeck_acquire_rgba(uint64_t handle, const uint8_t** pixels,
                                uint32_t* width, uint32_t* height);
void anydeck_release_rgba(const void* frame);
void anydeck_release(uint64_t handle);
}

namespace {
struct MirrorTexture {
  FlPixelBufferTexture parent;
  uint64_t handle;
  uint64_t notified;
  const void* pixels;
};

struct MirrorTextureClass {
  FlPixelBufferTextureClass parent;
};

G_DEFINE_TYPE(MirrorTexture, mirror_texture, fl_pixel_buffer_texture_get_type())

// Flutter 在回调返回后上传 RGBA，不能在回调结束时提前释放。
gboolean copy_pixels(FlPixelBufferTexture* texture, const uint8_t** buffer,
                     uint32_t* width, uint32_t* height, GError** error) {
  auto* self = reinterpret_cast<MirrorTexture*>(texture);
  const void* pixels = anydeck_acquire_rgba(self->handle, buffer, width, height);
  if (!pixels) {
    g_set_error_literal(error, G_IO_ERROR, G_IO_ERROR_CLOSED, "Frame unavailable");
    return FALSE;
  }
  anydeck_release_rgba(self->pixels);
  self->pixels = pixels;
  return TRUE;
}

void mirror_texture_class_init(MirrorTextureClass* klass) {
  FL_PIXEL_BUFFER_TEXTURE_CLASS(klass)->copy_pixels = copy_pixels;
  G_OBJECT_CLASS(klass)->finalize = [](GObject* object) {
    anydeck_release_rgba(reinterpret_cast<MirrorTexture*>(object)->pixels);
    G_OBJECT_CLASS(mirror_texture_parent_class)->finalize(object);
  };
}

void mirror_texture_init(MirrorTexture* self) {}

// 每个引擎独立跟踪句柄，关闭子窗口时不影响其他窗口。
struct TextureState {
  FlTextureRegistrar* registrar;
  std::set<uint64_t> handles;
  std::map<int64_t, MirrorTexture*> textures;
  guint timer = 0;

  explicit TextureState(FlTextureRegistrar* source)
      : registrar(FL_TEXTURE_REGISTRAR(g_object_ref(source))) {}

  void remove(int64_t id) {
    auto found = textures.find(id);
    if (found == textures.end()) return;
    auto* texture = found->second;
    textures.erase(found);
    fl_texture_registrar_unregister_texture(registrar, FL_TEXTURE(texture));
    g_object_unref(texture);
    if (textures.empty() && timer) {
      g_source_remove(timer);
      timer = 0;
    }
  }

  ~TextureState() {
    while (!textures.empty()) remove(textures.begin()->first);
    for (auto handle : handles) anydeck_release(handle);
    g_object_unref(registrar);
  }

  static gboolean update(gpointer data) {
    auto* state = static_cast<TextureState*>(data);
    for (auto& entry : state->textures) {
      auto* texture = entry.second;
      auto count = anydeck_decoded_frames(texture->handle);
      if (count > texture->notified &&
          fl_texture_registrar_mark_texture_frame_available(
              state->registrar, FL_TEXTURE(texture))) {
        texture->notified = count;
      }
    }
    return G_SOURCE_CONTINUE;
  }
};

void on_call(FlMethodChannel*, FlMethodCall* call, gpointer data) {
  auto* state = static_cast<TextureState*>(data);
  auto* method = fl_method_call_get_name(call);
  auto* args = fl_method_call_get_args(call);
  // 诊断只确认当前引擎有纹理注册器，不创建会话或启动设备。
  if (g_str_equal(method, "probe")) {
    g_autoptr(FlValue) ready = fl_value_new_bool(state->registrar != nullptr);
    fl_method_call_respond_success(call, ready, nullptr);
    return;
  }
  bool photo = g_str_equal(method, "cameraFrameHandle");
  bool remove = g_str_equal(method, "unregister");
  auto* value = args && fl_value_get_type(args) == FL_VALUE_TYPE_MAP
      ? fl_value_lookup_string(args, (remove || photo) ? "textureId" : "handle")
      : nullptr;
  if (!value || fl_value_get_type(value) != FL_VALUE_TYPE_INT ||
      fl_value_get_int(value) <= 0) {
    fl_method_call_respond_error(call, "INVALID_ARGUMENT", "Invalid handle",
                                 nullptr, nullptr);
    return;
  }
  int64_t id = fl_value_get_int(value);
  if (g_str_equal(method, "track")) {
    state->handles.insert(id);
  } else if (g_str_equal(method, "untrack")) {
    state->handles.erase(id);
  } else if (photo) {
    // 只允许从本引擎仍注册的纹理取帧。
    const auto item = state->textures.find(id);
    if (item == state->textures.end() || !state->handles.count(item->second->handle)) {
      fl_method_call_respond_error(call, "cameraPhotoNoFrame", "No active texture",
                                   nullptr, nullptr);
      return;
    }
    g_autoptr(FlValue) result = fl_value_new_int(item->second->handle);
    fl_method_call_respond_success(call, result, nullptr);
    return;
  } else if (remove) {
    state->remove(id);
  } else if (g_str_equal(method, "register") && state->handles.count(id)) {
    auto* texture = static_cast<MirrorTexture*>(
        g_object_new(mirror_texture_get_type(), nullptr));
    texture->handle = id;
    if (!fl_texture_registrar_register_texture(state->registrar,
                                               FL_TEXTURE(texture))) {
      g_object_unref(texture);
      fl_method_call_respond_error(call, "REGISTER_FAILED", "Texture unavailable",
                                   nullptr, nullptr);
      return;
    }
    auto texture_id = fl_texture_get_id(FL_TEXTURE(texture));
    state->textures.emplace(texture_id, texture);
    if (!state->timer) state->timer = g_timeout_add(16, TextureState::update, state);
    g_autoptr(FlValue) result = fl_value_new_int(texture_id);
    fl_method_call_respond_success(call, result, nullptr);
    return;
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  fl_method_call_respond_success(call, nullptr, nullptr);
}
}  // namespace

void register_rust_texture(FlPluginRegistry* registry) {
  g_autoptr(FlPluginRegistrar) registrar =
      fl_plugin_registry_get_registrar_for_plugin(registry, "AnyDeckRustTexture");
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_autoptr(FlMethodChannel) channel = fl_method_channel_new(
      fl_plugin_registrar_get_messenger(registrar), "anydeck/rust_texture",
      FL_METHOD_CODEC(codec));
  auto* state = new TextureState(fl_plugin_registrar_get_texture_registrar(registrar));
  fl_method_channel_set_method_call_handler(channel, on_call, state, [](gpointer data) {
    delete static_cast<TextureState*>(data);
  });
}
