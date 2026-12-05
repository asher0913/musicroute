#import "RateMonitor.h"

static NSString *Match(NSRegularExpression *regex, NSString *text, NSUInteger group) {
    NSTextCheckingResult *result = [regex firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
    if (!result || result.numberOfRanges <= group) return nil;
    NSRange range = [result rangeAtIndex:group];
    return range.location == NSNotFound ? nil : [text substringWithRange:range];
}

static BOOL ValidRate(double rate) {
    return rate == 44100 || rate == 48000 || rate == 88200 || rate == 96000 || rate == 176400 || rate == 192000;
}

double MRParseMusicRate(NSString *message, MRRateEvidence *evidence) {
    static NSRegularExpression *queue, *groupID, *field, *decoder, *music;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = [NSRegularExpression regularExpressionWithPattern:@"srcASBD->mSampleRate[[:space:]]+([0-9]+)" options:0 error:NULL];
        groupID = [NSRegularExpression regularExpressionWithPattern:@"\\bgroupid:[[:space:]]*audio-alac-[^;[:space:]]+" options:NSRegularExpressionCaseInsensitive error:NULL];
        field = [NSRegularExpression regularExpressionWithPattern:@"\\bsamplerate:[[:space:]]*([0-9]+(?:\\.[0-9]+)?)[[:space:]]*(k?hz)" options:NSRegularExpressionCaseInsensitive error:NULL];
        decoder = [NSRegularExpression regularExpressionWithPattern:@"Input format:.*?ch,[[:space:]]*([0-9]+(?:\\.[0-9]+)?)[[:space:]]+Hz" options:0 error:NULL];
        music = [NSRegularExpression regularExpressionWithPattern:@"asbdSampleRate[[:space:]]*=[[:space:]]*([0-9]+(?:\\.[0-9]+)?)[[:space:]]*kHz" options:0 error:NULL];
    });
    double rate = 0;
    MRRateEvidence kind = MRRateEvidenceNone;
    if ([message containsString:@"subaq_performStartupSync:"]) {
        rate = Match(queue, message, 1).doubleValue;
        kind = MRRateEvidencePlayback;
    } else if ([message rangeOfString:@"activeFormat:" options:NSCaseInsensitiveSearch].location != NSNotFound) {
        kind = MRRateEvidenceFormat;
        for (NSString *component in [Match(groupID, message, 0) componentsSeparatedByString:@"-"]) {
            if (ValidRate(component.doubleValue)) { rate = component.doubleValue; break; }
        }
        if (!rate) {
            rate = Match(field, message, 1).doubleValue;
            if ([Match(field, message, 2).lowercaseString isEqualToString:@"khz"]) rate *= 1000;
            if (rate == 44000) rate = 44100;
            if (rate == 88000) rate = 88200;
            if (rate == 176000) rate = 176400;
        }
    } else if ([message containsString:@"ACAppleLosslessDecoder.cpp"]) {
        rate = Match(decoder, message, 1).doubleValue;
        kind = MRRateEvidenceDecoder;
    } else if ([message containsString:@" asbdSampleRate"] && [message containsString:@"sdFormatID = alac"]) {
        rate = Match(music, message, 1).doubleValue * 1000;
        kind = MRRateEvidenceMusic;
    }
    if (!ValidRate(rate)) { rate = 0; kind = MRRateEvidenceNone; }
    if (evidence) *evidence = kind;
    return rate;
}

@interface MRSampleEvent : NSObject
@property(nonatomic) NSTimeInterval at;
@property(nonatomic) double rate;
@property(nonatomic) MRRateEvidence kind;
@end
@implementation MRSampleEvent
@end

@implementation MRRateMonitor {
    NSTask *_process;
    NSFileHandle *_handle;
    NSMutableData *_pending;
    NSMutableArray<MRSampleEvent *> *_events;
    NSTimer *_timer;
    NSString *_trackIdentity;
    BOOL _wasPlaying;
    NSTimeInterval _transition;
    NSTimeInterval _lastEmission;
    double _observed;
    MRRateEvidence _strongest;
    BOOL _hasAnchor;
}

- (void)playbackInfo:(NSNotification *)notification {
    NSDictionary *info = notification.userInfo;
    NSString *state = info[@"Player State"];
    if (![state isKindOfClass:NSString.class]) return;
    BOOL playing = [state isEqualToString:@"Playing"];
    if (!playing) {
        _wasPlaying = NO;
        return;
    }
    NSString *identity = [info[@"PersistentID"] description];
    if (!identity.length) identity = [NSString stringWithFormat:@"%@ / %@ / %@", info[@"Name"] ?: @"",
                                     info[@"Artist"] ?: @"", info[@"Album"] ?: @""];
    BOOL different = !_wasPlaying || ![identity isEqualToString:_trackIdentity];
    _wasPlaying = YES;
    if (!different) return;
    _trackIdentity = identity;
    _transition = NSProcessInfo.processInfo.systemUptime;
    _hasAnchor = YES;
    _strongest = MRRateEvidenceNone;
    if (self.onTrackChange) self.onTrackChange();
    if (self.onStatus) self.onStatus(@"Detecting the current track’s sample rate…");
    [self scheduleEvaluation];
}

- (void)scheduleEvaluation {
    if (_timer) return;
    __weak typeof(self) weakSelf = self;
    _timer = [NSTimer scheduledTimerWithTimeInterval:0.44 repeats:NO block:^(NSTimer *timer) {
        (void)timer;
        [weakSelf evaluate];
    }];
}

