// 在 Rust 视频接收线程同步驱动系统 H.264 MFT。输出 NV12 只在 Lock 期间借用。
#include <windows.h>
#include <mfapi.h>
#include <mferror.h>
#include <mfidl.h>
#include <mftransform.h>
#include <wmcodecdsp.h>
#include <wrl/client.h>
#include <algorithm>
#include <cstdint>
#include <new>

namespace {
using Microsoft::WRL::ComPtr;
using Publish = bool (*)(const void*, const BYTE*, size_t, size_t, size_t,
                         size_t, size_t);

#define CHECK_MF(call) do { HRESULT status = (call); if (FAILED(status)) return status; } while (0)

struct Decoder {
  bool com = false;
  bool media = false;
  ComPtr<IMFTransform> transform;
  DWORD capacity = 0;
  UINT32 width = 0;
  UINT32 height = 0;
  UINT32 stride = 0;
  UINT32 rows = 0;
  ComPtr<IMFMediaType> output;

  ~Decoder() {
    if (transform) transform->ProcessMessage(MFT_MESSAGE_COMMAND_FLUSH, 0);
    output.Reset();
    transform.Reset();
    if (media) MFShutdown();
    if (com) CoUninitialize();
  }

  HRESULT Configure() {
    for (DWORD i = 0; i < 64; ++i) {
      ComPtr<IMFMediaType> type;
      CHECK_MF(transform->GetOutputAvailableType(0, i, &type));
      GUID format{};
      CHECK_MF(type->GetGUID(MF_MT_SUBTYPE, &format));
      if (format != MFVideoFormat_NV12) continue;
      UINT32 w = 0, h = 0;
      CHECK_MF(MFGetAttributeSize(type.Get(), MF_MT_FRAME_SIZE, &w, &h));
      if (!w || !h || w > 8192 || h > 8192 || w * h > 16777216 ||
          (w & 1) || (h & 1)) return MF_E_INVALIDMEDIATYPE;
      CHECK_MF(transform->SetOutputType(0, type.Get(), 0));
      MFT_OUTPUT_STREAM_INFO info{};
      CHECK_MF(transform->GetOutputStreamInfo(0, &info));
      stride = MFGetAttributeUINT32(type.Get(), MF_MT_DEFAULT_STRIDE, w);
      if (stride < w || stride > 16384) return MF_E_INVALIDMEDIATYPE;
      width = w;
      height = rows = h;
      // 解码器可能按宏块向上补齐高度，显示时裁掉底部和右侧的填充。
      MFVideoArea area{};
      if (SUCCEEDED(type->GetBlob(MF_MT_MINIMUM_DISPLAY_APERTURE,
                                 reinterpret_cast<BYTE*>(&area), sizeof(area), nullptr)) &&
          area.OffsetX.value == 0 && area.OffsetY.value == 0 &&
          area.Area.cx > 0 && area.Area.cy > 0 &&
          static_cast<UINT32>(area.Area.cx) <= w && static_cast<UINT32>(area.Area.cy) <= h) {
        width = area.Area.cx;
        height = area.Area.cy;
      }
      capacity = std::max<DWORD>(info.cbSize, stride * rows * 3 / 2);
      if (capacity > 128 * 1024 * 1024) return MF_E_INVALIDMEDIATYPE;
      output = type;
      return S_OK;
    }
    return MF_E_INVALIDMEDIATYPE;
  }

