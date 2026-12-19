// Windows 桌面偏好。只在用户操作时修改当前用户的登录项。
#include "desktop_settings.h"

#include <shellapi.h>
#include "utils.h"

namespace {
using Value = flutter::EncodableValue;
using Map = flutter::EncodableMap;
constexpr wchar_t kRun[] = L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
constexpr wchar_t kName[] = L"AnyDeck";

std::wstring Command() {
  wchar_t path[MAX_PATH]{};
  const DWORD length = GetModuleFileNameW(nullptr, path, MAX_PATH);
  if (!length || length + 2 >= MAX_PATH) return {};
  return std::wstring(L"\"") + path + L"\"";
}

// 区分当前安装、其他安装及系统禁止。禁止状态只读，交由系统设置恢复。
std::string Status(const std::wstring& command) {
  if (command.empty()) return "unavailable";
  wchar_t value[MAX_PATH]{};
  DWORD bytes = sizeof(value);
  const auto result = RegGetValueW(HKEY_CURRENT_USER, kRun, kName,
                                    RRF_RT_REG_SZ, nullptr, value, &bytes);
  if (result == ERROR_FILE_NOT_FOUND) return "disabled";
  if (result != ERROR_SUCCESS) return "unknown";
  if (_wcsicmp(command.c_str(), value) != 0) return "unavailable";
  BYTE approval[64]{};
  bytes = sizeof(approval);
  const auto state = RegGetValueW(
      HKEY_CURRENT_USER,
      L"Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\StartupApproved\\Run",
      kName, RRF_RT_REG_BINARY, nullptr, approval, &bytes);
  if (state == ERROR_FILE_NOT_FOUND) return "enabled";
  if (state != ERROR_SUCCESS || bytes < 4) return "unknown";
  if (approval[0] == 3 || approval[0] == 7) return "requiresApproval";
  return (approval[0] == 2 || approval[0] == 6) ? "enabled" : "unknown";
}

bool SetStartup(bool enabled) {
  const auto command = Command();
  const auto status = Status(command);
  if (status == "unavailable" || status == "unknown") return false;
  if (!enabled) {
    return status == "disabled" ||
           RegDeleteKeyValueW(HKEY_CURRENT_USER, kRun, kName) == ERROR_SUCCESS;
  }
  if (status != "disabled") return true;
  const DWORD size = static_cast<DWORD>((command.size() + 1) * sizeof(wchar_t));
  return RegSetKeyValueW(HKEY_CURRENT_USER, kRun, kName, REG_SZ,
                         command.c_str(), size) == ERROR_SUCCESS;
}

template <typename T>
T Field(const Map& data, const char* name) {
  auto entry = data.find(Value(name));
  if (entry == data.end()) return {};
  auto value = std::get_if<T>(&entry->second);
  return value ? *value : T{};
}
}  // namespace

DesktopSettings::DesktopSettings(HWND window, flutter::BinaryMessenger* messenger)
    : window_(window),
      startup_(messenger, "any_deck/autostart",
               &flutter::StandardMethodCodec::GetInstance()) {
  startup_.SetMethodCallHandler([this](const auto& call, auto result) {
    const auto& method = call.method_name();
    if (method == "status") {
      result->Success(Value(Status(Command())));
    } else if (method == "isEnabled") {
      result->Success(Value(Status(Command()) == "enabled"));
    } else if (method == "setEnabled") {
      const auto* value = std::get_if<bool>(call.arguments());
      result->Success(Value(value && SetStartup(*value)));
    } else if (method == "openSettings") {
      const auto opened = ShellExecuteW(window_, L"open", L"ms-settings:startupapps",
                                         nullptr, nullptr, SW_SHOWNORMAL);
      if (reinterpret_cast<INT_PTR>(opened) <= 32) {
        result->Error("settings_open_failed");
      } else {
        result->Success();
      }
    } else {
      result->NotImplemented();
    }
  });
}

DesktopSettings::~DesktopSettings() {
  startup_.SetMethodCallHandler(nullptr);
  if (id_) UnregisterHotKey(window_, id_);
}

bool DesktopSettings::Bind(const Value* arguments) {
  const auto* data = std::get_if<Map>(arguments);
  if (!data) return false;
  if (!Field<bool>(*data, "enabled")) {
    if (id_ && !UnregisterHotKey(window_, id_)) return false;
    id_ = 0;
    return true;
  }
  UINT modifiers = MOD_NOREPEAT;
  if (Field<bool>(*data, "control")) modifiers |= MOD_CONTROL;
  if (Field<bool>(*data, "alt")) modifiers |= MOD_ALT;
  if (Field<bool>(*data, "shift")) modifiers |= MOD_SHIFT;
  if (Field<bool>(*data, "meta")) modifiers |= MOD_WIN;
  if (!(modifiers & (MOD_CONTROL | MOD_ALT | MOD_WIN))) return false;
  auto key = static_cast<UINT>(Field<int32_t>(*data, "keyCode"));
  if (!key) {
    const auto text = Utf16FromUtf8(Field<std::string>(*data, "character"));
    if (text.size() != 1) return false;
    const SHORT mapped = VkKeyScanW(text.front());
    if (mapped == -1) return false;
    key = LOBYTE(mapped);
  }
  if (key > 0xfe || !key) return false;
  if (id_ && key == key_ && modifiers == modifiers_) return true;
  // 先用另一个 ID 申请，冲突时原来的热键仍然有效。
  const int next = id_ == 0x4ad1 ? 0x4ad2 : 0x4ad1;
  if (!RegisterHotKey(window_, next, modifiers, key)) return false;
  if (id_ && !UnregisterHotKey(window_, id_)) {
    UnregisterHotKey(window_, next);
    return false;
  }
  id_ = next;
  modifiers_ = modifiers;
  key_ = key;
  return true;
}

bool DesktopSettings::OnHotKey(WPARAM id) const {
  if (!id_ || id != static_cast<WPARAM>(id_)) return false;
  if (IsWindowVisible(window_) && !IsIconic(window_) &&
      GetForegroundWindow() == window_) {
    ShowWindow(window_, SW_HIDE);
  } else {
    ShowWindow(window_, IsIconic(window_) ? SW_RESTORE : SW_SHOW);
    SetForegroundWindow(window_);
  }
  return true;
}
