#import "Localization.h"
#import "Route.h"
#import <CoreAudio/CATapDescription.h>
#import <CoreAudio/AudioHardwareTapping.h>
#import <os/log.h>
#include <math.h>
#include <signal.h>
#include <stdatomic.h>
#include <sys/file.h>
#include <unistd.h>

NSString *const MRSinkUID = @"dev.asher0913.MusicRoute.sink";
NSString *const MRBundleID = @"dev.asher0913.MusicRoute";
static const AudioObjectID systemObject = kAudioObjectSystemObject;
static const AudioObjectPropertySelector defaults[] = {
    kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultSystemOutputDevice
};
static NSString *const rememberedOutputs[] = {@"lastNormalOutputUID", @"lastNormalSystemOutputUID"};
static const double rates[] = {44100, 48000, 88200, 96000, 176400, 192000};
static const AudioObjectPropertySelector leaseProperty = 'mrls';

static AudioObjectPropertyAddress Property(AudioObjectPropertySelector selector, AudioObjectPropertyScope scope) {
    return (AudioObjectPropertyAddress){selector, scope, kAudioObjectPropertyElementMain};
}

static OSStatus ReadProperty(AudioObjectID object, AudioObjectPropertySelector selector, AudioObjectPropertyScope scope,
                             void *value, UInt32 *size) {
    AudioObjectPropertyAddress property = Property(selector, scope);
    return AudioObjectGetPropertyData(object, &property, 0, NULL, size, value);
}

static NSData *ReadList(AudioObjectID object, AudioObjectPropertySelector selector, AudioObjectPropertyScope scope) {
    AudioObjectPropertyAddress property = Property(selector, scope);
    UInt32 size = 0;
    if (AudioObjectGetPropertyDataSize(object, &property, 0, NULL, &size) != noErr || size == 0) return nil;
    NSMutableData *data = [NSMutableData dataWithLength:size];
    if (AudioObjectGetPropertyData(object, &property, 0, NULL, &size, data.mutableBytes) != noErr) return nil;
    data.length = size;
    return data;
}

static NSString *ReadString(AudioObjectID object, AudioObjectPropertySelector selector) {
    CFStringRef text = NULL;
    UInt32 size = sizeof(text);
    if (ReadProperty(object, selector, kAudioObjectPropertyScopeGlobal, &text, &size) != noErr) return nil;
    return CFBridgingRelease(text);
}

static AudioDeviceID DefaultDevice(AudioObjectPropertySelector selector) {
    AudioDeviceID device = kAudioObjectUnknown;
    UInt32 size = sizeof(device);
    ReadProperty(systemObject, selector, kAudioObjectPropertyScopeGlobal, &device, &size);
    return device;
}

NSString *MRDefaultUID(AudioObjectPropertySelector selector) {
    return ReadString(DefaultDevice(selector), kAudioDevicePropertyDeviceUID);
}

AudioDeviceID MRDeviceForUID(NSString *uid) {
    if (!uid.length) return kAudioObjectUnknown;
    AudioObjectPropertyAddress address = Property(kAudioHardwarePropertyTranslateUIDToDevice, kAudioObjectPropertyScopeGlobal);
    CFStringRef qualifier = (__bridge CFStringRef)uid;
    AudioObjectID device = kAudioObjectUnknown;
    UInt32 size = sizeof(device);
    if (AudioObjectGetPropertyData(systemObject, &address, sizeof(qualifier), &qualifier, &size, &device) != noErr)
        return kAudioObjectUnknown;
    return device;
}

BOOL MRDriverSupportsVisibility(void) {
    AudioDeviceID sink = MRDeviceForUID(MRSinkUID);
    AudioObjectPropertyAddress address = Property(leaseProperty, kAudioObjectPropertyScopeGlobal);
    return sink && AudioObjectHasProperty(sink, &address);
}

static BOOL SinkVisible(AudioDeviceID sink) {
    UInt32 hidden = 1, alive = 0, size = sizeof(hidden);
    if (!sink || ReadProperty(sink, kAudioDevicePropertyIsHidden, kAudioObjectPropertyScopeGlobal, &hidden, &size) != noErr)
        return NO;
    size = sizeof(alive);
    return !hidden && ReadProperty(sink, kAudioDevicePropertyDeviceIsAlive, kAudioObjectPropertyScopeGlobal, &alive, &size) == noErr && alive;
}

static OSStatus WriteLease(AudioDeviceID sink, BOOL claim) {
    AudioObjectPropertyAddress address = Property(leaseProperty, kAudioObjectPropertyScopeGlobal);
    CFPropertyListRef value = claim ? kCFBooleanTrue : kCFBooleanFalse;
    return AudioObjectSetPropertyData(sink, &address, 0, NULL, sizeof(value), &value);
}

static BOOL SetDefault(AudioObjectPropertySelector selector, AudioDeviceID device) {
    if (device == kAudioObjectUnknown) return NO;
    AudioObjectPropertyAddress property = Property(selector, kAudioObjectPropertyScopeGlobal);
    if (AudioObjectSetPropertyData(systemObject, &property, 0, NULL, sizeof(device), &device) != noErr) return NO;
    for (int count = 0; count < 35; count++) {
        if (DefaultDevice(selector) == device) return YES;
        [NSThread sleepForTimeInterval:0.01];
    }
    return NO;
}

