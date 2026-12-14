#import <Foundation/Foundation.h>
#import <CoreAudio/CoreAudio.h>
#include "Equalizer.h"

NS_ASSUME_NONNULL_BEGIN

extern NSString *const MRSinkUID;
extern NSString *const MRBundleID;

typedef NS_ENUM(NSInteger, MRRouteSource) {
    MRRouteSourceAppleMusic,
    MRRouteSourceSpotify,
    MRRouteSourceMusicApps,
    MRRouteSourceSystemMix,
};

typedef struct {
    double sampleRate;
    UInt32 bitsPerChannel;
    UInt32 bitsPerFrame;
    BOOL floatingPoint;
} MRPCMOutputFormat;

NSArray<NSDictionary *> *MROutputs(void);
NSString * _Nullable MRDefaultUID(AudioObjectPropertySelector selector);
AudioDeviceID MRDeviceForUID(NSString * _Nullable uid);
BOOL MRDriverSupportsVisibility(void);
double MRDeviceRate(AudioDeviceID device);
MRPCMOutputFormat MRDevicePCMFormat(AudioDeviceID device);
double MRDevicePCMBitrate(AudioDeviceID device);
double MRChooseSampleRate(double requested, const AudioValueRange * _Nullable available, NSUInteger count, BOOL direct);
BOOL MRSetSampleRate(AudioDeviceID device, double rate, NSString * _Nullable * _Nullable message);
BOOL MRSetDirectSampleRate(AudioDeviceID device, double rate, NSString * _Nullable * _Nullable message);
void MRRecoverRoute(void);
void MRObserveIdleOutput(void);
int MRWaitForRouteOwner(pid_t owner);

@interface MRRoute : NSObject
@property(nonatomic, readonly, getter=isActive) BOOL active;
@property(nonatomic, readonly) MRRouteSource source;
@property(nonatomic, readonly) double actualRate;
@property(nonatomic, readonly) UInt64 renderedFrames;
@property(nonatomic, readonly) float lastLevel;
@property(nonatomic, readonly) UInt64 overFullScaleBlocks;
@property(nonatomic, readonly, nullable) NSString *outputUID;
- (BOOL)startWithOutput:(nullable NSString *)uid source:(MRRouteSource)source sampleRate:(double)sampleRate message:(NSString * _Nullable * _Nullable)message;
- (BOOL)changeOutput:(NSString *)uid source:(MRRouteSource)source sampleRate:(double)sampleRate message:(NSString * _Nullable * _Nullable)message;
- (void)setEqualizerSettings:(MREQSettings)settings;
- (void)refreshAudio;
- (void)stop;
@end

NS_ASSUME_NONNULL_END
