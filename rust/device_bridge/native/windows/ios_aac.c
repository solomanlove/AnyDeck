// 录屏时将 USB 或 AirPlay 的 48 kHz 双声道 PCM 转为 AAC-LC。
#include <libavcodec/avcodec.h>
#include <libavutil/intreadwrite.h>

typedef struct {
    AVCodecContext *encoder;
    AVFrame *frame;
    AVPacket *packet;
    int64_t next;
} IosAac;

void anydeck_aac_close(IosAac *ctx) {
    if (!ctx) return;
    avcodec_free_context(&ctx->encoder);
    av_frame_free(&ctx->frame);
    av_packet_free(&ctx->packet);
    free(ctx);
}

IosAac *anydeck_aac_open(void) {
    const AVCodec *codec = avcodec_find_encoder(AV_CODEC_ID_AAC);
    if (!codec) return NULL;
    IosAac *ctx = calloc(1, sizeof(*ctx));
    if (!ctx) return NULL;
    AVCodecContext *enc = ctx->encoder = avcodec_alloc_context3(codec);
    AVFrame *frame = ctx->frame = av_frame_alloc();
    ctx->packet = av_packet_alloc();
    if (!enc || !frame || !ctx->packet) goto fail;
    enc->sample_rate = frame->sample_rate = 48000;
    enc->sample_fmt = frame->format = AV_SAMPLE_FMT_FLTP;
    enc->ch_layout = frame->ch_layout = (AVChannelLayout)AV_CHANNEL_LAYOUT_STEREO;
    enc->time_base = (AVRational){1, 48000};
    enc->bit_rate = 128000;
    frame->nb_samples = 1024;
    if (avcodec_open2(enc, codec, NULL) < 0 || enc->frame_size != 1024 ||
        av_frame_get_buffer(frame, 0) < 0) goto fail;
    return ctx;
fail:
    anydeck_aac_close(ctx);
    return NULL;
}

// 每次提交固定 1024 帧。空指针用于收尾，把编码器内的延迟帧全部取出。
int anydeck_aac_encode(IosAac *ctx, const uint8_t *pcm, uint8_t *output, int capacity) {
    AVFrame *frame = ctx->frame;
    if (pcm) {
        if (av_frame_make_writable(frame) < 0) return -1;
        for (int i = 0; i < 1024; ++i) {
            for (int channel = 0; channel < 2; ++channel)
                ((float*)frame->data[channel])[i] =
                    (int16_t)AV_RL16(pcm + i * 4 + channel * 2) / 32768.0f;
        }
        frame->pts = ctx->next;
        ctx->next += 1024;
    }
    int result = avcodec_send_frame(ctx->encoder, pcm ? frame : NULL);
    if (result < 0 && result != AVERROR_EOF) return -1;
    result = avcodec_receive_packet(ctx->encoder, ctx->packet);
    if (result == AVERROR(EAGAIN) || result == AVERROR_EOF) return 0;
    if (result < 0 || ctx->packet->size > capacity) return -1;
    // AAC 原生编码器第一帧为预热帧。
    int count = ctx->packet->pts < 0 ? 0 : ctx->packet->size;
    memcpy(output, ctx->packet->data, count);
    av_packet_unref(ctx->packet);
    return count;
}
