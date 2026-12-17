// Linux 使用系统 FFmpeg 解码 scrcpy H.264，并通过 ALSA 非阻塞输出双声道 PCM。
#include <alsa/asoundlib.h>
#include <libavcodec/avcodec.h>
#include <libswscale/swscale.h>

typedef struct {
  AVCodecContext *codec;
  AVPacket *packet;
  AVFrame *frame;
  struct SwsContext *scale;
} LinuxDecoder;

void linux_decoder_free(LinuxDecoder *d) {
  if (!d) return;
  avcodec_free_context(&d->codec);
  av_packet_free(&d->packet);
  av_frame_free(&d->frame);
  sws_freeContext(d->scale);
  av_free(d);
}

LinuxDecoder *linux_decoder_new(void) {
  const AVCodec *codec = avcodec_find_decoder(AV_CODEC_ID_H264);
  if (!codec) return NULL;
  LinuxDecoder *d = av_mallocz(sizeof(*d));
  if (!d) return NULL;
  d->codec = avcodec_alloc_context3(codec);
  d->packet = av_packet_alloc();
  d->frame = av_frame_alloc();
  if (!d->codec || !d->packet || !d->frame) goto error;
  // 配置包可仅含 SPS/PPS，禁用帧并行避免给交互画面增加多帧等待。
  d->codec->flags2 |= AV_CODEC_FLAG2_CHUNKS;
  d->codec->thread_type = FF_THREAD_SLICE;
  d->codec->thread_count = 2;
  d->codec->max_pixels = 16777216;
  if (avcodec_open2(d->codec, codec, NULL) < 0) goto error;
  return d;
error:
  linux_decoder_free(d);
  return NULL;
}

// av_new_packet 同时保证 FFmpeg 要求的输入尾部零填充。
int linux_send(LinuxDecoder *d, const uint8_t *data, int size) {
  if (av_new_packet(d->packet, size) < 0) return -1;
  memcpy(d->packet->data, data, size);
  int result = avcodec_send_packet(d->codec, d->packet);
  av_packet_unref(d->packet);
  return result;
}

int linux_receive(LinuxDecoder *d, uint32_t *width, uint32_t *height) {
  int result = avcodec_receive_frame(d->codec, d->frame);
  if (result == AVERROR(EAGAIN)) return 0;
  if (result < 0) return result;
  *width = d->frame->width;
  *height = d->frame->height;
  return 1;
}

int linux_convert(LinuxDecoder *d, uint8_t *rgba) {
  AVFrame *f = d->frame;
  d->scale = sws_getCachedContext(d->scale, f->width, f->height, f->format,
      f->width, f->height, AV_PIX_FMT_RGBA, SWS_FAST_BILINEAR, NULL, NULL, NULL);
  if (!d->scale) return -1;
  uint8_t *dst[4] = {rgba};
  int stride[4] = {f->width * 4};
  return sws_scale(d->scale, (const uint8_t *const *)f->data, f->linesize,
                   0, f->height, dst, stride) == f->height ? 0 : -1;
}

snd_pcm_t *linux_pcm_new(void) {
  snd_pcm_t *pcm = NULL;
  if (snd_pcm_open(&pcm, "default", SND_PCM_STREAM_PLAYBACK, SND_PCM_NONBLOCK) < 0)
    return NULL;
  if (snd_pcm_set_params(pcm, SND_PCM_FORMAT_S16_LE, SND_PCM_ACCESS_RW_INTERLEAVED,
                         2, 48000, 1, 80000) < 0) {
    snd_pcm_close(pcm);
    return NULL;
  }
  return pcm;
}

int linux_pcm_write(snd_pcm_t *pcm, const uint8_t *data, size_t frames) {
  // 队列满时丢弃余量，不阻塞网络读取。欠载交给 ALSA 恢复。
  while (frames) {
    snd_pcm_sframes_t n = snd_pcm_writei(pcm, data, frames);
    if (n == -EAGAIN || n == 0) return 0;
    if (n < 0) return snd_pcm_recover(pcm, n, 1);
    frames -= n;
    data += n * 4;
  }
  return 0;
}

void linux_pcm_free(snd_pcm_t *pcm) {
  snd_pcm_drop(pcm);
  snd_pcm_close(pcm);
}