static BOOL ReadControl(AudioDeviceID device, AudioObjectPropertySelector selector, void *value) {
    UInt32 size = 4;
    return ReadProperty(device, selector, kAudioObjectPropertyScopeOutput, value, &size) == noErr;
}

static BOOL WriteControl(AudioDeviceID device, AudioObjectPropertySelector selector, const void *value) {
    AudioObjectPropertyAddress address = Property(selector, kAudioObjectPropertyScopeOutput);
    return AudioObjectSetPropertyData(device, &address, 0, NULL, 4, value) == noErr;
}

double MRDeviceRate(AudioDeviceID device) {
    Float64 rate = 0;
    UInt32 size = sizeof(rate);
    ReadProperty(device, kAudioDevicePropertyNominalSampleRate, kAudioObjectPropertyScopeGlobal, &rate, &size);
    return rate;
}

MRPCMOutputFormat MRDevicePCMFormat(AudioDeviceID device) {
    NSData *outputs = ReadList(device, kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput);
    const AudioStreamID *streams = outputs.bytes;
    UInt32 stereo[2] = {1, 2}, size = sizeof(stereo);
    ReadProperty(device, kAudioDevicePropertyPreferredChannelsForStereo, kAudioObjectPropertyScopeOutput, stereo, &size);
    MRPCMOutputFormat result = {0};
    UInt32 nextChannel = 1;
    for (NSUInteger index = 0; index < outputs.length / sizeof(*streams); index++) {
        AudioStreamBasicDescription format = {0};
        size = sizeof(format);
        if (ReadProperty(streams[index], kAudioStreamPropertyPhysicalFormat, kAudioObjectPropertyScopeGlobal, &format, &size) != noErr)
            continue;
        UInt32 first = nextChannel;
        size = sizeof(first);
        ReadProperty(streams[index], kAudioStreamPropertyStartingChannel, kAudioObjectPropertyScopeGlobal, &first, &size);
        if (!first) first = nextChannel;
        nextChannel = first + format.mChannelsPerFrame;
        UInt32 channels = (stereo[0] >= first && stereo[0] < nextChannel) +
                          (stereo[1] != stereo[0] && stereo[1] >= first && stereo[1] < nextChannel);
        if (!channels || format.mFormatID != kAudioFormatLinearPCM || !format.mBitsPerChannel) continue;
        BOOL floatingPoint = (format.mFormatFlags & kAudioFormatFlagIsFloat) != 0;
        if (!result.bitsPerFrame) {
            result.sampleRate = format.mSampleRate;
            result.bitsPerChannel = format.mBitsPerChannel;
            result.floatingPoint = floatingPoint;
        } else {
            if (result.sampleRate != format.mSampleRate) result.sampleRate = 0;
            if (result.bitsPerChannel != format.mBitsPerChannel || result.floatingPoint != floatingPoint)
                result.bitsPerChannel = 0;
        }
        result.bitsPerFrame += channels * format.mBitsPerChannel;
    }
    return result;
}

double MRDevicePCMBitrate(AudioDeviceID device) {
    MRPCMOutputFormat format = MRDevicePCMFormat(device);
    return format.sampleRate * format.bitsPerFrame;
}

BOOL MRSetSampleRate(AudioDeviceID device, double rate, NSString **message) {
    if (MRDeviceRate(device) == rate) return YES;
    AudioObjectPropertyAddress address = Property(kAudioDevicePropertyNominalSampleRate, kAudioObjectPropertyScopeGlobal);
    OSStatus status = AudioObjectSetPropertyData(device, &address, 0, NULL, sizeof(rate), &rate);
    if (status == noErr) {
        for (int i = 0; i < 85; i++) {
            if (MRDeviceRate(device) == rate) return YES;
            [NSThread sleepForTimeInterval:0.01];
        }
    }
    if (message) *message = [NSString stringWithFormat:MRText(@"The output device did not confirm %.1f kHz (%d)."), rate / 1000, (int)status];
    return NO;
}

NSArray<NSDictionary *> *MROutputs(void) {
    NSData *devices = ReadList(systemObject, kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal);
    const AudioDeviceID *items = devices.bytes;
    NSMutableArray *result = [NSMutableArray array];
    for (NSUInteger i = 0; i < devices.length / sizeof(*items); i++) {
        AudioDeviceID device = items[i];
        UInt32 transport = 0, alive = 0, size = sizeof(transport);
        ReadProperty(device, kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal, &transport, &size);
        size = sizeof(alive);
        ReadProperty(device, kAudioDevicePropertyDeviceIsAlive, kAudioObjectPropertyScopeGlobal, &alive, &size);
        if (!alive || (transport != kAudioDeviceTransportTypeBuiltIn && transport != kAudioDeviceTransportTypeUSB &&
                       transport != kAudioDeviceTransportTypeThunderbolt && transport != kAudioDeviceTransportTypePCI)) continue;
        if (!ReadList(device, kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput).length) continue;
        NSString *uid = ReadString(device, kAudioDevicePropertyDeviceUID);
        NSString *name = ReadString(device, kAudioObjectPropertyName);
        if (uid && name) [result addObject:@{@"uid": uid, @"name": name, @"transport": @(transport)}];
    }
    return result;
}

static BOOL SupportsRate(const AudioValueRange *available, NSUInteger count, double rate) {
    for (NSUInteger i = 0; i < count; i++) {
        if (rate >= available[i].mMinimum && rate <= available[i].mMaximum) return YES;
    }
    return NO;
}

