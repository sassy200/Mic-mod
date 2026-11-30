#import <Foundation/Foundation.h>
#import <AudioToolbox/AudioToolbox.h>

NS_ASSUME_NONNULL_BEGIN

@interface MicModDSPKernelAdapter : NSObject

@property (nonatomic, readonly) float inputPeak;
@property (nonatomic, readonly) float outputPeak;

- (void)allocateRenderResourcesWithChannels:(NSInteger)channels sampleRate:(double)sampleRate;
- (void)reset;
- (void)setParameterWithAddress:(AUParameterAddress)address value:(AUValue)value;
- (AUValue)valueForParameterWithAddress:(AUParameterAddress)address;
- (float)evaluateCurveDbAtFrequency:(float)freq mode:(NSInteger)mode;

- (NSArray<NSString *> *)sourceMicNames;
- (NSArray<NSString *> *)modeledMicNames;
- (NSArray<NSString *> *)modeledMicCategories;
- (NSInteger)allowedPatternsMaskForSourceMic:(NSInteger)index;
- (NSInteger)allowedPatternsMaskForModeledMic:(NSInteger)index;

- (AUInternalRenderBlock)internalRenderBlock;

@end

NS_ASSUME_NONNULL_END
