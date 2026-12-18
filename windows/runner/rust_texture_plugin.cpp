// Rust 提供只读 RGBA 租约，Flutter 消费完后释放；不同窗口不共享 textureId。
#include "rust_texture_plugin.h"

#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>
#include <windows.h>

#include <cstring>
#include <map>
#include <memory>
#include <optional>
#include <set>

namespace {
using Value = flutter::EncodableValue;
using Channel = flutter::MethodChannel<Value>;
using Texture = flutter::TextureVariant;
using Notify = void (*)(uintptr_t, int64_t);

template <class Fn>
Fn Symbol(HMODULE module, const char* name) {
  const FARPROC proc = GetProcAddress(module, name);
  Fn function = nullptr;
  static_assert(sizeof(function) == sizeof(proc));
  std::memcpy(&function, &proc, sizeof(proc));
  return function;
}

// Dart 用安装目录绝对路径加载 DLL，原生只连接已加载的同一份会话表。
struct Bridge {
  using Listen = bool (*)(uint64_t, Notify, uintptr_t, int64_t);
  using Acquire = const void* (*)(uint64_t, const uint8_t**, size_t*, size_t*);
  using Drop = void (*)(const void*);
  using Release = void (*)(uint64_t);
  Listen listen = nullptr;
  Acquire acquire = nullptr;
  Drop drop = nullptr;
  Release release = nullptr;

  bool Bind() {
    if (release) return true;
    HMODULE module = GetModuleHandleW(L"anydeck_device_bridge.dll");
    if (!module) return false;
    listen = Symbol<Listen>(module, "anydeck_windows_listen");
    acquire = Symbol<Acquire>(module, "anydeck_windows_acquire");
    drop = Symbol<Drop>(module, "anydeck_windows_drop_frame");
    if (!listen || !acquire || !drop) return false;
    release = Symbol<Release>(module, "anydeck_release");
    return release != nullptr;
  }
};

struct Lease {
  FlutterDesktopPixelBuffer buffer{};
  const void* pixels = nullptr;
  Bridge::Drop drop = nullptr;

  static const FlutterDesktopPixelBuffer* Read(const Bridge& api, uint64_t handle) {
    auto lease = std::make_unique<Lease>();
    auto& buffer = lease->buffer;
    lease->pixels = api.acquire(handle, &buffer.buffer, &buffer.width, &buffer.height);
    if (!lease->pixels) return nullptr;
    lease->drop = api.drop;
    buffer.release_callback = [](void* context) {
      std::unique_ptr<Lease> current(static_cast<Lease*>(context));
      current->drop(current->pixels);
    };
    buffer.release_context = lease.release();
    return &buffer;
  }
};

void OnFrame(uintptr_t context, int64_t id) {
  reinterpret_cast<flutter::TextureRegistrar*>(context)->MarkTextureFrameAvailable(id);
}

std::optional<int64_t> Argument(const Value* args, const char* name) {
  const auto* map = args ? std::get_if<flutter::EncodableMap>(args) : nullptr;
  if (!map) return std::nullopt;
  auto it = map->find(Value(name));
  if (it == map->end()) return std::nullopt;
  return it->second.TryGetLongValue();
}

class RustTextures final : public flutter::Plugin {
 public:
  explicit RustTextures(flutter::PluginRegistrarWindows* registrar)
      : textures_(registrar->texture_registrar()),
        channel_(registrar->messenger(), "anydeck/rust_texture",
                 &flutter::StandardMethodCodec::GetInstance()) {
    channel_.SetMethodCallHandler(
        [this](const auto& call, auto result) {
          Handle(call, std::move(result));
        });
  }

  ~RustTextures() override {
    channel_.SetMethodCallHandler(nullptr);
    while (!entries_.empty()) Remove(entries_.begin()->first);
    for (auto handle : tracked_) api_.release(handle);
  }

 private:
  struct Entry {
    uint64_t handle;
    std::shared_ptr<Texture> texture;
  };

  void Remove(int64_t id) {
    auto item = entries_.find(id);
    if (item == entries_.end()) return;
    api_.listen(item->second.handle, nullptr, reinterpret_cast<uintptr_t>(textures_), id);
    auto texture = std::move(item->second.texture);
    entries_.erase(item);
    // 引擎确认解除注册后才能释放可能仍被光栅线程访问的对象。
    textures_->UnregisterTexture(id, [texture]() { (void)texture; });
  }

  void Handle(const flutter::MethodCall<Value>& call,
              std::unique_ptr<flutter::MethodResult<Value>> result) {
    const auto& method = call.method_name();
    if (!api_.Bind()) {
      result->Error("bridge_unavailable");
      return;
    }
    if (method == "probe") {
      result->Success(Value(textures_ != nullptr));
      return;
    }
    // 快门只能访问当前引擎已注册的画面，像素通过 Rust 租约留在进程内。
    if (method == "cameraFrameHandle") {
      const auto id = Argument(call.arguments(), "textureId");
      auto entry = id ? entries_.find(*id) : entries_.end();
      if (entry == entries_.end()) {
        result->Error("cameraPhotoNoFrame");
      } else {
        result->Success(Value(static_cast<int64_t>(entry->second.handle)));
      }
      return;
    }
    if (method == "unregister") {
      const auto id = Argument(call.arguments(), "textureId");
      if (id) Remove(*id);
      result->Success();
      return;
    }
    const auto raw = Argument(call.arguments(), "handle");
    if (!raw || *raw <= 0) {
      result->Error("invalid_handle");
      return;
    }
    const auto handle = static_cast<uint64_t>(*raw);
    if (method == "track") {
      tracked_.insert(handle);
    } else if (method == "untrack") {
      tracked_.erase(handle);
    } else if (method == "register" &&
               (tracked_.count(handle) || handle >= (1ULL << 48))) {
      const auto api = api_;
      auto texture = std::make_shared<Texture>(
          flutter::PixelBufferTexture([api, handle](size_t, size_t) {
            return Lease::Read(api, handle);
          }));
      const int64_t id = textures_->RegisterTexture(texture.get());
      if (id < 0) {
        result->Error("texture_registration_failed");
        return;
      }
      if (!api_.listen(handle, OnFrame, reinterpret_cast<uintptr_t>(textures_), id)) {
        textures_->UnregisterTexture(id, [texture]() { (void)texture; });
        result->Error("inactive_session");
        return;
      }
      entries_.emplace(id, Entry{handle, texture});
      textures_->MarkTextureFrameAvailable(id);
      result->Success(Value(id));
      return;
    } else {
      result->NotImplemented();
      return;
    }
    result->Success();
  }

  flutter::TextureRegistrar* textures_;
  Channel channel_;
  Bridge api_;
  std::map<int64_t, Entry> entries_;
  std::set<uint64_t> tracked_;
};
}  // namespace

void RegisterRustTextures(flutter::FlutterEngine* engine) {
  auto* registrar = flutter::PluginRegistrarManager::GetInstance()
      ->GetRegistrar<flutter::PluginRegistrarWindows>(
          engine->GetRegistrarForPlugin("AnyDeckRustTextures"));
  registrar->AddPlugin(std::make_unique<RustTextures>(registrar));
}