double MRChooseSampleRate(double request, const AudioValueRange *available, NSUInteger count, BOOL direct) {
    if (!isfinite(request) || request <= 0) return 0;
    BOOL hiRes = request > 96000;
    if (direct) {
        if (SupportsRate(available, count, request)) return request;
        if (!hiRes) return 0;
        double best = 0;
        for (NSUInteger i = 0; i < count; i++) {
            double maxRate = fmin(request, available[i].mMaximum);
            if (maxRate <= 0) continue;
            // Pick the smallest integer divider whose output fits this hardware range.
            double rate = request / ceil(request / maxRate);
            if (rate >= available[i].mMinimum && rate <= maxRate) best = fmax(best, rate);
        }
        return best;
    }

    // Forwarding can use only the rates exposed by the MusicRoute virtual driver.
    BOOL family44 = fmod(request, 44100) == 0;
    double divisor = 0, preferred = 0, closest = 0;
    for (NSUInteger i = 0; i < sizeof(rates) / sizeof(rates[0]); i++) {
        double rate = rates[i];
        if (!SupportsRate(available, count, rate)) continue;
        if (rate == request) return rate;
        if (hiRes && fmod(request, rate) == 0) divisor = fmax(divisor, rate);
        if (!closest || fabs(rate - request) < fabs(closest - request)) closest = rate;
        if ((fmod(rate, 44100) == 0) == family44 &&
            (!preferred || fabs(rate - request) < fabs(preferred - request))) preferred = rate;
    }
    return divisor ?: preferred ?: closest;
}

static double SelectRate(AudioDeviceID device, double request, BOOL direct) {
    NSData *available = ReadList(device, kAudioDevicePropertyAvailableNominalSampleRates, kAudioObjectPropertyScopeGlobal);
    if (!direct && request <= 0) request = MRDeviceRate(device) ?: 44100;
    return MRChooseSampleRate(request, available.bytes, available.length / sizeof(AudioValueRange), direct);
}

BOOL MRSetDirectSampleRate(AudioDeviceID device, double rate, NSString **message) {
    if (MRDeviceRate(device) == rate && rate > 0) return YES;
    double target = SelectRate(device, rate, YES);
    if (!target) {
        if (message) *message = [NSString stringWithFormat:MRText(@"The current output does not support %g kHz."), rate / 1000.0];
        return NO;
    }
    return MRSetSampleRate(device, target, message);
}

static NSArray<NSString *> *SourceBundles(MRRouteSource source) {
    switch (source) {
        case MRRouteSourceAppleMusic:
            return @[@"com.apple.Music"];
        case MRRouteSourceSpotify:
            return @[@"com.spotify.client", @"com.spotify.client.helper", @"com.spotify.client.helper.renderer"];
        case MRRouteSourceMusicApps:
            return [SourceBundles(MRRouteSourceAppleMusic) arrayByAddingObjectsFromArray:SourceBundles(MRRouteSourceSpotify)];
        case MRRouteSourceSystemMix:
            return @[];
    }
    return @[];
}

static NSArray<NSNumber *> *ProcessObjects(NSArray<NSString *> *bundles) {
    NSData *data = ReadList(systemObject, kAudioHardwarePropertyProcessObjectList, kAudioObjectPropertyScopeGlobal);
    const AudioObjectID *objects = data.bytes;
    NSMutableArray *matches = [NSMutableArray array];
    for (NSUInteger i = 0; i < data.length / sizeof(*objects); i++) {
        NSString *identifier = ReadString(objects[i], kAudioProcessPropertyBundleID);
        if ([bundles containsObject:identifier ?: @""] ||
            ([bundles containsObject:@"com.spotify.client"] && [identifier hasPrefix:@"com.spotify.client."]))
            [matches addObject:@(objects[i])];
    }
    return [matches sortedArrayUsingSelector:@selector(compare:)];
}

static AudioObjectID OwnProcessObject(void) {
    AudioObjectPropertyAddress address = Property(kAudioHardwarePropertyTranslatePIDToProcessObject, kAudioObjectPropertyScopeGlobal);
    pid_t pid = getpid();
    AudioObjectID process = kAudioObjectUnknown;
    UInt32 size = sizeof(process);
    AudioObjectGetPropertyData(systemObject, &address, sizeof(pid), &pid, &size, &process);
    return process;
}

static NSString *StateDirectory(void) {
    NSString *support = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject;
    return [support stringByAppendingPathComponent:@"MusicRoute"];
}

static NSString *StatePath(void) { return [StateDirectory() stringByAppendingPathComponent:@"route.plist"]; }
static BOOL EnsureStateDirectory(void) {
    return [NSFileManager.defaultManager createDirectoryAtPath:StateDirectory() withIntermediateDirectories:YES
        attributes:@{NSFilePosixPermissions:@0700} error:NULL];
}

static int OpenRouteLock(void) {
    if (!EnsureStateDirectory()) return -1;
    int fd = open([[StateDirectory() stringByAppendingPathComponent:@"route.lock"] fileSystemRepresentation],
                  O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0600);
    if (fd >= 0 && flock(fd, LOCK_EX | LOCK_NB) != 0) { close(fd); return -1; }
    return fd;
}

