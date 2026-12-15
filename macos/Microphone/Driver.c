// AnyDeck 单声道虚拟输入。只有宿主写入的手机 PCM 能进入缓冲区。
#include <CoreAudio/AudioServerPlugIn.h>
#include <CoreFoundation/CFPlugInCOM.h>
#include <mach/mach_time.h>
#include <pthread.h>
#include <stdatomic.h>

typedef AudioServerPlugInDriverRef Driver;
typedef AudioObjectID ID;
typedef const AudioObjectPropertyAddress *Address;
typedef const AudioServerPlugInIOCycleInfo *Cycle;
enum { Plugin = kAudioObjectPlugInObject, Device = 2, Stream = 3,
       Packet = 'adm1', Rate = 48000, Period = 512, Frames = 960, Capacity = 8192 };
#define UID CFSTR("com.github.anydeck.microphone.input")
static const AudioStreamBasicDescription format = {
    Rate, kAudioFormatLinearPCM, kAudioFormatFlagsNativeFloatPacked, 4, 1, 4, 1, 32, 0
};

// 写端串行化。实时读端只访问原子索引和已发布的帧，不加锁或分配内存。
static pthread_mutex_t writer = PTHREAD_MUTEX_INITIALIZER;
static float samples[Capacity];
static _Atomic UInt64 head, tail, discard, origin;
static _Atomic UInt32 clients, references;
static _Atomic UInt32 active = 1;
static double ticksPerFrame;

static void push(const UInt8 *pcm) {
    pthread_mutex_lock(&writer);
    UInt64 end = atomic_load(&head);
    if (!pcm || !clients) {
        discard = end;
    } else if (end - tail + Frames <= Capacity) {
        for (int i = 0; i < Frames; ++i, pcm += 4) {
            int16_t l = (int16_t)(pcm[0] | pcm[1] << 8);
            int16_t r = (int16_t)(pcm[2] | pcm[3] << 8);
            samples[(end + i) % Capacity] = (l + r) / 65536.f;
        }
        head = end + Frames;
    }
    pthread_mutex_unlock(&writer);
}

static void pull(float *out, UInt32 count) {
    UInt64 start = tail, floor = discard, end = head;
    if (start < floor) start = floor;
    // 无线突发时跳过积压，停流或欠载时补零。
    if (end - start > 4 * Frames) start = end - 2 * Frames;
    if (!active || !clients) start = end;
    UInt32 n = end - start < count ? (UInt32)(end - start) : count;
    for (UInt32 i = 0; i < n; ++i) out[i] = samples[(start + i) % Capacity];
    memset(out + n, 0, (count - n) * sizeof(float));
    tail = start + n;
}

// 查询长度和读值使用同一张属性表，避免声明与实际布局不一致。
#define UNKNOWN kAudioHardwareUnknownPropertyError
#define SIZE_ERROR kAudioHardwareBadPropertySizeError
#define VALUE(type, ...) do { \
    *size = sizeof(type); \
    if (data) { \
        if (limit < *size) return SIZE_ERROR; \
        type value = __VA_ARGS__; memcpy(data, &value, *size); \
    } \
    return noErr; \
} while (0)
#define NUMBER(x) VALUE(UInt32, (x))
#define STRING(x) VALUE(CFStringRef, (CFStringRef)CFRetain(x))
#define EMPTY() do { *size = 0; return noErr; } while (0)

