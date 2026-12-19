// 仅枚举 Windows 已认证设备，不扫描、不请求配对。RFCOMM 通过 Object Push 服务连接。
#include <winsock2.h>
#include <windows.h>
#include <ws2bth.h>
#include <bluetoothapis.h>
#include <cstdint>

using Visitor = void (*)(void*, uint64_t, const wchar_t*, size_t);

extern "C" bool win_bluetooth_list(void* ctx, Visitor visit) {
  BLUETOOTH_DEVICE_SEARCH_PARAMS query{};
  query.dwSize = sizeof(query);
  query.fReturnAuthenticated = TRUE;
  BLUETOOTH_DEVICE_INFO info{};
  info.dwSize = sizeof(info);
  const auto search = BluetoothFindFirstDevice(&query, &info);
  if (!search) return GetLastError() == ERROR_NO_MORE_ITEMS;
  do {
    if (!info.fAuthenticated || !info.Address.ullLong) continue;
    const auto count = wcsnlen_s(info.szName, BLUETOOTH_MAX_NAME_SIZE);
    if (count) visit(ctx, info.Address.ullLong, info.szName, count);
  } while (BluetoothFindNextDevice(search, &info));
  BluetoothFindDeviceClose(search);
  return true;
}

extern "C" uintptr_t win_bluetooth_connect(uint64_t address) {
  BLUETOOTH_DEVICE_INFO info{};
  info.dwSize = sizeof(info);
  info.Address.ullLong = address;
  if (BluetoothGetDeviceInfo(nullptr, &info) != ERROR_SUCCESS || !info.fAuthenticated)
    return INVALID_SOCKET;
  // WinSock 初始化与进程中的其它网络模块共用。
  static const auto result = [] {
    WSADATA data{};
    return WSAStartup(MAKEWORD(2, 2), &data);
  }();
  if (result) return INVALID_SOCKET;
  SOCKET socket = ::socket(AF_BTH, SOCK_STREAM, BTHPROTO_RFCOMM);
  if (socket == INVALID_SOCKET) return INVALID_SOCKET;
  SOCKADDR_BTH remote{};
  remote.addressFamily = AF_BTH;
  remote.btAddr = address;
  remote.serviceClassId = {0x00001105, 0x0000, 0x1000,
                          {0x80, 0x00, 0x00, 0x80, 0x5f, 0x9b, 0x34, 0xfb}};
  const ULONG enabled = 1;
  const auto* value = reinterpret_cast<const char*>(&enabled);
  if (setsockopt(socket, SOL_RFCOMM, SO_BTH_AUTHENTICATE, value, sizeof(enabled)) ||
      setsockopt(socket, SOL_RFCOMM, SO_BTH_ENCRYPT, value, sizeof(enabled)) ||
      connect(socket, reinterpret_cast<sockaddr*>(&remote), sizeof(remote))) {
    closesocket(socket);
    return INVALID_SOCKET;
  }
  return socket;
}
