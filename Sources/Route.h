#import <Foundation/Foundation.h>
#import <CoreAudio/CoreAudio.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString *const MRSinkUID;
extern NSString *const MRBundleID;

NSArray<NSDictionary *> *MROutputs(void);
NSString * _Nullable MRDefaultUID(AudioObjectPropertySelector selector);
AudioDeviceID MRDeviceForUID(NSString * _Nullable uid);
BOOL MRDriverSupportsVisibility(void);
double MRDeviceRate(AudioDeviceID device);
double MRDevicePCMBitrate(AudioDeviceID device);
BOOL MRSetSampleRate(AudioDeviceID device, double rate, NSString * _Nullable * _Nullable message);
BOOL MRSetDirectSampleRate(AudioDeviceID device, double rate, NSString * _Nullable * _Nullable message);
void MRRecoverRoute(void);
void MRObserveIdleOutput(void);
int MRWaitForRouteOwner(pid_t owner);

@interface MRRoute : NSObject
@property(nonatomic, readonly, getter=isActive) BOOL active;
@property(nonatomic, readonly) BOOL exclusive;
@property(nonatomic, readonly) double actualRate;
@property(nonatomic, readonly) UInt64 renderedFrames;
@property(nonatomic, readonly) float lastLevel;
@property(nonatomic, readonly, nullable) NSString *outputUID;
- (BOOL)startWithOutput:(nullable NSString *)uid exclusive:(BOOL)exclusive sampleRate:(double)sampleRate message:(NSString * _Nullable * _Nullable)message;
- (BOOL)changeOutput:(NSString *)uid exclusive:(BOOL)exclusive sampleRate:(double)sampleRate message:(NSString * _Nullable * _Nullable)message;
- (void)refreshMusicProcesses;
- (void)stop;
@end

NS_ASSUME_NONNULL_END