static OSStatus property(ID id, Address a, UInt32 qsize, const void *q,
                         UInt32 limit, UInt32 *size, void *data) {
    if (id < Plugin || id > Stream || !a || !size) return kAudioHardwareBadObjectError;
    Boolean output = a->mScope == kAudioObjectPropertyScopeOutput;
    UInt32 key = a->mSelector;
    switch (key) {
        case kAudioObjectPropertyBaseClass: NUMBER(kAudioObjectClassID);
        case kAudioObjectPropertyClass:
            NUMBER(id == Plugin ? kAudioPlugInClassID :
                   id == Device ? kAudioDeviceClassID : kAudioStreamClassID);
        case kAudioObjectPropertyOwner: NUMBER(id - 1);
        case kAudioObjectPropertyManufacturer: STRING(CFSTR("AnyDeck"));
        case kAudioObjectPropertyName: STRING(CFSTR("AnyDeck Microphone"));
        case kAudioObjectPropertyOwnedObjects:
            if (id == Stream || output) EMPTY();
            NUMBER(id + 1);
        case kAudioObjectPropertyCustomPropertyInfoList:
            if (id != Device) EMPTY();
            VALUE(AudioServerPlugInCustomPropertyInfo,
                  {Packet, kAudioServerPlugInCustomPropertyDataTypeCFPropertyList, 0});
    }
    if (id == Plugin) {
        switch (key) {
            case kAudioPlugInPropertyDeviceList: NUMBER(Device);
            case kAudioPlugInPropertyResourceBundle: STRING(CFSTR(""));
            case kAudioPlugInPropertyTranslateUIDToDevice:
                NUMBER(q && qsize == sizeof(CFStringRef) && *(CFStringRef *)q &&
                       CFEqual(*(CFStringRef *)q, UID) ? Device : kAudioObjectUnknown);
            default: return UNKNOWN;
        }
    }
    if (id == Device) {
        switch (key) {
            case Packet: VALUE(CFDataRef, CFDataCreate(NULL, NULL, 0));
            case kAudioDevicePropertyDeviceUID: STRING(UID);
            case kAudioDevicePropertyModelUID: STRING(CFSTR("com.github.anydeck.microphone"));
            case kAudioDevicePropertyTransportType: NUMBER(kAudioDeviceTransportTypeVirtual);
            case kAudioDevicePropertyRelatedDevices: NUMBER(Device);
            case kAudioDevicePropertyClockDomain:
            case kAudioDevicePropertyIsHidden:
            case kAudioDevicePropertyLatency:
            case kAudioDevicePropertySafetyOffset:
            case kAudioDevicePropertyDeviceCanBeDefaultSystemDevice: NUMBER(0);
            case kAudioDevicePropertyDeviceCanBeDefaultDevice: NUMBER(!output);
            case kAudioDevicePropertyDeviceIsAlive: NUMBER(1);
            case kAudioDevicePropertyDeviceIsRunning: NUMBER(clients != 0);
            case kAudioDevicePropertyStreams:
                if (output) EMPTY();
                NUMBER(Stream);
            case kAudioObjectPropertyControlList: EMPTY();
            case kAudioDevicePropertyNominalSampleRate: VALUE(Float64, Rate);
            case kAudioDevicePropertyAvailableNominalSampleRates:
                VALUE(AudioValueRange, {Rate, Rate});
            case kAudioDevicePropertyZeroTimeStampPeriod: NUMBER(Period);
            case kAudioDevicePropertyPreferredChannelLayout:
                if (output) return UNKNOWN;
                *size = offsetof(AudioChannelLayout, mChannelDescriptions);
                if (data) {
                    if (limit < *size) return SIZE_ERROR;
                    AudioChannelLayout layout = {.mChannelLayoutTag = kAudioChannelLayoutTag_Mono};
                    memcpy(data, &layout, *size);
                }
                return noErr;
            default: return UNKNOWN;
        }
    }
    switch (key) {
        case kAudioStreamPropertyIsActive: NUMBER(active);
        case kAudioStreamPropertyDirection:
        case kAudioStreamPropertyStartingChannel: NUMBER(1);
        case kAudioStreamPropertyTerminalType: NUMBER(kAudioStreamTerminalTypeMicrophone);
        case kAudioStreamPropertyLatency: NUMBER(0);
        case kAudioStreamPropertyVirtualFormat:
        case kAudioStreamPropertyPhysicalFormat: VALUE(AudioStreamBasicDescription, format);
        case kAudioStreamPropertyAvailableVirtualFormats:
        case kAudioStreamPropertyAvailablePhysicalFormats:
            VALUE(AudioStreamRangedDescription, {format, {Rate, Rate}});
        default: return UNKNOWN;
    }
}

static Boolean has(Driver d, ID id, pid_t pid, Address a) {
    UInt32 size;
    return property(id, a, 0, NULL, 0, &size, NULL) == noErr;
}
static OSStatus writable(Driver d, ID id, pid_t pid, Address a, Boolean *result) {
    if (!has(d, id, pid, a)) return UNKNOWN;
    *result = (id == Device && a->mSelector == Packet) ||
              (id == Stream && a->mSelector == kAudioStreamPropertyIsActive);
    return noErr;
}
static OSStatus length(Driver d, ID id, pid_t pid, Address a, UInt32 n, const void *q, UInt32 *s) {
    return property(id, a, n, q, 0, s, NULL);
}
static OSStatus get(Driver d, ID id, pid_t pid, Address a, UInt32 n, const void *q,
                    UInt32 limit, UInt32 *s, void *p) {
    return property(id, a, n, q, limit, s, p);
}
static AudioServerPlugInHostRef host;
static OSStatus set(Driver d, ID id, pid_t pid, Address a, UInt32 n, const void *q,
                    UInt32 size, const void *data) {
    if (!data || !a) return SIZE_ERROR;
    if (id == Stream && a->mSelector == kAudioStreamPropertyIsActive) {
        if (size != sizeof(UInt32)) return SIZE_ERROR;
        UInt32 enabled = *(const UInt32 *)data != 0;
        if (atomic_exchange(&active, enabled) != enabled)
            (*host).PropertiesChanged(host, Stream, 1, a);
        return noErr;
    }
    if (id != Device || a->mSelector != Packet) return UNKNOWN;
    if (size != sizeof(CFDataRef)) return SIZE_ERROR;
    CFDataRef bytes = *(const CFDataRef *)data;
    if (!bytes || CFGetTypeID(bytes) != CFDataGetTypeID()) return SIZE_ERROR;
    CFIndex count = CFDataGetLength(bytes);
    if (count != 0 && count != Frames * 4) return SIZE_ERROR;
    push(count ? CFDataGetBytePtr(bytes) : NULL);
    return noErr;
}