static void UpdateIdleOutput(BOOL mayRestore) {
    NSUserDefaults *preferences = NSUserDefaults.standardUserDefaults;
    for (NSUInteger i = 0; i < sizeof(defaults) / sizeof(defaults[0]); i++) {
        NSString *current = MRDefaultUID(defaults[i]);
        NSString *previous = [preferences stringForKey:rememberedOutputs[i]];
        if ([current isEqualToString:MRSinkUID]) {
            if (!mayRestore) continue;
            AudioDeviceID fallback = MRDeviceForUID(previous);
            if (!fallback) {
                NSString *other = MRDefaultUID(defaults[1 - i]);
                if (![other isEqualToString:MRSinkUID]) fallback = MRDeviceForUID(other);
            }
            if (!fallback) fallback = MRDeviceForUID(MROutputs().firstObject[@"uid"]);
            if (fallback && SetDefault(defaults[i], fallback))
                current = MRDefaultUID(defaults[i]);
        }
        if (current.length && ![current isEqualToString:MRSinkUID] && ![current isEqualToString:previous])
            [preferences setObject:current forKey:rememberedOutputs[i]];
    }
}

static void RestoreRoute(void) {
    NSDictionary *backup = [NSDictionary dictionaryWithContentsOfFile:StatePath()];
    if (!backup) { UpdateIdleOutput(YES); return; }
    NSString *previous = backup[@"output"];
    NSString *system = backup[@"system"];
    NSArray *fallbacks = MROutputs();
    AudioDeviceID defaultOutput = MRDeviceForUID(previous);
    if (!defaultOutput) defaultOutput = MRDeviceForUID(fallbacks.firstObject[@"uid"]);
    if ([MRDefaultUID(defaults[0]) isEqualToString:MRSinkUID]) SetDefault(defaults[0], defaultOutput);
    if ([MRDefaultUID(defaults[1]) isEqualToString:MRSinkUID]) {
        AudioDeviceID systemOutput = MRDeviceForUID(system);
        SetDefault(defaults[1], systemOutput ?: defaultOutput);
    }
    NSDictionary *oldRates = backup[@"rates"];
    NSDictionary *writtenRates = backup[@"written"];
    for (NSString *uid in oldRates) {
        AudioDeviceID device = MRDeviceForUID(uid);
        double last = [writtenRates[uid] doubleValue];
        if (device && last && MRDeviceRate(device) == last)
            MRSetSampleRate(device, [oldRates[uid] doubleValue], NULL);
    }
    if (![MRDefaultUID(defaults[0]) isEqualToString:MRSinkUID] &&
        ![MRDefaultUID(defaults[1]) isEqualToString:MRSinkUID]) {
        [NSFileManager.defaultManager removeItemAtPath:StatePath() error:NULL];
        UpdateIdleOutput(NO);
    }
}

void MRRecoverRoute(void) {
    int fd = OpenRouteLock();
    if (fd < 0) return;
    RestoreRoute();
    close(fd);
}

void MRObserveIdleOutput(void) {
    if ([MRDefaultUID(defaults[0]) isEqualToString:MRSinkUID] ||
        [MRDefaultUID(defaults[1]) isEqualToString:MRSinkUID]) {
        MRRecoverRoute();
    } else {
        UpdateIdleOutput(NO);
    }
}

int MRWaitForRouteOwner(pid_t owner) {
    if (owner <= 1) return 2;
    while (kill(owner, 0) == 0 || errno == EPERM) {
        if (![[NSFileManager defaultManager] fileExistsAtPath:StatePath()]) return 0;
        [NSThread sleepForTimeInterval:0.15];
    }
    MRRecoverRoute();
    return 0;
}

typedef struct {
    UInt32 inputIndex;
    UInt32 inputChannels;
    UInt32 outputLeft;
    UInt32 outputRight;
    _Atomic(UInt64) writtenFrames;
    _Atomic(UInt32) peak;
    _Atomic(UInt64) callbacks;
    _Atomic(UInt64) overFullScaleBlocks;
    _Atomic(float) gain;
    MREqualizer equalizer;
} Bridge;

static UInt32 MinFrames(const AudioBuffer *buffer) {
    if (!buffer->mData || !buffer->mNumberChannels) return 0;
    return buffer->mDataByteSize / (sizeof(float) * buffer->mNumberChannels);
}

