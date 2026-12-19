// C++/WinRT 通过异常报告 HRESULT，单独在此编译单元启用。
#ifdef _HAS_EXCEPTIONS
#undef _HAS_EXCEPTIONS
#endif
#include "desktop_notifications.h"

#include <shellapi.h>
#include <shlobj.h>
#include <winrt/Windows.Data.Xml.Dom.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.UI.Notifications.h>

#include <deque>
#include <mutex>
#include <string>
#include "utils.h"

namespace {
using namespace winrt::Windows::UI::Notifications;
using namespace winrt::Windows::Data::Xml::Dom;
using Value = flutter::EncodableValue;
using Map = flutter::EncodableMap;
constexpr wchar_t kApp[] = L"solomanlove.AnyDeck";

template <typename T>
T Field(const Map& args, const char* key) {
  auto it = args.find(Value(key));
  if (it == args.end()) return {};
  const auto* item = std::get_if<T>(&it->second);
  return item ? *item : T{};
}

// 安装包创建带 AUMID 的快捷方式。便携版缺失身份时保留应用内提示。
bool HasIdentity() {
  wchar_t path[MAX_PATH]{};
  if (FAILED(SHGetFolderPathW(nullptr, CSIDL_PROGRAMS, nullptr, 0, path))) {
    return false;
  }
  const auto shortcut = std::wstring(path) + L"\\AnyDeck.lnk";
  return GetFileAttributesW(shortcut.c_str()) != INVALID_FILE_ATTRIBUTES;
}

bool Enabled() {
  return HasIdentity() &&
         ToastNotificationManager::CreateToastNotifier(kApp).Setting() ==
             NotificationSetting::Enabled;
}

// Windows 限制 Tag 长度。按业务分组，跨进程可按来件或全部互传记录清理。
winrt::hstring Tag(const std::string& id) {
  wchar_t hex[17]{};
  swprintf_s(hex, L"%016llx", static_cast<unsigned long long>(
      std::hash<std::string>{}(id)));
  return winrt::hstring(hex);
}

winrt::hstring Group(const std::string& id) {
  if (id.rfind("harmony_share_offer_", 0) == 0) return L"offer";
  if (id.rfind("harmony_share_", 0) == 0) return L"share";
  return L"general";
}

// 设备名称和消息内容只作为文本节点传入，不能注入动作或 XML。
ToastNotification MakeToast(const Map& args, bool offer) {
  XmlDocument doc;
  doc.LoadXml(L"<toast><visual><binding template=\"ToastGeneric\"/>"
              L"</visual></toast>");
  auto binding = doc.GetElementsByTagName(L"binding").Item(0);
  for (const char* field : {"title", "subtitle", "body"}) {
    const auto value = Field<std::string>(args, field);
    if (value.empty()) continue;
    auto line = doc.CreateElement(L"text");
    line.AppendChild(doc.CreateTextNode(winrt::to_hstring(value)));
    binding.AppendChild(line);
  }
  if (offer) {
    auto actions = doc.CreateElement(L"actions");
    for (const std::string action : {"accept", "reject"}) {
      auto element = doc.CreateElement(L"action");
      const auto label = Field<std::string>(args, (action + "Label").c_str());
      element.SetAttribute(L"content", winrt::to_hstring(label));
      element.SetAttribute(L"arguments", winrt::to_hstring(action));
      actions.AppendChild(element);
    }
    doc.DocumentElement().AppendChild(actions);
  }
  return ToastNotification(doc);
}
}  // namespace

struct DesktopNotifications::State {
  std::mutex mutex;
  flutter::EncodableList pending;
  std::deque<std::pair<std::string, ToastNotification>> active;
};

