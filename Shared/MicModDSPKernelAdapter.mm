#import "MicModDSPKernelAdapter.h"
#import "MicModDSPKernel.hpp"
#include <memory>

@implementation MicModDSPKernelAdapter {
    std::shared_ptr<MicModDSP::Kernel> _kernel;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _kernel = std::make_shared<MicModDSP::Kernel>();
    }
    return self;
}

- (void)allocateRenderResourcesWithChannels:(NSInteger)channels sampleRate:(double)sampleRate {
    _kernel->init((int)channels, sampleRate);
}

- (void)reset {
    _kernel->reset();
}

- (void)setParameterWithAddress:(AUParameterAddress)address value:(AUValue)value {
    _kernel->setParameter(address, value);
}

- (AUValue)valueForParameterWithAddress:(AUParameterAddress)address {
    return _kernel->getParameter(address);
}

- (float)inputPeak {
    return _kernel->getInputPeak();
}

- (float)outputPeak {
    return _kernel->getOutputPeak();
}

- (float)evaluateCurveDbAtFrequency:(float)freq mode:(NSInteger)mode {
    return _kernel->evaluateCurveDb(freq, (int)mode);
}

- (NSArray<NSString *> *)sourceMicNames {
    NSMutableArray<NSString *> *arr = [NSMutableArray array];
    for (const auto& p : MicModDSP::getSourceMicProfiles()) {
        [arr addObject:[NSString stringWithUTF8String:p.name]];
    }
    return arr;
}

- (NSArray<NSString *> *)modeledMicNames {
    NSMutableArray<NSString *> *arr = [NSMutableArray array];
    for (const auto& p : MicModDSP::getModeledMicProfiles()) {
        [arr addObject:[NSString stringWithUTF8String:p.name]];
    }
    return arr;
}

- (NSArray<NSString *> *)modeledMicCategories {
    NSMutableArray<NSString *> *arr = [NSMutableArray array];
    for (const auto& p : MicModDSP::getModeledMicProfiles()) {
        [arr addObject:[NSString stringWithUTF8String:p.category]];
    }
    return arr;
}

- (NSInteger)allowedPatternsMaskForSourceMic:(NSInteger)index {
    const auto& list = MicModDSP::getSourceMicProfiles();
    if (index < 0 || index >= (NSInteger)list.size()) return 0b1111;
    return list[index].allowedPatternsMask;
}

- (NSInteger)allowedPatternsMaskForModeledMic:(NSInteger)index {
    const auto& list = MicModDSP::getModeledMicProfiles();
    if (index < 0 || index >= (NSInteger)list.size()) return 0b1111;
    return list[index].allowedPatternsMask;
}

- (AUInternalRenderBlock)internalRenderBlock {
    std::shared_ptr<MicModDSP::Kernel> kernel = _kernel;

    return ^AUAudioUnitStatus(
        AudioUnitRenderActionFlags *actionFlags,
        const AudioTimeStamp *timestamp,
        AUAudioFrameCount frameCount,
        NSInteger outputBusNumber,
        AudioBufferList *outputData,
        const AURenderEvent *realtimeEventListHead,
        AURenderPullInputBlock pullInputBlock
    ) {
        if (!pullInputBlock || !outputData || frameCount == 0) {
            return kAudioUnitErr_NoConnection;
        }

        // Process real-time AUParameterEvents from Logic Pro automation
        const AURenderEvent *event = realtimeEventListHead;
        while (event != nullptr) {
            if (event->head.eventType == AURenderEventParameter ||
                event->head.eventType == AURenderEventParameterRamp) {
                kernel->setParameter(event->parameter.parameterAddress, event->parameter.value);
            }
            event = event->head.next;
        }

        AudioUnitRenderActionFlags pullFlags = 0;
        AUAudioUnitStatus err = pullInputBlock(&pullFlags, timestamp, frameCount, 0, outputData);
        if (err != noErr) {
            return err;
        }

        const UInt32 numBuffers = outputData->mNumberBuffers;
        if (numBuffers == 0 || outputData->mBuffers[0].mData == nullptr) {
            return kAudioUnitErr_InvalidParameter;
        }

        float *ch0 = static_cast<float *>(outputData->mBuffers[0].mData);
        float *ch1 = (numBuffers > 1 && outputData->mBuffers[1].mData != nullptr)
                     ? static_cast<float *>(outputData->mBuffers[1].mData)
                     : nullptr;

        // If Logic Pro opened a 1->2 Mono-to-Stereo bus where ch1 is empty, point inR to ch0
        const float *inR = ch1 ? ch1 : (numBuffers > 1 ? ch0 : nullptr);
        kernel->process(ch0, inR, ch0, ch1, (int)frameCount);

        return noErr;
    };
}

@end
