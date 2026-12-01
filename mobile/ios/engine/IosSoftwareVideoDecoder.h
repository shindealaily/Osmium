#pragma once

#include "VideoReassembler.h"
#include <CoreVideo/CoreVideo.h>

struct AVCodecContext;
struct AVFrame;
struct AVPacket;
struct SwsContext;

namespace osmium::mobile
{
    class IosSoftwareVideoDecoder
    {
    public:
        IosSoftwareVideoDecoder() = default;
        ~IosSoftwareVideoDecoder();
        IosSoftwareVideoDecoder(const IosSoftwareVideoDecoder&) = delete;
        IosSoftwareVideoDecoder& operator=(const IosSoftwareVideoDecoder&) = delete;

        bool Open(uint8_t codecId);
        // Returns the latest decoded frame (+1), or null when the decoder needs more input.
        CVPixelBufferRef Decode(const AssembledVideoFrame& input, uint64_t& outCaptureUs, bool& error);
        void Flush();

    private:
        CVPixelBufferRef ConvertFrame();

        AVCodecContext* m_Codec = nullptr;
        AVFrame* m_Frame = nullptr;
        AVPacket* m_Packet = nullptr;
        SwsContext* m_Converter = nullptr;
        CVPixelBufferPoolRef m_Pool = nullptr;
        int m_Width = 0;
        int m_Height = 0;
    };
}
