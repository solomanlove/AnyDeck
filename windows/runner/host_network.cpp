// Windows 仅查询当前关联的 Wi-Fi，不扫描邻近网络，不读取保存的凭据。
#include <winsock2.h>
#include <ws2tcpip.h>
#include <iphlpapi.h>
#include <wlanapi.h>
#include <shellapi.h>
#include <cstdint>
#include <memory>

#include "host_network.h"
#include "utils.h"

namespace {
using Value = flutter::EncodableValue;
using Map = flutter::EncodableMap;
using List = flutter::EncodableList;

// WLAN 返回的是有长度的字节串。拒绝无效 UTF-8 和嵌入 NUL，避免合并不同 SSID。
std::string CurrentSsid(const GUID& guid, bool& allowed) {
  HANDLE handle = nullptr;
  DWORD version = 0;
  const auto opened = WlanOpenHandle(2, nullptr, &version, &handle);
  if (opened != ERROR_SUCCESS) {
    if (opened == ERROR_ACCESS_DENIED) allowed = false;
    return {};
  }
  DWORD length = 0;
  PVOID buffer = nullptr;
  const auto result = WlanQueryInterface(
      handle, &guid, wlan_intf_opcode_current_connection, nullptr,
      &length, &buffer, nullptr);
  WlanCloseHandle(handle, nullptr);
  std::unique_ptr<void, decltype(&WlanFreeMemory)> data(buffer, WlanFreeMemory);
  if (result == ERROR_ACCESS_DENIED) allowed = false;
  if (result != ERROR_SUCCESS || !buffer ||
      length < sizeof(WLAN_CONNECTION_ATTRIBUTES)) return {};
  const auto* link = static_cast<WLAN_CONNECTION_ATTRIBUTES*>(buffer);
  if (link->isState != wlan_interface_state_connected) return {};
  const auto& raw = link->wlanAssociationAttributes.dot11Ssid;
  if (raw.uSSIDLength == 0 || raw.uSSIDLength > sizeof(raw.ucSSID)) return {};
  const std::string ssid(reinterpret_cast<const char*>(raw.ucSSID), raw.uSSIDLength);
  if (ssid.find('\0') != std::string::npos || Utf16FromUtf8(ssid).empty()) return {};
  return ssid;
}

Map Snapshot() {
  ULONG size = 16384;
  std::vector<unsigned char> storage(size);
  auto* adapters = reinterpret_cast<IP_ADAPTER_ADDRESSES*>(storage.data());
  constexpr ULONG flags = GAA_FLAG_SKIP_ANYCAST | GAA_FLAG_SKIP_MULTICAST |
                          GAA_FLAG_SKIP_DNS_SERVER;
  auto result = GetAdaptersAddresses(AF_INET, flags, nullptr, adapters, &size);
  if (result == ERROR_BUFFER_OVERFLOW) {
    storage.resize(size);
    adapters = reinterpret_cast<IP_ADAPTER_ADDRESSES*>(storage.data());
    result = GetAdaptersAddresses(AF_INET, flags, nullptr, adapters, &size);
  }
  if (result != NO_ERROR) return {};
  List wifi, physical, addresses;
  bool allowed = true;
  for (auto* item = adapters; item; item = item->Next) {
    if (item->OperStatus != IfOperStatusUp) continue;
    const bool wireless = item->IfType == IF_TYPE_IEEE80211;
    if (!wireless && item->IfType != IF_TYPE_ETHERNET_CSMACD) continue;
    MIB_IF_ROW2 row{};
    row.InterfaceLuid = item->Luid;
    if (GetIfEntry2(&row) != NO_ERROR ||
        !row.InterfaceAndOperStatusFlags.HardwareInterface) continue;
    const auto name = Utf8FromUtf16(item->FriendlyName);
    if (name.empty()) continue;
    physical.emplace_back(name);
    if (wireless) {
      const auto ssid = CurrentSsid(row.InterfaceGuid, allowed);
      Map link{{Value("name"), Value(name)}, {Value("connected"), Value(true)}};
      if (!ssid.empty()) {
        link[Value("ssid")] = Value(ssid);
        link[Value("verifiedSsid")] = Value(ssid);
      }
      wifi.emplace_back(link);
    }
    for (auto* address = item->FirstUnicastAddress; address; address = address->Next) {
      const auto* addr = address->Address.lpSockaddr;
      if (!addr || addr->sa_family != AF_INET ||
          address->DadState != IpDadStatePreferred) continue;
      const auto* ipv4 = reinterpret_cast<const sockaddr_in*>(addr);
      char ip[INET_ADDRSTRLEN]{};
      if (!InetNtopA(AF_INET, &ipv4->sin_addr, ip, sizeof(ip))) continue;
      addresses.emplace_back(Map{
          {Value("name"), Value(name)}, {Value("ipv4"), Value(ip)},
          {Value("prefix"), Value(static_cast<int>(address->OnLinkPrefixLength))}});
    }
  }
  return {{Value("wifiInterfaces"), Value(wifi)},
          {Value("physicalInterfaces"), Value(physical)},
          {Value("addresses"), Value(addresses)},
          {Value("locationAuthorized"), Value(allowed)}};
}

// 按系统路由表解析访问目标地址时的本机出接口 IPv4；组播仅接受物理网卡，避免公布 VPN 地址。
std::string RouteAddress(const std::string& destination) {
  IN_ADDR dest{};
  if (InetPtonA(AF_INET, destination.c_str(), &dest) != 1) return {};
  const uint32_t dest_host = static_cast<uint32_t>(ntohl(dest.S_un.S_addr));
  const bool is_multicast = (dest_host & 0xF0000000u) == 0xE0000000u;

  DWORD if_index = 0;
  if (GetBestInterface(dest.S_un.S_addr, &if_index) != NO_ERROR) return {};

  ULONG size = 16384;
  std::vector<unsigned char> storage(size);
  auto* adapters = reinterpret_cast<IP_ADAPTER_ADDRESSES*>(storage.data());
  constexpr ULONG flags = GAA_FLAG_SKIP_ANYCAST | GAA_FLAG_SKIP_MULTICAST |
                          GAA_FLAG_SKIP_DNS_SERVER;
  auto result = GetAdaptersAddresses(AF_INET, flags, nullptr, adapters, &size);
  if (result == ERROR_BUFFER_OVERFLOW) {
    storage.resize(size);
    adapters = reinterpret_cast<IP_ADAPTER_ADDRESSES*>(storage.data());
    result = GetAdaptersAddresses(AF_INET, flags, nullptr, adapters, &size);
  }
  if (result != NO_ERROR) return {};

  for (auto* item = adapters; item; item = item->Next) {
    if (item->IfIndex != if_index || item->OperStatus != IfOperStatusUp) {
      continue;
    }
    if (is_multicast) {
      const bool lan_type = item->IfType == IF_TYPE_IEEE80211 ||
                            item->IfType == IF_TYPE_ETHERNET_CSMACD;
      MIB_IF_ROW2 row{};
      row.InterfaceLuid = item->Luid;
      if (!lan_type || GetIfEntry2(&row) != NO_ERROR ||
          !row.InterfaceAndOperStatusFlags.HardwareInterface) {
        return {};
      }
    }
    std::string fallback;
    std::string best;
    int best_prefix = -1;
    for (auto* address = item->FirstUnicastAddress; address;
         address = address->Next) {
      const auto* addr = address->Address.lpSockaddr;
      if (!addr || addr->sa_family != AF_INET ||
          address->DadState != IpDadStatePreferred) {
        continue;
      }
      const auto* ipv4 = reinterpret_cast<const sockaddr_in*>(addr);
      const uint32_t local_host =
          static_cast<uint32_t>(ntohl(ipv4->sin_addr.S_un.S_addr));
      if ((local_host & 0xFF000000u) == 0x7F000000u ||
          (local_host & 0xFFFF0000u) == 0xA9FE0000u) {
        continue;
      }
      char ip[INET_ADDRSTRLEN]{};
      if (!InetNtopA(AF_INET, &ipv4->sin_addr, ip, sizeof(ip))) continue;
      if (fallback.empty()) fallback = ip;
      if (!is_multicast && address->OnLinkPrefixLength > 0 &&
          address->OnLinkPrefixLength <= 32) {
        const int prefix = static_cast<int>(address->OnLinkPrefixLength);
        const uint32_t mask =
            prefix == 32 ? 0xFFFFFFFFu : (~0u << (32 - prefix));
        if ((local_host & mask) == (dest_host & mask) && prefix > best_prefix) {
          best_prefix = prefix;
          best = ip;
        }
      }
    }
    return best.empty() ? fallback : best;
  }
  return {};
}
}  // namespace

HostNetwork::HostNetwork(flutter::BinaryMessenger* messenger)
    : channel_(messenger, "any_deck/host_network",
               &flutter::StandardMethodCodec::GetInstance()) {
  channel_.SetMethodCallHandler([](const auto& call, auto result) {
    if (call.method_name() == "read" || call.method_name() == "readForSharing") {
      auto snapshot = Snapshot();
      if (snapshot.empty()) {
        result->Error("network_unavailable");
      } else {
        result->Success(Value(snapshot));
      }
    } else if (call.method_name() == "routeAddress") {
      const auto* target = std::get_if<std::string>(call.arguments());
      if (!target || target->empty()) {
        result->Error("invalid_destination");
      } else {
        const auto local_ip = RouteAddress(*target);
        result->Success(local_ip.empty() ? Value() : Value(local_ip));
      }
    } else if (call.method_name() == "requestWifiAccess") {
      const auto opened = ShellExecuteW(nullptr, L"open",
          L"ms-settings:privacy-location", nullptr, nullptr, SW_SHOWNORMAL);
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

HostNetwork::~HostNetwork() {
  channel_.SetMethodCallHandler(nullptr);
}