static OSStatus MonitorAudio(AudioDeviceID device, const AudioTimeStamp *now,
                             const AudioBufferList *input, const AudioTimeStamp *inputTime,
                             AudioBufferList *output, const AudioTimeStamp *outputTime, void *context) {
    (void)device; (void)now; (void)inputTime; (void)outputTime;
    Bridge *bridge = context;
    atomic_fetch_add_explicit(&bridge->callbacks, 1, memory_order_relaxed);
    if (!output) return noErr;
    for (UInt32 stream = 0; stream < output->mNumberBuffers; stream++) {
        AudioBuffer *buffer = &output->mBuffers[stream];
        if (buffer->mData) memset(buffer->mData, 0, buffer->mDataByteSize);
    }
    if (!input || bridge->inputIndex >= input->mNumberBuffers) return noErr;
    const AudioBuffer *source = &input->mBuffers[bridge->inputIndex];
    if (source->mNumberChannels != bridge->inputChannels) return noErr;
    const float *data = source->mData;
    struct { float *samples; UInt32 stride, frames; } channels[2] = {0};
    UInt32 available = MinFrames(source), channelStart = 1;
    for (UInt32 stream = 0; stream < output->mNumberBuffers; stream++) {
        AudioBuffer *dest = &output->mBuffers[stream];
        UInt32 frames = MIN(MinFrames(dest), available);
        float *out = dest->mData;
        for (UInt32 ch = 0; ch < dest->mNumberChannels; ch++) {
            UInt32 channel = channelStart + ch;
            if (!frames || (channel != bridge->outputLeft && channel != bridge->outputRight)) continue;
            unsigned side = channel == bridge->outputRight ? 1 : 0;
            channels[side].samples = out + ch;
            channels[side].stride = dest->mNumberChannels;
            channels[side].frames = frames;
        }
        channelStart += dest->mNumberChannels;
    }
    UInt32 transferred = MAX(channels[0].frames, channels[1].frames);
    float maxLevel = 0;
    float gain = atomic_load_explicit(&bridge->gain, memory_order_relaxed);
    MREQBeginBlock(&bridge->equalizer);
    for (UInt32 i = 0; i < transferred; i++) {
        const float *frame = data + i * bridge->inputChannels;
        float stereo[2] = {frame[0], frame[bridge->inputChannels - 1]};
        MREQProcess(&bridge->equalizer, stereo, gain);
        for (unsigned side = 0; side < 2; side++) {
            if (i >= channels[side].frames) continue;
            float value = stereo[side];
            channels[side].samples[i * channels[side].stride] = value;
            maxLevel = fmaxf(maxLevel, fabsf(value));
        }
    }
    atomic_fetch_add_explicit(&bridge->writtenFrames, transferred, memory_order_relaxed);
    atomic_store_explicit(&bridge->peak, (UInt32)(fminf(maxLevel, 1.0f) * 10000), memory_order_relaxed);
    if (maxLevel > 1.0f) atomic_fetch_add_explicit(&bridge->overFullScaleBlocks, 1, memory_order_relaxed);
    return noErr;
}

static OSStatus DiscardAudio(AudioDeviceID device, const AudioTimeStamp *now,
                             const AudioBufferList *input, const AudioTimeStamp *inputTime,
                             AudioBufferList *output, const AudioTimeStamp *outputTime, void *context) {
    (void)device; (void)now; (void)input; (void)inputTime; (void)output; (void)outputTime;
    atomic_store_explicit((_Atomic(BOOL) *)context, YES, memory_order_relaxed);
    return noErr;
}

static BOOL IsFloatPCM(AudioStreamBasicDescription format) {
    return format.mFormatID == kAudioFormatLinearPCM && (format.mFormatFlags & kAudioFormatFlagIsFloat) &&
           format.mBitsPerChannel == 32 && format.mBytesPerFrame >= sizeof(float);
}

static BOOL ReadFormat(AudioObjectID stream, AudioStreamBasicDescription *format) {
    UInt32 size = sizeof(*format);
    return ReadProperty(stream, kAudioStreamPropertyVirtualFormat, kAudioObjectPropertyScopeGlobal, format, &size) == noErr;
}

@interface MRRoute ()
@property(nonatomic, readwrite, getter=isActive) BOOL active;
@property(nonatomic, readwrite) MRRouteSource source;
@property(nonatomic, readwrite) double actualRate;
@property(nonatomic, readwrite) NSString *outputUID;
@end

@implementation MRRoute {
    AudioObjectID _tap;
    AudioDeviceID _aggregate;
    AudioDeviceIOProcID _io;
    BOOL _started;
    AudioObjectID _muteTap;
    AudioDeviceID _muteAggregate;
    AudioDeviceIOProcID _muteIO;
    BOOL _muteStarted;
    _Atomic(BOOL) _muteReady;
    CATapDescription *_description;
    NSArray<NSNumber *> *_participants;
    Bridge _bridge;
    NSMutableDictionary *_saved;
    NSMutableDictionary *_oldRates;
    NSMutableDictionary *_writtenRates;
    NSTask *_watchdog;
    dispatch_queue_t _leaseQueue;
    dispatch_source_t _leaseTimer;
    AudioDeviceID _leasedSink;
    NSString *_volumeUID;
    float _virtualVolume;
    UInt32 _virtualMute;
    BOOL _hardwareVolume;
    BOOL _hardwareMute;
    int _lock;
}

- (instancetype)init {
    if ((self = [super init])) {
        _lock = -1;
        MREQInit(&_bridge.equalizer);
        _leaseQueue = dispatch_queue_create("dev.asher0913.MusicRoute.Lease", DISPATCH_QUEUE_SERIAL);
    }
    return self;
}

- (UInt64)renderedFrames { return atomic_load_explicit(&_bridge.writtenFrames, memory_order_relaxed); }
- (float)lastLevel { return atomic_load_explicit(&_bridge.peak, memory_order_relaxed) / 10000.0f; }
- (UInt64)overFullScaleBlocks { return atomic_load_explicit(&_bridge.overFullScaleBlocks, memory_order_relaxed); }
- (void)setEqualizerSettings:(MREQSettings)settings { MREQSetSettings(&_bridge.equalizer, settings); }

- (void)closeBridge {
    if (_started) AudioDeviceStop(_aggregate, _io);
    if (_io) AudioDeviceDestroyIOProcID(_aggregate, _io);
    if (_aggregate) AudioHardwareDestroyAggregateDevice(_aggregate);
    if (_tap) AudioHardwareDestroyProcessTap(_tap);
    if (_muteStarted) AudioDeviceStop(_muteAggregate, _muteIO);
    if (_muteIO) AudioDeviceDestroyIOProcID(_muteAggregate, _muteIO);
    if (_muteAggregate) AudioHardwareDestroyAggregateDevice(_muteAggregate);
    if (_muteTap) AudioHardwareDestroyProcessTap(_muteTap);
    _started = NO;
    _io = NULL;
    _aggregate = kAudioObjectUnknown;
    _tap = kAudioObjectUnknown;
    _muteStarted = NO;
    _muteIO = NULL;
    _muteAggregate = kAudioObjectUnknown;
    _muteTap = kAudioObjectUnknown;
    _description = nil;
    _participants = nil;
}

