// 固定容量的 48 kHz 双声道 PCM 队列。驱动调用方持有自旋锁，不分配内存。
#pragma once
struct PcmRing {
  enum : unsigned { packet = 3840, capacity = packet * 6 };
  unsigned char data[capacity];
  unsigned head;
  unsigned size;

  void reset() {
    memset(data, 0, capacity);
    head = size = 0;
  }

  // 每包 20 ms。满时只保留最近 120 ms，禁止不完整的立体声帧。
  bool push(const void* input, unsigned bytes) {
    if (!input || bytes != packet) return false;
    unsigned tail = (head + size) % capacity;
    unsigned first = capacity - tail;
    if (first > bytes) first = bytes;
    memcpy(data + tail, input, first);
    memcpy(data, static_cast<const unsigned char*>(input) + first, bytes - first);
    size += bytes;
    if (size > capacity) {
      head = (head + size - capacity) % capacity;
      size = capacity;
    }
    return true;
  }

  void read(unsigned char* output, unsigned bytes) {
    unsigned count = size < bytes ? size : bytes;
    unsigned first = capacity - head;
    if (first > count) first = count;
    memcpy(output, data + head, first);
    memcpy(output + first, data, count - first);
    memset(output + count, 0, bytes - count);
    head = (head + count) % capacity;
    size -= count;
  }
};
