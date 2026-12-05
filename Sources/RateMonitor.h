#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, MRRateEvidence) {
    MRRateEvidenceNone, MRRateEvidenceMusic, MRRateEvidenceDecoder, MRRateEvidenceFormat, MRRateEvidencePlayback
};

double MRParseMusicRate(NSString *message, MRRateEvidence * _Nullable evidence);

@interface MRRateMonitor : NSObject
@property(nonatomic, copy) void (^ _Nullable onTrackChange)(void);
@property(nonatomic, copy) void (^ _Nullable onRate)(double rate, MRRateEvidence evidence);
@property(nonatomic, copy) void (^ _Nullable onStatus)(NSString *status);
- (void)start;
- (void)stop;
@end

NS_ASSUME_NONNULL_END