- (void)evaluate {
    _timer = nil;
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    BOOL aroundTrackChange = _hasAnchor && now - _transition < 3.1;
    MRSampleEvent *best = nil;
    for (MRSampleEvent *event in _events.reverseObjectEnumerator) {
        if (now - event.at > 3.2) break;
        if (aroundTrackChange) {
            if (event.at < _transition - 0.75 || event.at > _transition + 2.8) continue;
            if (event.at < _transition - 0.12 && event.rate == _observed) continue;
        } else {
            if (now - event.at > 1.35) continue;
            if (event.kind < MRRateEvidenceFormat || (_observed && event.kind != MRRateEvidencePlayback)) continue;
        }
        if (!best || event.kind > best.kind) {
            best = event;
        } else if (aroundTrackChange && event.kind == best.kind) {
            BOOL currentPlayback = event.at >= _transition - 0.12;
            BOOL previousPlayback = best.at >= _transition - 0.12;
            if ((currentPlayback && !previousPlayback) || (currentPlayback == previousPlayback &&
                fabs(event.at - _transition) < fabs(best.at - _transition))) best = event;
        }
    }
    if (!best || (aroundTrackChange && best.kind < _strongest)) return;
    if (best.rate != _observed && !aroundTrackChange && now - _lastEmission < 1.05) return;
    if (aroundTrackChange) _strongest = best.kind;
    _observed = best.rate;
    _lastEmission = now;
    if (self.onRate) self.onRate(best.rate, best.kind);
}

- (void)handleMessage:(NSString *)message {
    MRRateEvidence kind;
    double rate = MRParseMusicRate(message, &kind);
    if (!rate) return;
    MRSampleEvent *event = [MRSampleEvent new];
    event.rate = rate;
    event.kind = kind;
    event.at = NSProcessInfo.processInfo.systemUptime;
    [_events addObject:event];
    while (_events.count > 60 || (_events.count > 1 && event.at - _events.firstObject.at > 5))
        [_events removeObjectAtIndex:0];
    if (rate != _observed || (_hasAnchor && event.at - _transition < 3.1))
        [self scheduleEvaluation];
}

- (void)consumeData:(NSData *)data from:(NSFileHandle *)file {
    if (file != _handle) return;
    if (!data.length) {
        if (self.onStatus) self.onStatus(@"Apple Music log monitoring stopped.");
        return;
    }
    [_pending appendData:data];
    for (;;) {
        const UInt8 *bytes = _pending.bytes;
        const UInt8 *end = memchr(bytes, '\n', _pending.length);
        if (!end) break;
        NSUInteger length = (NSUInteger)(end - bytes);
        NSData *line = [_pending subdataWithRange:NSMakeRange(0, length)];
        [_pending replaceBytesInRange:NSMakeRange(0, length + 1) withBytes:NULL length:0];
        id json = [NSJSONSerialization JSONObjectWithData:line options:0 error:NULL];
        if ([json isKindOfClass:NSDictionary.class] && [json[@"eventMessage"] isKindOfClass:NSString.class])
            [self handleMessage:json[@"eventMessage"]];
    }
    if (_pending.length > 131072) [_pending setLength:0];
}

- (void)start {
    if (_process) return;
    _pending = [NSMutableData data];
    _events = [NSMutableArray array];
    _observed = 0;
    _lastEmission = 0;
    _hasAnchor = NO;
    _wasPlaying = NO;
    _trackIdentity = nil;

    NSDistributedNotificationCenter *notifications = NSDistributedNotificationCenter.defaultCenter;
    for (NSString *name in @[@"com.apple.Music.playerInfo", @"com.apple.iTunes.playerInfo"])
        [notifications addObserver:self selector:@selector(playbackInfo:) name:name object:nil
            suspensionBehavior:NSNotificationSuspensionBehaviorDeliverImmediately];
    _process = [NSTask new];
    _process.executableURL = [NSURL fileURLWithPath:@"/usr/bin/log"];
    _process.arguments = @[@"stream", @"--style", @"ndjson", @"--level", @"debug", @"--predicate",
        @"process == \"Music\" AND (eventMessage CONTAINS[c] \"activeFormat:\" OR eventMessage CONTAINS \"srcASBD->mSampleRate \" OR eventMessage CONTAINS \"asbdSampleRate\" OR eventMessage CONTAINS \"ACAppleLosslessDecoder.cpp\")"];
    NSPipe *pipe = [NSPipe pipe];
    _process.standardOutput = pipe;
    _process.standardError = NSFileHandle.fileHandleWithNullDevice;
    _handle = pipe.fileHandleForReading;
    __weak typeof(self) weakSelf = self;
    _handle.readabilityHandler = ^(NSFileHandle *file) {
        NSData *data = file.availableData;
        if (!data.length) file.readabilityHandler = nil;
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf consumeData:data from:file]; });
    };
    if (![_process launchAndReturnError:NULL]) {
        [self stop];
        if (self.onStatus) self.onStatus(@"Could not read Apple Music logs.");
    }
}

- (void)stop {
    [NSDistributedNotificationCenter.defaultCenter removeObserver:self];
    [_timer invalidate];
    _timer = nil;
    _handle.readabilityHandler = nil;
    _handle = nil;
    if (_process.isRunning) [_process terminate];
    _process = nil;
}

@end
