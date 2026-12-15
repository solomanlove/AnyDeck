// 在普通测试进程加载打包后的插件，模拟 HAL 枚举、写入与实时拉取。无需系统安装。
#include <CoreAudio/AudioServerPlugIn.h>
#include <CoreFoundation/CFPlugInCOM.h>
#include <assert.h>
#include <stdio.h>

int main(int argc, char **argv) {
    assert(argc == 2);
    CFURLRef path = CFURLCreateFromFileSystemRepresentation(NULL, (UInt8 *)argv[1], strlen(argv[1]), true);
    CFPlugInRef plugin = CFPlugInCreate(NULL, path);
    assert(plugin);
    CFArrayRef ids = CFPlugInFindFactoriesForPlugInTypeInPlugIn(kAudioServerPlugInTypeUUID, plugin);
    assert(ids && CFArrayGetCount(ids) == 1);
    AudioServerPlugInDriverRef d = CFPlugInInstanceCreate(NULL, CFArrayGetValueAtIndex(ids, 0),
                                                         kAudioServerPlugInTypeUUID);
    assert(d);
    AudioServerPlugInHostInterface host = {0};
    assert(!(*d)->Initialize(d, &host));
    AudioObjectPropertyAddress a = {kAudioPlugInPropertyDeviceList, kAudioObjectPropertyScopeGlobal, 0};
    UInt32 size, device, stream;
    assert(!(*d)->GetPropertyData(d, kAudioObjectPlugInObject, 0, &a, 0, NULL, 4, &size, &device));
    a.mSelector = kAudioDevicePropertyStreams;
    a.mScope = kAudioObjectPropertyScopeOutput;
    assert(!(*d)->GetPropertyDataSize(d, device, 0, &a, 0, NULL, &size) && size == 0);
    a.mScope = kAudioObjectPropertyScopeInput;
    assert(!(*d)->GetPropertyData(d, device, 0, &a, 0, NULL, 4, &size, &stream));
    a.mScope = kAudioObjectPropertyScopeGlobal;
    a.mSelector = 'adm1';
    Boolean writable;
    assert(!(*d)->IsPropertySettable(d, device, 0, &a, &writable) && writable);
    assert(!(*d)->StartIO(d, device, 1));
    int16_t pcm[1920] = {16384, 0, -32768, -32768};
    CFDataRef packet = CFDataCreate(NULL, (UInt8 *)pcm, sizeof(pcm));
    CFDataRef empty = CFDataCreate(NULL, NULL, 0);
    CFDataRef bad = CFDataCreate(NULL, (UInt8 *)pcm, 1);
    assert((*d)->SetPropertyData(d, device, 0, &a, 0, NULL, sizeof(bad), &bad));
    float out[1024];
    AudioServerPlugInIOCycleInfo cycle = {0};
    for (int i = 0; i < 100; ++i) {
        assert(!(*d)->SetPropertyData(d, device, 0, &a, 0, NULL, sizeof(packet), &packet));
        if (i == 99) assert(!(*d)->SetPropertyData(d, device, 0, &a, 0, NULL, sizeof(empty), &empty));
        assert(!(*d)->DoIOOperation(d, device, stream, 1, kAudioServerPlugInIOOperationReadInput,
                                    1024, &cycle, out, NULL));
        assert(out[0] == (i == 99 ? 0.f : .25f));
        assert(out[1] == (i == 99 ? 0.f : -1.f));
        for (int j = 2; j < 1024; ++j) assert(out[j] == 0);
    }
    assert(!(*d)->StopIO(d, device, 1));
    (*d)->Release(d);
    CFRelease(bad);
    CFRelease(empty);
    CFRelease(packet);
    CFRelease(ids);
    CFRelease(plugin);
    CFRelease(path);
    puts("AnyDeck Microphone HAL OK");
}
