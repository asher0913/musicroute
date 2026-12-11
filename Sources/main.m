#import "Route.h"
#import "Localization.h"
#import "App.h"
#import "RateMonitor.h"
#import <AppKit/AppKit.h>

int main(int argc, char *argv[]) {
    @autoreleasepool {
        if (argc == 3 && strcmp(argv[1], "--watch-route") == 0) return MRWaitForRouteOwner(atoi(argv[2]));
        if (argc >= 2 && strcmp(argv[1], "--outputs") == 0) {
            for (NSDictionary *device in MROutputs())
                printf("%s\t%s\t%.0f Hz\t%.0f bit/s\n", [device[@"uid"] UTF8String], [device[@"name"] UTF8String],
                       MRDeviceRate(MRDeviceForUID(device[@"uid"])), MRDevicePCMBitrate(MRDeviceForUID(device[@"uid"])));
            return 0;
        }
        if (argc >= 2 && strcmp(argv[1], "--check-rates") == 0) {
            NSArray *tests = @[
                @[@"subaq_performStartupSync: srcASBD->mSampleRate 48000", @48000, @(MRRateEvidencePlayback)],
                @[@"activeFormat: Samplerate: 44 kHz; GroupID: audio-alac-44100-24-2", @44100, @(MRRateEvidenceFormat)],
                @[@"activeFormat: Samplerate: 96 kHz", @96000, @(MRRateEvidenceFormat)],
                @[@"ACAppleLosslessDecoder.cpp Input format: alac, 2 ch, 88200 Hz, from 24-bit source", @88200, @(MRRateEvidenceDecoder)],
                @[@" formatInfo, sdFormatID = alac, asbdSampleRate = 176.4 kHz", @176400, @(MRRateEvidenceMusic)],
                @[@" formatInfo, sdFormatID = aac, asbdSampleRate = 48.0 kHz", @0, @(MRRateEvidenceNone)],
                @[@"Unrelated mSampleRate 48000", @0, @(MRRateEvidenceNone)]
            ];
            for (NSArray *test in tests) {
                MRRateEvidence evidence;
                if (MRParseMusicRate(test[0], &evidence) != [test[1] doubleValue] || evidence != [test[2] integerValue]) {
                    fprintf(stderr, "Rate parsing failed: %s\n", [test[0] UTF8String]);
                    return 1;
                }
            }
            puts("Rate parsing checks passed (7 cases)");
            return 0;
        }
        if (argc == 4 && strcmp(argv[1], "--follow-test") == 0) {
            MRRoute *route = [MRRoute new];
            MRRateMonitor *monitor = [MRRateMonitor new];
            NSString *message = nil;
            NSString *uid = [NSString stringWithUTF8String:argv[2]];
            if (![route startWithOutput:uid source:MRRouteSourceAppleMusic sampleRate:0 message:&message]) {
                fprintf(stderr, "%s\n", message.UTF8String);
                return 1;
            }
            setbuf(stdout, NULL);
            printf("Started at %.0f Hz\n", route.actualRate);
            __block BOOL failed = NO;
            monitor.onRate = ^(double rate, MRRateEvidence evidence) {
                NSString *failure = nil;
                if (![route changeOutput:uid source:MRRouteSourceAppleMusic sampleRate:rate message:&failure]) {
                    fprintf(stderr, "%s\n", failure.UTF8String);
                    failed = YES;
                    return;
                }
                printf("detected=%.0f evidence=%ld hardware=%.0f pcm=%.0f\n", rate, (long)evidence,
                       route.actualRate, MRDevicePCMBitrate(MRDeviceForUID(route.outputUID)));
            };
            [monitor start];
            NSTimeInterval deadline = NSProcessInfo.processInfo.systemUptime + atoi(argv[3]);
            do {
                [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.7]];
                printf("frames=%llu peak=%.4f\n", route.renderedFrames, route.lastLevel);
                [route refreshAudio];
            } while (!failed && NSProcessInfo.processInfo.systemUptime < deadline);
            [monitor stop];
            [route stop];
            printf("Restored %s\n", [MRDefaultUID(kAudioHardwarePropertyDefaultOutputDevice) UTF8String]);
            return failed ? 1 : 0;
        }
        if (argc >= 2 && strcmp(argv[1], "--smoke") == 0) {
            MRRoute *route = [MRRoute new];
            NSString *message = nil;
            NSString *uid = argc >= 3 ? [NSString stringWithUTF8String:argv[2]] : nil;
            MRRouteSource source = argc < 5 || strcmp(argv[4], "mixed") != 0 ? MRRouteSourceAppleMusic : MRRouteSourceSystemMix;
            int seconds = argc >= 6 ? atoi(argv[5]) : 5;
            if (![route startWithOutput:uid source:source sampleRate:argc >= 4 ? atoi(argv[3]) : 0 message:&message]) {
                fprintf(stderr, "%s\n", message.UTF8String);
                return 1;
            }
            printf("Started %s at %.0f Hz\n", route.outputUID.UTF8String, route.actualRate);
            fflush(stdout);
            while (seconds-- > 0) {
                [NSThread sleepForTimeInterval:1];
                printf("frames=%llu peak=%.4f\n", route.renderedFrames, route.lastLevel);
                fflush(stdout);
                [route refreshAudio];
            }
            [route stop];
            printf("Restored %s\n", [MRDefaultUID(kAudioHardwarePropertyDefaultOutputDevice) UTF8String]);
            return 0;
        }
        MRSetLanguage(MRLanguage());
        NSApplication *app = NSApplication.sharedApplication;
        __attribute__((objc_precise_lifetime)) MRApp *delegate = [MRApp new];
        app.delegate = delegate;
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        [app run];
        return 0;
    }
}