- (OSStatus)muteDirectOutputOn:(NSString *)deviceUID {
    AudioObjectID own = OwnProcessObject();
    if (!own) return kAudioHardwareBadObjectError;
    CATapDescription *mute = [[CATapDescription alloc] initExcludingProcesses:@[@(own)] andDeviceUID:deviceUID withStream:0];
    mute.privateTap = YES;
    mute.name = @"MusicRoute Exclusive Output";
    mute.muteBehavior = CATapMutedWhenTapped;
    if (@available(macOS 26.0, *)) mute.bundleIDs = @[MRBundleID];
    OSStatus status = AudioHardwareCreateProcessTap(mute, &_muteTap);
    if (status != noErr) return status;
    NSString *uid = ReadString(_muteTap, kAudioTapPropertyUID);
    if (!uid) return kAudioHardwareBadObjectError;
    NSDictionary *composition = @{
        @kAudioAggregateDeviceNameKey: @"MusicRoute Output Guard",
        @kAudioAggregateDeviceUIDKey: NSUUID.UUID.UUIDString,
        @kAudioAggregateDeviceIsPrivateKey: @YES,
        @kAudioAggregateDeviceTapListKey: @[@{@kAudioSubTapUIDKey: uid}],
        @kAudioAggregateDeviceTapAutoStartKey: @NO
    };
    status = AudioHardwareCreateAggregateDevice((__bridge CFDictionaryRef)composition, &_muteAggregate);
    if (status != noErr) return status;
    atomic_store(&_muteReady, NO);
    status = AudioDeviceCreateIOProcID(_muteAggregate, DiscardAudio, &_muteReady, &_muteIO);
    if (status != noErr) return status;
    status = AudioDeviceStart(_muteAggregate, _muteIO);
    if (status != noErr) return status;
    _muteStarted = YES;
    for (int i = 0; i < 50; i++) {
        if (atomic_load(&_muteReady)) return noErr;
        [NSThread sleepForTimeInterval:0.01];
    }
    return kAudioHardwareNotRunningError;
}

- (BOOL)saveRoute:(NSString **)message {
    _saved[@"rates"] = _oldRates;
    _saved[@"written"] = _writtenRates;
    if ([_saved writeToFile:StatePath() atomically:YES]) return YES;
    if (message) *message = MRText(@"Could not save the original audio output. Switching stopped.");
    return NO;
}

- (BOOL)startWatchdog:(NSString **)message {
    _watchdog = [NSTask new];
    NSString *executable = NSBundle.mainBundle.executablePath;
    _watchdog.executableURL = [NSURL fileURLWithPath:executable];
    _watchdog.arguments = @[@"--watch-route", [NSString stringWithFormat:@"%d", getpid()]];
    _watchdog.standardOutput = NSFileHandle.fileHandleWithNullDevice;
    _watchdog.standardError = NSFileHandle.fileHandleWithNullDevice;
    NSError *error;
    if ([_watchdog launchAndReturnError:&error]) return YES;
    _watchdog = nil;
    if (message) *message = MRText(@"Could not start the audio output recovery process.");
    return NO;
}

- (BOOL)showSink:(AudioDeviceID)sink message:(NSString **)message {
    OSStatus status = WriteLease(sink, YES);
    if (status != noErr) {
        if (message) *message = [NSString stringWithFormat:MRText(@"Could not enable the MusicRoute output (%d)."), (int)status];
        return NO;
    }
    _leasedSink = sink;
    _leaseTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, _leaseQueue);
    dispatch_source_set_timer(_leaseTimer, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), NSEC_PER_SEC, 50 * NSEC_PER_MSEC);
    dispatch_source_set_event_handler(_leaseTimer, ^{ WriteLease(sink, YES); });
    dispatch_resume(_leaseTimer);

    for (int attempt = 0; attempt < 100; attempt++) {
        if (SinkVisible(sink)) return YES;
        [NSThread sleepForTimeInterval:0.01];
    }
    if (message) *message = MRText(@"macOS did not show the MusicRoute output. Restart the audio driver and try again.");
    return NO;
}

- (void)hideSink {
    AudioDeviceID sink = _leasedSink;
    if (!sink) return;
    dispatch_source_cancel(_leaseTimer);
    _leaseTimer = nil;
    dispatch_sync(_leaseQueue, ^{ WriteLease(sink, NO); });
    _leasedSink = kAudioObjectUnknown;
}

