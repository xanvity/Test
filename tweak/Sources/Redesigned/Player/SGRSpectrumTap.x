// Reads the final speaker-bound audio for the player's shader, only while the visualizer is active.
#import <Foundation/Foundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <stdatomic.h>
#import <string.h>
#import "Shared/Audio/SGAudioPipeline.h"
#import "Redesigned/Player/SGRSpectrum.h"
#import "Core/SGLog.h"

enum { kMonoFrames = 4096 };
static atomic_uint_fast64_t sg_layout, sg_rateBits;
static float sg_mono[kMonoFrames];

static void storeRate(double rate) {
    uint64_t bits = 0; memcpy(&bits, &rate, sizeof bits);
    atomic_store_explicit(&sg_rateBits, bits, memory_order_release);
}
static double readRate(void) {
    uint64_t bits = atomic_load_explicit(&sg_rateBits, memory_order_acquire);
    double rate = 0; memcpy(&rate, &bits, sizeof rate); return rate;
}
static void prepareOutput(AudioUnit unit) {
    AudioStreamBasicDescription format = {0}; UInt32 size = sizeof format;
    OSStatus status = AudioUnitGetProperty(unit, kAudioUnitProperty_StreamFormat,
        kAudioUnitScope_Output, 0, &format, &size);
    UInt32 bytes = format.mBitsPerChannel / 8;
    BOOL supported = status == noErr && format.mFormatID == kAudioFormatLinearPCM &&
        format.mSampleRate > 0 && format.mChannelsPerFrame > 0 && format.mChannelsPerFrame <= 8 &&
        (bytes == 2 || bytes == 4) &&
        ((format.mFormatFlags & kAudioFormatFlagIsFloat) ||
         (format.mFormatFlags & kAudioFormatFlagIsSignedInteger));
    if (!supported) {
        atomic_store_explicit(&sg_layout, 0, memory_order_release);
        SGLog(@"player shader: unsupported output format for spectrum tap");
        return;
    }
    uint64_t layout = (uint64_t)format.mFormatFlags |
        ((uint64_t)(format.mChannelsPerFrame & 0xffff) << 32) | ((uint64_t)bytes << 48);
    atomic_store_explicit(&sg_layout, layout, memory_order_release);
    storeRate(format.mSampleRate);
    SGLog(@"player shader: spectrum tap ready at %.0f Hz", format.mSampleRate);
}
static inline float sampleAt(const void *data, UInt32 index, UInt32 bytes, BOOL isFloat) {
    if (bytes == 4) {
        if (isFloat) return ((const float *)data)[index];
        return (float)((double)((const int32_t *)data)[index] / 2147483648.0);
    }
    return (float)((const int16_t *)data)[index] / 32768.0f;
}
static OSStatus rendered(void *context, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *time,
                         UInt32 bus, UInt32 frames, AudioBufferList *data) {
    if (!SGRSpectrumEnabled() || !flags || !data || !frames || bus != 0 ||
        !(*flags & kAudioUnitRenderAction_PostRender) ||
        (*flags & (kAudioUnitRenderAction_PostRenderError | kAudioUnitRenderAction_OutputIsSilence)) ||
        !data->mNumberBuffers) return noErr;
    uint64_t layout = atomic_load_explicit(&sg_layout, memory_order_acquire);
    UInt32 formatFlags = (UInt32)layout, channels = (UInt32)(layout >> 32) & 0xffff;
    UInt32 bytes = (UInt32)(layout >> 48); double rate = readRate();
    if (!layout || !channels || !bytes || rate <= 0) return noErr;
    BOOL split = (formatFlags & kAudioFormatFlagIsNonInterleaved) != 0;
    BOOL isFloat = (formatFlags & kAudioFormatFlagIsFloat) != 0;
    BOOL fits = split ? data->mNumberBuffers == channels :
        data->mNumberBuffers == 1 && data->mBuffers[0].mNumberChannels == channels;
    for (UInt32 b = 0; fits && b < data->mNumberBuffers; b++)
        fits = data->mBuffers[b].mData &&
            data->mBuffers[b].mDataByteSize >= frames * bytes * (split ? 1 : channels);
    if (!fits) return noErr;
    const void *left = data->mBuffers[0].mData;
    const void *right = split && channels > 1 ? data->mBuffers[1].mData : left;
    UInt32 stride = split ? 1 : channels, rightOffset = !split && channels > 1 ? 1 : 0;
    for (UInt32 done = 0; done < frames;) {
        UInt32 count = MIN(frames - done, (UInt32)kMonoFrames);
        for (UInt32 i = 0; i < count; i++) {
            UInt32 at = (done + i) * stride;
            sg_mono[i] = 0.5f * (sampleAt(left, at, bytes, isFloat) +
                sampleAt(right, at + rightOffset, bytes, isFloat));
        }
        SGRSpectrumFeed(sg_mono, count, rate); done += count;
    }
    return noErr;
}
%ctor {
    static const SGAudioProcessor processor = {prepareOutput, rendered};
    if (!SGAudioPipelineRegister(SGAudioStageVisualizer, &processor))
        SGLog(@"player shader: output tap registration failed");
}
