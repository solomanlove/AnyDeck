// 通过最小 FFmpeg 解码模块把 AirPlay AAC-ELD、AAC-LC 和 ALAC 转成交错立体声 PCM。
#include <libavcodec/avcodec.h>
#include <libavutil/intreadwrite.h>
#include <libswresample/swresample.h>

typedef struct {
    AVCodecContext *decoder;
    AVPacket *packet;
    AVFrame *frame;
    SwrContext *converter;
} AirplayAudio;

void anydeck_audio_free(AirplayAudio *ctx) {
    if (!ctx) return;
    swr_free(&ctx->converter);
    avcodec_free_context(&ctx->decoder);
    av_packet_free(&ctx->packet);
    av_frame_free(&ctx->frame);
    free(ctx);
}

AirplayAudio *anydeck_audio_create(uint8_t type, uint16_t samples) {
    if (type != 8 && type != 4 && type != 2) return NULL;
    const AVCodec *codec = avcodec_find_decoder(type == 2 ? AV_CODEC_ID_ALAC : AV_CODEC_ID_AAC);
    if (!codec) return NULL;
    AirplayAudio *ctx = calloc(1, sizeof(*ctx));
    if (!ctx) return NULL;
    ctx->packet = av_packet_alloc();
    ctx->frame = av_frame_alloc();
    AVCodecContext *dec = ctx->decoder = avcodec_alloc_context3(codec);
    if (!dec || !ctx->packet || !ctx->frame) goto fail;
    dec->sample_rate = 44100;
    av_channel_layout_default(&dec->ch_layout, 2);
    dec->extradata_size = type == 2 ? 36 : type == 8 ? 4 : 2;
    dec->extradata = av_mallocz(dec->extradata_size + AV_INPUT_BUFFER_PADDING_SIZE);
    if (!dec->extradata) goto fail;
    if (type == 2) {
        // ALAC 解码器要求带 atom 头的 36 字节配置。
        uint8_t *data = dec->extradata;
        AV_WB32(data, 36);
        memcpy(data + 4, "alac", 4);
        AV_WB32(data + 12, samples ? samples : 352);
        data[17] = 16;
        data[18] = 40;
        data[19] = 10;
        data[20] = 14;
        data[21] = 2;
        AV_WB16(data + 22, 255);
        AV_WB32(data + 32, 44100);
    } else if (type == 8) {
        const uint8_t config[] = {0xf8, 0xe8, 0x50, 0x00};
        memcpy(dec->extradata, config, sizeof(config));
    } else {
        dec->extradata[0] = 0x12;
        dec->extradata[1] = 0x10;
    }
    if (avcodec_open2(dec, codec, NULL) < 0) goto fail;
    return ctx;
fail:
    anydeck_audio_free(ctx);
    return NULL;
}

// 一个输入包最多产生一帧立体声音频。返回实际写入的字节数。
int anydeck_audio_decode(AirplayAudio *ctx, const uint8_t *data, int len,
                         uint8_t *pcm, int capacity) {
    if (!ctx || !data || !pcm || len <= 0 || len > 4096 || capacity < 4) return -1;
    av_packet_unref(ctx->packet);
    if (av_new_packet(ctx->packet, len) < 0) return -1;
    memcpy(ctx->packet->data, data, len);
    if (avcodec_send_packet(ctx->decoder, ctx->packet) < 0) return -1;
    AVFrame *in = ctx->frame;
    const int result = avcodec_receive_frame(ctx->decoder, in);
    if (result == AVERROR(EAGAIN)) return 0;
    if (result < 0 || in->sample_rate != 44100 || in->ch_layout.nb_channels != 2) return -1;
    if (!ctx->converter) {
        AVChannelLayout layout = AV_CHANNEL_LAYOUT_STEREO;
        if (swr_alloc_set_opts2(&ctx->converter, &layout, AV_SAMPLE_FMT_S16, 48000,
                &in->ch_layout, in->format, in->sample_rate, 0, NULL) < 0 ||
            swr_init(ctx->converter) < 0) {
            swr_free(&ctx->converter);
            return -1;
        }
    }
    const int frames = swr_convert(ctx->converter, &pcm, capacity / 4,
                                   (const uint8_t **)in->extended_data, in->nb_samples);
    return frames < 0 ? -1 : frames * 4;
}
