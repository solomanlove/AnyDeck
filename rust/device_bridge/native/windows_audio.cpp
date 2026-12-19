// scrcpy RAW 固定为 48 kHz 双声道 S16LE。每个会话单独管理输出，不修改系统音量。
#include <windows.h>
#include <mmsystem.h>
#include <algorithm>
#include <array>
#include <cstdint>
#include <memory>
#include <new>

namespace {
struct Block {
  WAVEHDR header{};
  std::array<char, 3840> samples{};
};

struct Output {
  HWAVEOUT device = nullptr;
  std::array<Block, 6> blocks{};
  size_t index = 0;
  ULONGLONG busy_since = 0;

  ~Output() {
    if (!device) return;
    waveOutReset(device);
    for (auto& block : blocks) {
      if (block.header.dwFlags & WHDR_PREPARED) {
        waveOutUnprepareHeader(device, &block.header, sizeof(WAVEHDR));
      }
    }
    waveOutClose(device);
  }
};
}  // namespace

extern "C" void* win_audio_open() {
  std::unique_ptr<Output> out(new (std::nothrow) Output);
  if (!out) return nullptr;
  WAVEFORMATEX format{WAVE_FORMAT_PCM, 2, 48000, 192000, 4, 16, 0};
  if (waveOutOpen(&out->device, WAVE_MAPPER, &format, 0, 0, CALLBACK_NULL)
      != MMSYSERR_NOERROR) return nullptr;
  for (auto& block : out->blocks) {
    block.header.lpData = block.samples.data();
    block.header.dwBufferLength = static_cast<DWORD>(block.samples.size());
    if (waveOutPrepareHeader(out->device, &block.header, sizeof(WAVEHDR))
        != MMSYSERR_NOERROR) return nullptr;
  }
  return out.release();
}

extern "C" bool win_audio_write(Output* out, const uint8_t* data, size_t size) {
  if (!out || !data || size % 4) return false;
  while (size > 0) {
    auto& block = out->blocks[out->index];
    // 突发满队列时丢弃过时数据；持续堵塞则让上层重建输出设备。
    if (block.header.dwFlags & WHDR_INQUEUE) {
      const auto now = GetTickCount64();
      if (!out->busy_since) out->busy_since = now;
      return now - out->busy_since < 500;
    }
    out->busy_since = 0;
    const auto count = (std::min)(size, block.samples.size());
    memcpy(block.samples.data(), data, count);
    block.header.dwBufferLength = static_cast<DWORD>(count);
    if (waveOutWrite(out->device, &block.header, sizeof(WAVEHDR))
        != MMSYSERR_NOERROR) return false;
    out->index = (out->index + 1) % out->blocks.size();
    data += count;
    size -= count;
  }
  return true;
}

extern "C" bool win_audio_reset(Output* out) {
  return waveOutReset(out->device) == MMSYSERR_NOERROR;
}

extern "C" void win_audio_close(Output* out) { delete out; }