- (BOOL)makeBridge:(AudioDeviceID)physical rate:(double)rate source:(MRRouteSource)source message:(NSString **)message {
    BOOL exclusive = source != MRRouteSourceSystemMix;
    NSArray<NSString *> *bundles = SourceBundles(source);
    _participants = exclusive ? ProcessObjects(bundles) : @[];
    _description = exclusive
        ? [[CATapDescription alloc] initWithProcesses:_participants andDeviceUID:MRSinkUID withStream:0]
        : [[CATapDescription alloc] initExcludingProcesses:@[] andDeviceUID:MRSinkUID withStream:0];
    _description.exclusive = !exclusive;
    _description.privateTap = YES;
    _description.muteBehavior = CATapUnmuted;
    _description.name = @"MusicRoute Input";
    if (@available(macOS 26.0, *)) {
        if (exclusive) {
            _description.bundleIDs = bundles;
            _description.processRestoreEnabled = YES;
        }
    }
    NSString *tapUID, *deviceUID;
    NSDictionary *composition;
    NSData *inStreams, *outStreams;
    OSStatus status = AudioHardwareCreateProcessTap(_description, &_tap);
    if (status != noErr) goto failed;
    tapUID = ReadString(_tap, kAudioTapPropertyUID);
    AudioStreamBasicDescription tapFormat = {0};
    UInt32 tapSize = sizeof(tapFormat);
    if (!tapUID || ReadProperty(_tap, kAudioTapPropertyFormat, kAudioObjectPropertyScopeGlobal, &tapFormat, &tapSize) != noErr ||
        !IsFloatPCM(tapFormat) || tapFormat.mSampleRate != rate ||
        tapFormat.mChannelsPerFrame > 2 || tapFormat.mChannelsPerFrame == 0 ||
        (tapFormat.mChannelsPerFrame == 2 && (tapFormat.mFormatFlags & kAudioFormatFlagIsNonInterleaved))) {
        status = kAudioDeviceUnsupportedFormatError;
        goto failed;
    }

    deviceUID = ReadString(physical, kAudioDevicePropertyDeviceUID);
    composition = @{
        @kAudioAggregateDeviceNameKey: @"MusicRoute Monitor",
        @kAudioAggregateDeviceUIDKey: NSUUID.UUID.UUIDString,
        @kAudioAggregateDeviceIsPrivateKey: @YES,
        @kAudioAggregateDeviceTapAutoStartKey: @NO,
        @kAudioAggregateDeviceMainSubDeviceKey: deviceUID,
        @kAudioAggregateDeviceSubDeviceListKey: @[@{@kAudioSubDeviceUIDKey: deviceUID}],
        @kAudioAggregateDeviceTapListKey: @[@{
            @kAudioSubTapUIDKey: tapUID,
            @kAudioSubTapDriftCompensationKey: @YES,
            @kAudioSubTapDriftCompensationQualityKey: @(kAudioAggregateDriftCompensationHighQuality)
        }]
    };
    status = AudioHardwareCreateAggregateDevice((__bridge CFDictionaryRef)composition, &_aggregate);
    if (status != noErr) goto failed;
    inStreams = ReadList(_aggregate, kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput);
    outStreams = ReadList(_aggregate, kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput);
    NSUInteger inputCount = inStreams.length / sizeof(AudioStreamID);
    NSUInteger outputCount = outStreams.length / sizeof(AudioStreamID);
    if (inputCount == 0 || outputCount == 0) { status = kAudioDeviceUnsupportedFormatError; goto failed; }
    const AudioStreamID *inputs = inStreams.bytes, *outputs = outStreams.bytes;
    AudioStreamBasicDescription format = {0};
    if (!ReadFormat(inputs[inputCount - 1], &format) || !IsFloatPCM(format) ||
        format.mSampleRate != rate || format.mChannelsPerFrame != tapFormat.mChannelsPerFrame) {
        status = kAudioDeviceUnsupportedFormatError;
        goto failed;
    }
    for (NSUInteger i = 0; i < outputCount; i++) {
        if (!ReadFormat(outputs[i], &format) || !IsFloatPCM(format) || format.mSampleRate != rate) {
            status = kAudioDeviceUnsupportedFormatError;
            goto failed;
        }
    }
    UInt32 stereo[2] = {1, 2};
    UInt32 stereoSize = sizeof(stereo);
    ReadProperty(physical, kAudioDevicePropertyPreferredChannelsForStereo, kAudioObjectPropertyScopeOutput, stereo, &stereoSize);
    _bridge.inputIndex = (UInt32)inputCount - 1;
    _bridge.inputChannels = tapFormat.mChannelsPerFrame;
    _bridge.outputLeft = stereo[0] ?: 1;
    _bridge.outputRight = stereo[1] ?: 2;
    atomic_store(&_bridge.writtenFrames, 0);
    atomic_store(&_bridge.peak, 0);
    atomic_store(&_bridge.callbacks, 0);
    atomic_store(&_bridge.overFullScaleBlocks, 0);
    MREQPrepare(&_bridge.equalizer, rate);
    status = AudioDeviceCreateIOProcID(_aggregate, MonitorAudio, &_bridge, &_io);
    if (status != noErr) goto failed;
    status = AudioDeviceStart(_aggregate, _io);
    if (status != noErr) goto failed;
    _started = YES;
    for (int i = 0; i < 70; i++) {
        if (atomic_load(&_bridge.callbacks)) {
            status = exclusive ? [self muteDirectOutputOn:deviceUID] : noErr;
            if (status == noErr) return YES;
            goto failed;
        }
        [NSThread sleepForTimeInterval:0.01];
    }
    status = kAudioHardwareNotRunningError;
failed:
    if (message) {
        *message = [NSString stringWithFormat:MRText(@"Could not start audio forwarding (%d). Check system audio recording permissions and the output device."), (int)status];
    }
    [self closeBridge];
    return NO;
}

