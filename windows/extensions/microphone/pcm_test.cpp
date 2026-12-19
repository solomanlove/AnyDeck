// 模拟驱动写入、非整包读取、断流和停止，不加载系统驱动。
#include <cassert>
#include <cstring>
#include "pcm_ring.h"

int main() {
  PcmRing ring{};
  unsigned char samples[PcmRing::packet];
  assert(!ring.push(nullptr, sizeof(samples)));
  assert(!ring.push(samples, 4));
  for (unsigned i = 1; i <= 8; ++i) {
    memset(samples, i, sizeof(samples));
    assert(ring.push(samples, sizeof(samples)));
  }
  ring.read(samples, 512);
  assert(samples[0] == 3);
  ring.read(samples, sizeof(samples));
  assert(samples[0] == 3 && samples[3328] == 4);
  for (int i = 0; i < 5; ++i) ring.read(samples, sizeof(samples));
  assert(samples[0] == 8 && samples[3328] == 0);
  ring.push(samples, sizeof(samples));
  ring.reset();
  ring.read(samples, sizeof(samples));
  for (auto sample : samples) assert(sample == 0);
}
