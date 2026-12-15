// 只按固定 UID 和版本化属性定位驱动，不切换系统默认设备。
#include <CoreAudio/CoreAudio.h>

static const AudioObjectPropertyAddress packet = {
    'adm1', kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain
};

AudioDeviceID anydeck_mic_lookup(void) {
    AudioObjectPropertyAddress lookup = {
        kAudioHardwarePropertyTranslateUIDToDevice,
        kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain
    };
    CFStringRef uid = CFSTR("com.github.anydeck.microphone.input");
    AudioDeviceID id = kAudioObjectUnknown;
    UInt32 size = sizeof(id);
    Boolean writable = false;
    if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &lookup, sizeof(uid),
                                   &uid, &size, &id) || !id ||
        AudioObjectIsPropertySettable(id, &packet, &writable) || !writable) return 0;
    return id;
}

// 自定义属性由 HAL 跨进程传输，零长度包通知驱动丢弃未消费的样本。
OSStatus anydeck_mic_send(AudioDeviceID id, const uint8_t *pcm, UInt32 count) {
    CFDataRef bytes = CFDataCreate(NULL, pcm, count);
    if (!bytes) return kAudioHardwareUnspecifiedError;
    OSStatus result = AudioObjectSetPropertyData(id, &packet, 0, NULL, sizeof(bytes), &bytes);
    CFRelease(bytes);
    return result;
}
