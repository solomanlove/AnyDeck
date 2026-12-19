// 只加载安装目录内且与机器级 DirectShow 注册路径一致的 AnyDeck 过滤器。
#include <windows.h>
#include <cwchar>
#include <memory>
#include <new>
#include <string>

namespace {
std::wstring CameraPath() {
  wchar_t path[MAX_PATH]{};
  DWORD bytes = sizeof(path);
  constexpr auto key = L"SOFTWARE\\Classes\\CLSID\\{6F32D654-E4B0-426A-9571-358EB472BC9E}\\InprocServer32";
  if (RegGetValueW(HKEY_LOCAL_MACHINE, key, nullptr, RRF_RT_REG_SZ, nullptr,
                   path, &bytes) != ERROR_SUCCESS) return {};
  wchar_t exe[MAX_PATH]{};
  DWORD length = GetModuleFileNameW(nullptr, exe, MAX_PATH);
  if (!length || length >= MAX_PATH) return {};
  auto* slash = wcsrchr(exe, L'\\');
  if (!slash) return {};
  std::wstring expected(exe, slash + 1);
  expected += L"AnyDeckCamera.dll";
  if (_wcsicmp(expected.c_str(), path) || GetFileAttributesW(path) == INVALID_FILE_ATTRIBUTES)
    return {};
  return expected;
}

struct Camera {
  HMODULE dll = nullptr;
  void* source = nullptr;
  void (*destroy)(void*) = nullptr;
  void (*send)(void*, const void*) = nullptr;
  bool (*connected)(void*) = nullptr;
  ~Camera() {
    if (source) destroy(source);
    if (dll) FreeLibrary(dll);
  }
};
}

extern "C" bool win_camera_ready() { return !CameraPath().empty(); }
extern "C" void* win_camera_open() {
  const auto path = CameraPath();
  if (path.empty()) return nullptr;
  auto camera = std::make_unique<Camera>();
  auto dll = camera->dll = LoadLibraryExW(path.c_str(), nullptr,
      LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32);
  if (!dll) return nullptr;
  auto create = reinterpret_cast<void*(*)(int,int,float)>(GetProcAddress(dll, "scCreateCamera"));
  camera->destroy = reinterpret_cast<decltype(camera->destroy)>(GetProcAddress(dll, "scDeleteCamera"));
  camera->send = reinterpret_cast<decltype(camera->send)>(GetProcAddress(dll, "scSendFrame"));
  camera->connected = reinterpret_cast<decltype(camera->connected)>(GetProcAddress(dll, "scIsConnected"));
  if (!create || !camera->destroy || !camera->send || !camera->connected) return nullptr;
  // 解码线程按手机的实时帧率推送，禁止发送端额外休眠。
  camera->source = create(1280, 720, 0.0f);
  return camera->source ? camera.release() : nullptr;
}
extern "C" bool win_camera_send(Camera* camera, const unsigned char* data) {
  camera->send(camera->source, data);
  return camera->connected(camera->source);
}
extern "C" void win_camera_close(Camera* camera) { delete camera; }