DesktopNotifications::DesktopNotifications(HWND window,
                                           flutter::BinaryMessenger* messenger)
    : window_(window), state_(std::make_shared<State>()),
      channel_(messenger, "any_deck/notifications",
               &flutter::StandardMethodCodec::GetInstance()) {
  SetCurrentProcessExplicitAppUserModelID(kApp);
  channel_.SetMethodCallHandler([this](const auto& call, auto result) {
    const auto& method = call.method_name();
    try {
      if (method == "ready") {
        ready_ = true;
        flutter::EncodableList clicks;
        {
          std::lock_guard<std::mutex> lock(state_->mutex);
          clicks.swap(state_->pending);
        }
        result->Success(Value(clicks));
      } else if (method == "getAuthorizationStatus") {
        result->Success(Value(Enabled() ? "authorized" : "denied"));
      } else if (method == "requestAuthorization") {
        result->Success(Value(Enabled()));
      } else if (method == "openNotificationSettings") {
        const auto opened = ShellExecuteW(window_, L"open",
            L"ms-settings:notifications", nullptr, nullptr, SW_SHOWNORMAL);
        if (reinterpret_cast<INT_PTR>(opened) <= 32) {
          result->Error("settings_open_failed");
        } else {
          result->Success();
        }
      } else if (method == "removeAllNotifications") {
        ToastNotificationManager::History().Clear(kApp);
        state_->active.clear();
        result->Success();
      } else if (const auto* args = std::get_if<Map>(call.arguments())) {
        const auto id = Field<std::string>(*args, "id");
        auto& active = state_->active;
        const auto forget = [&](const std::string& prefix, bool exact) {
          for (auto it = active.begin(); it != active.end();) {
            if (exact ? it->first == prefix : it->first.rfind(prefix, 0) == 0) {
              it = active.erase(it);
            } else {
              ++it;
            }
          }
        };
        if (method == "removeNotificationsWithPrefix") {
          const auto prefix = Field<std::string>(*args, "prefix");
          auto history = ToastNotificationManager::History();
          if (prefix == "harmony_share_" || prefix == "harmony_share_offer_") {
            history.RemoveGroup(L"offer", kApp);
            if (prefix == "harmony_share_") history.RemoveGroup(L"share", kApp);
          } else if (!prefix.empty()) {
            for (const auto& item : active) {
              if (item.first.rfind(prefix, 0) == 0) {
                history.Remove(Tag(item.first), Group(item.first), kApp);
              }
            }
          }
          if (!prefix.empty()) forget(prefix, false);
          result->Success();
        } else if (id.empty()) {
          result->Error("invalid_id");
        } else if (method == "removeNotification") {
          ToastNotificationManager::History().Remove(Tag(id), Group(id), kApp);
          forget(id, true);
          result->Success();
        } else if (method == "showNotification" || method == "showIncomingFileOffer") {
          if (!Enabled()) {
            result->Success(Value(false));
            return;
          }
          const bool offer = method == "showIncomingFileOffer";
          auto toast = MakeToast(*args, offer);
          toast.Tag(Tag(id));
          toast.Group(Group(id));
          auto payload = Field<Map>(*args, "payload");
          payload.erase(Value("notificationAction"));
          payload.erase(Value("notificationId"));
          std::weak_ptr<State> weak = state_;
          toast.Activated([weak, hwnd = window_, payload, id, offer](
              const auto&, const winrt::Windows::Foundation::IInspectable& event) {
            auto state = weak.lock();
            if (!state) return;
            auto click = payload;
            if (offer) {
              const auto details = event.try_as<ToastActivatedEventArgs>();
              const auto action = details ? winrt::to_string(details.Arguments()) : "";
              click[Value("notificationAction")] = Value(
                  action == "accept" || action == "reject" ? action : "open");
              click[Value("notificationId")] = Value(id);
            }
            std::lock_guard<std::mutex> lock(state->mutex);
            if (state->pending.size() < 128) state->pending.emplace_back(click);
            PostMessageW(hwnd, DesktopNotifications::kDispatch, 0, 0);
          });
          ToastNotificationManager::CreateToastNotifier(kApp).Show(toast);
          forget(id, true);
          active.emplace_back(id, toast);
          if (active.size() > 128) active.pop_front();
          result->Success(Value(true));
        } else {
          result->NotImplemented();
        }
      } else {
        result->NotImplemented();
      }
    } catch (...) {
      result->Error("notification_unavailable");
    }
  });
}

DesktopNotifications::~DesktopNotifications() {
  channel_.SetMethodCallHandler(nullptr);
  state_.reset();
}

// 仅窗口线程回调 Flutter，未就绪时留给 ready 消费。
void DesktopNotifications::Dispatch() {
  if (!ready_) return;
  flutter::EncodableList clicks;
  {
    std::lock_guard<std::mutex> lock(state_->mutex);
    clicks.swap(state_->pending);
  }
  for (const auto& item : clicks) {
    const auto action = Field<std::string>(std::get<Map>(item), "notificationAction");
    if (action.empty() || action == "open") {
      ShowWindow(window_, IsIconic(window_) ? SW_RESTORE : SW_SHOW);
      SetForegroundWindow(window_);
    }
    channel_.InvokeMethod("onNotificationClicked", std::make_unique<Value>(item));
  }
}