// 固定采样率设备以 Mach 时钟为基准，周期对齐到最近的过去时刻。
static OSStatus initialize(Driver d, AudioServerPlugInHostRef h) {
    host = h;
    mach_timebase_info_data_t tb;
    mach_timebase_info(&tb);
    ticksPerFrame = 1e9 * tb.denom / tb.numer / Rate;
    origin = mach_absolute_time();
    return noErr;
}
static OSStatus start(Driver d, ID id, UInt32 client) {
    pthread_mutex_lock(&writer);
    if (!clients) {
        discard = head;
        origin = mach_absolute_time();
    }
    ++clients;
    pthread_mutex_unlock(&writer);
    return noErr;
}
static OSStatus stop(Driver d, ID id, UInt32 client) {
    pthread_mutex_lock(&writer);
    if (clients) --clients;
    pthread_mutex_unlock(&writer);
    return noErr;
}
static OSStatus timestamp(Driver d, ID id, UInt32 client, Float64 *sample, UInt64 *time, UInt64 *seed) {
    UInt64 base = origin;
    UInt64 periods = (mach_absolute_time() - base) / (ticksPerFrame * Period);
    *sample = periods * Period;
    *time = base + (UInt64)(*sample * ticksPerFrame);
    *seed = base;
    return noErr;
}
static OSStatus supports(Driver d, ID id, UInt32 client, UInt32 op, Boolean *will, Boolean *inPlace) {
    *will = op == kAudioServerPlugInIOOperationReadInput;
    *inPlace = true;
    return noErr;
}
static OSStatus boundary(Driver d, ID id, UInt32 client, UInt32 op, UInt32 frames, Cycle info) {
    return noErr;
}
static OSStatus render(Driver d, ID id, ID stream, UInt32 client, UInt32 op,
                       UInt32 frames, Cycle info, void *buffer, void *secondary) {
    if (stream != Stream || !buffer || op != kAudioServerPlugInIOOperationReadInput)
        return kAudioHardwareIllegalOperationError;
    pull(buffer, frames);
    return noErr;
}

// 静态设备不支持动态创建设备或格式变更，接口与对象均常驻插件进程。
static OSStatus create(Driver d, CFDictionaryRef desc, const AudioServerPlugInClientInfo *c, ID *id) {
    return kAudioHardwareUnsupportedOperationError;
}
static OSStatus destroy(Driver d, ID id) { return kAudioHardwareUnsupportedOperationError; }
static OSStatus clientChange(Driver d, ID id, const AudioServerPlugInClientInfo *c) { return noErr; }
static OSStatus config(Driver d, ID id, UInt64 action, void *info) { return noErr; }
static ULONG retain(void *d) { return ++references; }
static ULONG release(void *d) { return --references; }
static HRESULT query(void *d, REFIID iid, LPVOID *out) {
    CFUUIDRef uuid = CFUUIDCreateFromUUIDBytes(NULL, iid);
    Boolean ok = CFEqual(uuid, IUnknownUUID) || CFEqual(uuid, kAudioServerPlugInDriverInterfaceUUID);
    CFRelease(uuid);
    *out = ok ? d : NULL;
    if (ok) retain(d);
    return ok ? S_OK : E_NOINTERFACE;
}
static AudioServerPlugInDriverInterface methods = {
    NULL, query, retain, release, initialize, create, destroy, clientChange, clientChange,
    config, config, has, writable, length, get, set, start, stop, timestamp,
    supports, boundary, render, boundary
};
static AudioServerPlugInDriverInterface *driver = &methods;
void *AnyDeckMicFactory(CFAllocatorRef allocator, CFUUIDRef type) {
    if (!CFEqual(type, kAudioServerPlugInTypeUUID)) return NULL;
    retain(&driver);
    return &driver;
}
