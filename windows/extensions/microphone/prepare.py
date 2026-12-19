"""在独立构建目录把固定版本的 WaveRT 示例改为仅采集的 AnyDeck 麦克风。"""
from pathlib import Path
import re
import shutil
import sys

root = Path(sys.argv[1])
source = root / 'Source'
main = source / 'Main'
for header in Path(__file__).parent.glob('pcm_*.h'):
    shutil.copy2(header, source / 'Inc')

def change(path, before, after):
    text = path.read_text()
    assert text.count(before) == 1, before
    path.write_text(text.replace(before, after))

# 不注册播放设备，不使用示例的文件输出路径。
change(main / 'adapter.cpp',
       'InstallAllRenderFilters(DeviceObject, Irp, pAdapterCommon);', 'STATUS_SUCCESS;')
stream = main / 'minwavertstream.cpp'
change(stream, '#include <limits.h>', '#include <limits.h>\n#include "pcm_port.h"')
change(stream, 'RtlZeroMemory(m_pDmaBuffer + bufferOffset, runWrite);',
       'ReadAnyDeckPcm(m_pDmaBuffer + bufferOffset, runWrite);')
change(stream, 'm_SaveData.WriteData(m_pDmaBuffer + bufferOffset, runWrite);', '(void)runWrite;')

# 只公布输入协议实际支持的格式，阻止错误的采样率或声道直接进入 DMA。
table = source / 'Filters/micarraywavtable.h'
text = table.read_text()
start = text.index('{', text.index('MicArrayPinSupportedDeviceFormats[]')) + 1
end = text.index('};', start)
pcm = text[text.index('    {', text.index('// 48 KHz, 16-bit')):text.index('    //---', text.index('48000 * 2 * 2'))]
assert '48000 * 2 * 2' in pcm
text = text[:start] + '\n' + pcm + text[end:]
start = text.index('{', text.index('MicArrayPinSupportedDeviceModes[]')) + 1
end = text.index('};', start)
table.write_text(text[:start] + '''
    { STATIC_AUDIO_SIGNALPROCESSINGMODE_RAW, &MicArrayPinSupportedDeviceFormats[0].DataFormat },
''' + text[end:])
change(table, 'MICARRAY_32_BITS_PER_SAMPLE_PCM         32', 'MICARRAY_32_BITS_PER_SAMPLE_PCM         16')
item = 'static\nVIRTUALAUDIODRIVER_PROPERTY_ITEM PropertiesMicArrayWaveFilter[] =\n{'
change(table, item, '#include "pcm_property.h"\n' + item + '''
    {{&AnyDeckPcm, 0, KSPROPERTY_TYPE_SET, AnyDeckSetPcm}, 0, 0, NULL, NULL, NULL, NULL, 0},
    {{&AnyDeckPcm, 1, KSPROPERTY_TYPE_SET, AnyDeckSetPcm}, 0, 0, NULL, NULL, NULL, NULL, 0},''')

inf = (main / 'VirtualAudioDriver.inx').read_text(encoding='utf-16')
inf = re.sub('virtualaudiodriver', 'AnyDeckMicrophone', inf, flags=re.I)
inf = re.sub(r'^AddInterface=.*Speaker.*$', '', inf, flags=re.M)
inf = re.sub(r'Virtual (Audio|Mic) Driver by MTT', 'AnyDeck Microphone', inf)
inf = inf.replace('MikeTheTech', 'AnyDeck').replace('$ARCH$', 'amd64').replace('$KMDFVERSION$', '1.33')
(root / 'AnyDeckMicrophone.inf').write_text(inf, encoding='utf-16')