  HRESULT Open() {
    CHECK_MF(CoInitializeEx(nullptr, COINIT_MULTITHREADED));
    com = true;
    CHECK_MF(MFStartup(MF_VERSION, MFSTARTUP_LITE));
    media = true;
    CHECK_MF(CoCreateInstance(CLSID_CMSH264DecoderMFT, nullptr, CLSCTX_INPROC_SERVER,
                              IID_PPV_ARGS(&transform)));
    ComPtr<IMFAttributes> attrs;
    if (SUCCEEDED(transform->GetAttributes(&attrs))) {
      attrs->SetUINT32(MF_LOW_LATENCY, TRUE);
    }
    ComPtr<IMFMediaType> type;
    CHECK_MF(MFCreateMediaType(&type));
    CHECK_MF(type->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video));
    CHECK_MF(type->SetGUID(MF_MT_SUBTYPE, MFVideoFormat_H264));
    CHECK_MF(transform->SetInputType(0, type.Get(), 0));
    CHECK_MF(Configure());
    CHECK_MF(transform->ProcessMessage(MFT_MESSAGE_NOTIFY_BEGIN_STREAMING, 0));
    return transform->ProcessMessage(MFT_MESSAGE_NOTIFY_START_OF_STREAM, 0);
  }

  HRESULT Drain(Publish publish, const void* frame) {
    // 单包有界排空，分辨率改变时重新协商输出并继续读取当前帧。
    for (int n = 0; n < 32; ++n) {
      ComPtr<IMFSample> sample;
      ComPtr<IMFMediaBuffer> buffer;
      CHECK_MF(MFCreateSample(&sample));
      CHECK_MF(MFCreateMemoryBuffer(capacity, &buffer));
      CHECK_MF(sample->AddBuffer(buffer.Get()));
      MFT_OUTPUT_DATA_BUFFER out{0, sample.Get(), 0, nullptr};
      DWORD status_flags = 0;
      HRESULT hr = transform->ProcessOutput(0, 1, &out, &status_flags);
      if (out.pEvents) out.pEvents->Release();
      if (hr == MF_E_TRANSFORM_NEED_MORE_INPUT) return S_OK;
      if (hr == MF_E_TRANSFORM_STREAM_CHANGE) {
        CHECK_MF(Configure());
        continue;
      }
      CHECK_MF(hr);
      BYTE* bytes = nullptr;
      DWORD length = 0;
      CHECK_MF(buffer->Lock(&bytes, nullptr, &length));
      const bool ok = publish(frame, bytes, length, width, height, stride, rows);
      buffer->Unlock();
      if (!ok) return MF_E_INVALIDMEDIATYPE;
    }
    return E_FAIL;
  }

  HRESULT Submit(const BYTE* packet, DWORD length, LONGLONG time,
                 Publish publish, const void* frame) {
    ComPtr<IMFSample> sample;
    ComPtr<IMFMediaBuffer> buffer;
    CHECK_MF(MFCreateMemoryBuffer(length, &buffer));
    BYTE* bytes = nullptr;
    CHECK_MF(buffer->Lock(&bytes, nullptr, nullptr));
    memcpy(bytes, packet, length);
    CHECK_MF(buffer->Unlock());
    CHECK_MF(buffer->SetCurrentLength(length));
    CHECK_MF(MFCreateSample(&sample));
    CHECK_MF(sample->AddBuffer(buffer.Get()));
    CHECK_MF(sample->SetSampleTime(time));
    CHECK_MF(sample->SetSampleDuration(166667));
    HRESULT hr = transform->ProcessInput(0, sample.Get(), 0);
    if (hr == MF_E_NOTACCEPTING) {
      CHECK_MF(Drain(publish, frame));
      hr = transform->ProcessInput(0, sample.Get(), 0);
    }
    CHECK_MF(hr);
    return Drain(publish, frame);
  }
};
}  // namespace

extern "C" HRESULT win_decoder_open(void** dest) {
  auto* decoder = new (std::nothrow) Decoder;
  if (!decoder) return E_OUTOFMEMORY;
  const HRESULT hr = decoder->Open();
  if (FAILED(hr)) delete decoder;
  else *dest = decoder;
  return hr;
}

extern "C" HRESULT win_decoder_submit(Decoder* decoder, const BYTE* data, DWORD length,
                                       LONGLONG time, Publish publish, const void* frame) {
  return decoder->Submit(data, length, time, publish, frame);
}

extern "C" void win_decoder_close(Decoder* decoder) { delete decoder; }
