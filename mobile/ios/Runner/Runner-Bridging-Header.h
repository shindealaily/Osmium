#import "GeneratedPluginRegistrant.h"
#import <CoreVideo/CoreVideo.h>

int64_t OsmiumMac_CreateFrameSink(void *context, void (*frameReady)(void *));
void OsmiumMac_DestroyFrameSink(int64_t handle);
CVPixelBufferRef _Nullable OsmiumMac_CopyPixelBuffer(int64_t handle) CF_RETURNS_RETAINED;
int32_t OsmiumMac_IsHardwareDecodeSupported(int32_t codecId);