- (BOOL)startWithOutput:(NSString *)uid source:(MRRouteSource)source sampleRate:(double)sampleRate message:(NSString **)message {
    if (self.active) return YES;
    AudioDeviceID sink = MRDeviceForUID(MRSinkUID);
    if (!sink) { if (message) *message = MRText(@"Install the MusicRoute audio driver first."); return NO; }
    if (!MRDriverSupportsVisibility()) {
        if (message) *message = MRText(@"Update the MusicRoute audio driver first.");
        return NO;
    }
    _lock = OpenRouteLock();
    if (_lock < 0) { if (message) *message = MRText(@"MusicRoute is already running in another process."); return NO; }
    RestoreRoute();
    NSString *previous = MRDefaultUID(defaults[0]);
    NSString *system = MRDefaultUID(defaults[1]);
    _saved = [@{@"output": previous ?: @"", @"system": system ?: @""} mutableCopy];
    _oldRates = [NSMutableDictionary dictionary];
    _writtenRates = [NSMutableDictionary dictionary];
    if (!uid.length) uid = previous;
    if (![MROutputs() filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"uid == %@", uid ?: @""]].count)
        uid = MROutputs().firstObject[@"uid"];
    if (!uid.length) { if (message) *message = MRText(@"No wired headphones, speakers, or USB output are available."); [self stop]; return NO; }
    if (![self saveRoute:message] || ![self startWatchdog:message] ||
        ![self showSink:sink message:message] ||
        ![self changeOutput:uid source:source sampleRate:sampleRate message:message]) {
        [self stop];
        return NO;
    }
    if (!SetDefault(defaults[1], sink) || !SetDefault(defaults[0], sink)) {
        if (message) *message = MRText(@"macOS did not switch system audio to the virtual driver.");
        [self stop];
        return NO;
    }
    self.active = YES;
    return YES;
}

- (BOOL)changeOutput:(NSString *)uid source:(MRRouteSource)source sampleRate:(double)sampleRate message:(NSString **)message {
    AudioDeviceID physical = MRDeviceForUID(uid);
    AudioDeviceID sink = MRDeviceForUID(MRSinkUID);
    double rate = SelectRate(physical, sampleRate, NO);
    if (!physical || !sink || !rate) {
        if (message) *message = MRText(@"The output device has no available sample rates.");
        return NO;
    }
    if (_started && [self.outputUID isEqualToString:uid] && self.actualRate == rate && self.source == source &&
        MRDeviceRate(physical) == rate && MRDeviceRate(sink) == rate) return YES;
    [self closeBridge];
    double original = MRDeviceRate(physical);
    if (original > 0 && !_oldRates[uid]) _oldRates[uid] = @(original);
    _writtenRates[uid] = @(rate);
    if (![_volumeUID isEqualToString:uid]) {
        _volumeUID = uid;
        _virtualVolume = 1;
        _virtualMute = 0;
        _hardwareVolume = ReadControl(physical, kAudioDevicePropertyVolumeScalar, &_virtualVolume);
        _hardwareMute = ReadControl(physical, kAudioDevicePropertyMute, &_virtualMute);
        WriteControl(sink, kAudioDevicePropertyVolumeScalar, &_virtualVolume);
        WriteControl(sink, kAudioDevicePropertyMute, &_virtualMute);
        atomic_store(&_bridge.gain, 1.0f);
    }
    if (![self saveRoute:message] || !MRSetSampleRate(physical, rate, message) || !MRSetSampleRate(sink, rate, message) ||
        ![self makeBridge:physical rate:rate source:source message:message]) return NO;
    self.actualRate = MRDeviceRate(physical);
    self.outputUID = uid;
    self.source = source;
    return YES;
}

- (void)refreshAudio {
    if (!_started) return;
    AudioDeviceID sink = MRDeviceForUID(MRSinkUID), output = MRDeviceForUID(self.outputUID);
    float volume;
    UInt32 mute;
    if (ReadControl(sink, kAudioDevicePropertyVolumeScalar, &volume) && volume != _virtualVolume) {
        _virtualVolume = volume;
        if (_hardwareVolume && !WriteControl(output, kAudioDevicePropertyVolumeScalar, &volume)) _hardwareVolume = NO;
    }
    if (ReadControl(sink, kAudioDevicePropertyMute, &mute) && mute != _virtualMute) {
        _virtualMute = mute;
        if (_hardwareMute && !WriteControl(output, kAudioDevicePropertyMute, &mute)) _hardwareMute = NO;
    }
    atomic_store(&_bridge.gain, _virtualMute && !_hardwareMute ? 0.0f : (_hardwareVolume ? 1.0f : _virtualVolume));
    if (self.source == MRRouteSourceSystemMix) return;
    NSArray<NSNumber *> *processes = ProcessObjects(SourceBundles(self.source));
    if ([processes isEqualToArray:_participants]) return;
    _description.processes = processes;
    AudioObjectPropertyAddress property = Property(kAudioTapPropertyDescription, kAudioObjectPropertyScopeGlobal);
    CATapDescription *description = _description;
    if (AudioObjectSetPropertyData(_tap, &property, 0, NULL, sizeof(description), &description) == noErr)
        _participants = processes;
}

- (void)stop {
    [self closeBridge];
    if (_lock >= 0) {
        RestoreRoute();
        [self hideSink];
        close(_lock);
        _lock = -1;
    }
    if (_watchdog.running) [_watchdog terminate];
    _watchdog = nil;
    _saved = nil;
    _oldRates = nil;
    _writtenRates = nil;
    _volumeUID = nil;
    self.active = NO;
    self.actualRate = 0;
    self.outputUID = nil;
}
@end
