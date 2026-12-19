// Windows 只向 AnyDeck WaveRT 采集过滤器写入，不打开默认播放设备。
#include <windows.h>
#include <setupapi.h>
#include <ks.h>

#include <array>
#include <cwchar>

namespace {
constexpr GUID kAudio = {0x6994ad04, 0x93ef, 0x11d0,
                         {0xa3, 0xcc, 0x00, 0xa0, 0xc9, 0x22, 0x31, 0x96}};
constexpr GUID kPcm = {0x15ab1b17, 0xbd09, 0x4ede,
                       {0xb9, 0x2e, 0x55, 0xb3, 0x5d, 0x41, 0x60, 0xa0}};
constexpr DWORD kPacket = 3840;
thread_local HANDLE port = INVALID_HANDLE_VALUE;

HANDLE OpenCapture() {
  HDEVINFO devices = SetupDiGetClassDevsW(&kAudio, nullptr, nullptr,
                                           DIGCF_DEVICEINTERFACE | DIGCF_PRESENT);
  if (devices == INVALID_HANDLE_VALUE) return INVALID_HANDLE_VALUE;
  HANDLE output = INVALID_HANDLE_VALUE;
  SP_DEVICE_INTERFACE_DATA item{};
  item.cbSize = sizeof(item);
  for (DWORD i = 0; SetupDiEnumDeviceInterfaces(devices, nullptr, &kAudio, i, &item); ++i) {
    alignas(SP_DEVICE_INTERFACE_DETAIL_DATA_W) BYTE buffer[4096]{};
    auto* detail = reinterpret_cast<SP_DEVICE_INTERFACE_DETAIL_DATA_W*>(buffer);
    detail->cbSize = sizeof(*detail);
    SP_DEVINFO_DATA info{};
    info.cbSize = sizeof(info);
    if (!SetupDiGetDeviceInterfaceDetailW(devices, &item, detail, sizeof(buffer),
                                          nullptr, &info)) continue;
    wchar_t ids[512]{};
    DWORD type = 0;
    if (!SetupDiGetDeviceRegistryPropertyW(devices, &info, SPDRP_HARDWAREID,
            &type, reinterpret_cast<PBYTE>(ids), sizeof(ids) - sizeof(wchar_t), nullptr)
        || type != REG_MULTI_SZ || _wcsicmp(ids, L"ROOT\\AnyDeckMicrophone")) continue;
    const auto* endpoint = wcsrchr(detail->DevicePath, L'\\');
    if (!endpoint || _wcsicmp(endpoint, L"\\WaveMicArray1")) continue;
    output = CreateFileW(detail->DevicePath, GENERIC_READ | GENERIC_WRITE,
                         FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_EXISTING, 0, nullptr);
    if (output != INVALID_HANDLE_VALUE) break;
  }
  SetupDiDestroyDeviceInfoList(devices);
  return output;
}
}  // namespace

extern "C" unsigned anydeck_mic_lookup() {
  const HANDLE device = OpenCapture();
  if (device == INVALID_HANDLE_VALUE) return 0;
  CloseHandle(device);
  return 1;
}

extern "C" int anydeck_mic_send(unsigned id, const BYTE* pcm, unsigned count) {
  if (id != 1 || (pcm ? count != kPacket : count != 0)) return -1;
  if (port == INVALID_HANDLE_VALUE && pcm) port = OpenCapture();
  if (port == INVALID_HANDLE_VALUE) return -1;
  KSPROPERTY property{kPcm, pcm ? 0u : 1u, KSPROPERTY_TYPE_SET};
  // KS 的 SET 使用输出缓冲区承载值，保护 Rust 持有的只读内存。
  std::array<BYTE, kPacket> block{};
  if (pcm) memcpy(block.data(), pcm, kPacket);
  DWORD returned = 0;
  const BOOL ok = DeviceIoControl(port, IOCTL_KS_PROPERTY, &property, sizeof(property),
                                  block.data(), kPacket, &returned, nullptr);
  if (!pcm || !ok) {
    CloseHandle(port);
    port = INVALID_HANDLE_VALUE;
  }
  return ok ? 0 : -1;
}
