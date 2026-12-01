#include "IosSoftwareVideoDecoder.h"
#include "OsmiumProtocol.h"

#include <CoreFoundation/CoreFoundation.h>
#include <cerrno>
#include <cstring>
#include <limits>

extern "C"
{
#include <libavcodec/avcodec.h>
#include <libswscale/swscale.h>
}

namespace osmium::mobile
{
    IosSoftwareVideoDecoder::~IosSoftwareVideoDecoder()
    {
        if (m_Pool) CVPixelBufferPoolRelease(m_Pool);
        sws_freeContext(m_Converter);
        av_packet_free(&m_Packet);
        av_frame_free(&m_Frame);
        avcodec_free_context(&m_Codec);
    }

    bool IosSoftwareVideoDecoder::Open(uint8_t codecId)
    {
        const AVCodec* codec = nullptr;
        switch (static_cast<proto::VideoCodecId>(codecId))
        {
            case proto::VideoCodecId::H264: codec = avcodec_find_decoder(AV_CODEC_ID_H264); break;
            case proto::VideoCodecId::HEVC: codec = avcodec_find_decoder(AV_CODEC_ID_HEVC); break;
            case proto::VideoCodecId::AV1: codec = avcodec_find_decoder_by_name("libdav1d"); break;
            default: return false;
        }
        if (!codec) return false;
        m_Codec = avcodec_alloc_context3(codec);
        m_Frame = av_frame_alloc();
        m_Packet = av_packet_alloc();
        if (!m_Codec || !m_Frame || !m_Packet) return false;
        m_Codec->flags |= AV_CODEC_FLAG_LOW_DELAY;
        m_Codec->thread_count = 2;
        m_Codec->thread_type = FF_THREAD_SLICE;
        m_Codec->max_pixels = 8192LL * 4320;
        m_Codec->pkt_timebase = {1, 1000000};
        return avcodec_open2(m_Codec, codec, nullptr) == 0;
    }

    void IosSoftwareVideoDecoder::Flush()
    {
        avcodec_flush_buffers(m_Codec);
    }

    CVPixelBufferRef IosSoftwareVideoDecoder::Decode(
        const AssembledVideoFrame& input, uint64_t& outCaptureUs, bool& error)
    {
        outCaptureUs = 0;
        error = true;
        if (input.payload.size() > static_cast<size_t>(std::numeric_limits<int>::max()) ||
            av_new_packet(m_Packet, static_cast<int>(input.payload.size())) < 0)
            return nullptr;

        std::memcpy(m_Packet->data, input.payload.data(), input.payload.size());
        m_Packet->pts = static_cast<int64_t>(input.captureTimeUs);
        if (input.isKeyFrame) m_Packet->flags |= AV_PKT_FLAG_KEY;
        const int sent = avcodec_send_packet(m_Codec, m_Packet);
        av_packet_unref(m_Packet);
        if (sent < 0) return nullptr;

        CVPixelBufferRef latest = nullptr;
        int status;
        while ((status = avcodec_receive_frame(m_Codec, m_Frame)) == 0)
        {
            if (auto pixelBuffer = ConvertFrame())
            {
                if (latest) CVPixelBufferRelease(latest);
                latest = pixelBuffer;
                outCaptureUs = m_Frame->pts > 0 ? static_cast<uint64_t>(m_Frame->pts) : input.captureTimeUs;
            }
            av_frame_unref(m_Frame);
        }
        error = status != AVERROR(EAGAIN) && status != AVERROR_EOF;
        return latest;
    }

    CVPixelBufferRef IosSoftwareVideoDecoder::ConvertFrame()
    {
        const int width = m_Frame->width;
        const int height = m_Frame->height;
        if (width <= 0 || height <= 0) return nullptr;
        if (!m_Pool || m_Width != width || m_Height != height)
        {
            if (m_Pool) CVPixelBufferPoolRelease(m_Pool);
            m_Pool = nullptr;
            const int32_t format = kCVPixelFormatType_32BGRA;
            CFNumberRef w = CFNumberCreate(nullptr, kCFNumberIntType, &width);
            CFNumberRef h = CFNumberCreate(nullptr, kCFNumberIntType, &height);
            CFNumberRef f = CFNumberCreate(nullptr, kCFNumberSInt32Type, &format);
            CFDictionaryRef surface = CFDictionaryCreate(nullptr, nullptr, nullptr, 0,
                &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
            const void* keys[] = {kCVPixelBufferWidthKey, kCVPixelBufferHeightKey, kCVPixelBufferPixelFormatTypeKey,
                                  kCVPixelBufferIOSurfacePropertiesKey, kCVPixelBufferMetalCompatibilityKey};
            const void* values[] = {w, h, f, surface, kCFBooleanTrue};
            CFDictionaryRef attrs = CFDictionaryCreate(nullptr, keys, values, 5,
                &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
            const auto status = CVPixelBufferPoolCreate(nullptr, nullptr, attrs, &m_Pool);
            CFRelease(attrs);
            CFRelease(surface);
            CFRelease(f);
            CFRelease(h);
            CFRelease(w);
            if (status != kCVReturnSuccess) return nullptr;
            m_Width = width;
            m_Height = height;
        }

        m_Converter = sws_getCachedContext(m_Converter, width, height,
            static_cast<AVPixelFormat>(m_Frame->format), width, height, AV_PIX_FMT_BGRA,
            SWS_FAST_BILINEAR, nullptr, nullptr, nullptr);
        if (!m_Converter) return nullptr;
        const int color = m_Frame->colorspace == AVCOL_SPC_BT709 ? SWS_CS_ITU709 :
            (m_Frame->colorspace == AVCOL_SPC_BT2020_NCL ? SWS_CS_BT2020 : SWS_CS_DEFAULT);
        const auto* matrix = sws_getCoefficients(color);
        sws_setColorspaceDetails(m_Converter, matrix, m_Frame->color_range == AVCOL_RANGE_JPEG,
                                 matrix, 1, 0, 1 << 16, 1 << 16);

        CVPixelBufferRef output = nullptr;
        if (CVPixelBufferPoolCreatePixelBuffer(nullptr, m_Pool, &output) != kCVReturnSuccess) return nullptr;
        if (CVPixelBufferLockBaseAddress(output, 0) != kCVReturnSuccess)
        {
            CVPixelBufferRelease(output);
            return nullptr;
        }
        uint8_t* planes[4] = {static_cast<uint8_t*>(CVPixelBufferGetBaseAddress(output))};
        const int strides[4] = {static_cast<int>(CVPixelBufferGetBytesPerRow(output))};
        const auto rows = sws_scale(m_Converter, m_Frame->data, m_Frame->linesize, 0, height, planes, strides);
        CVPixelBufferUnlockBaseAddress(output, 0);
        if (rows != height)
        {
            CVPixelBufferRelease(output);
            return nullptr;
        }
        return output;
    }
}
