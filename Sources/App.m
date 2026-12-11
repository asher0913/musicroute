#import "Localization.h"
#import "App.h"
#import "EqualizerWindow.h"
#import "RateMonitor.h"
#import "Route.h"
#import <os/log.h>

static NSString *RateLabel(double value) {
    if (!value) return @"—";
    return [NSString stringWithFormat:@"%g kHz", value / 1000.0];
}

static NSString *BitrateLabel(double value) {
    return value > 0 ? [NSString stringWithFormat:@"%g kb/s", value / 1000.0] : @"—";
}

static NSString *OutputFormatLabel(NSString *uid) {
    MRPCMOutputFormat format = MRDevicePCMFormat(MRDeviceForUID(uid));
    if (!format.bitsPerChannel || !format.sampleRate) return MRText(@"Output PCM format unavailable");
    return [NSString stringWithFormat:format.floatingPoint
                ? MRText(@"Output PCM: %u-bit float · %@")
                : MRText(@"Output PCM: %u-bit integer · %@"),
            format.bitsPerChannel, RateLabel(format.sampleRate)];
}

static NSDictionary *OutputForUID(NSArray<NSDictionary *> *outputs, NSString *uid) {
    for (NSDictionary *output in outputs) if ([output[@"uid"] isEqualToString:uid]) return output;
    return nil;
}

static MREQSettings LoadEqualizer(NSUserDefaults *preferences) {
    MREQSettings settings = {.enabled = [preferences boolForKey:@"equalizerEnabled"],
        .preamp = MREQClampGain([preferences floatForKey:@"equalizerPreamp"])};
    NSArray *stored = [preferences arrayForKey:@"equalizerBands"];
    for (NSUInteger i = 0; i < MIN(stored.count, MREQBandCount); i++)
        if ([stored[i] isKindOfClass:NSNumber.class]) settings.bands[i] = MREQClampGain([stored[i] floatValue]);
    return settings;
}

@implementation MRApp {
    NSStatusItem *_item;
    MRRoute *_route;
    MRRateMonitor *_monitor;
    dispatch_queue_t _audio;
    NSTimer *_healthTimer;
    NSString *_selectedUID;
    NSString *_usedUID;
    NSString *_detail;
    NSString *_error;
    NSArray<NSDictionary *> *_lastDevices;
    double _sourceRate;
    double _actualRate;
    double _bitrate;
    NSInteger _displayMode;
    MRRouteSource _routeSource;
    MREQSettings _eqSettings;
    MREQWindow *_eqWindow;
    UInt64 _lastOverFullScaleBlocks;
    NSTimeInterval _overFullScaleUntil;
    BOOL _active;
    BOOL _direct;
    BOOL _busy;
    BOOL _quitting;
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    (void)notification;
    _route = [MRRoute new];
    _monitor = [MRRateMonitor new];
    _audio = dispatch_queue_create("dev.asher0913.MusicRoute.Audio", DISPATCH_QUEUE_SERIAL);
    NSUserDefaults *preferences = NSUserDefaults.standardUserDefaults;
    [preferences registerDefaults:@{@"exclusive": @YES, @"displayMode": @3}];
    NSInteger source = [preferences integerForKey:@"routeSource"];
    if ([preferences objectForKey:@"routeSource"] && source >= MRRouteSourceAppleMusic && source <= MRRouteSourceSystemMix)
        _routeSource = source;
    else
        _routeSource = [preferences boolForKey:@"exclusive"] ? MRRouteSourceAppleMusic : MRRouteSourceSystemMix;
    _eqSettings = LoadEqualizer(preferences);
    [_route setEqualizerSettings:_eqSettings];
    _selectedUID = [preferences stringForKey:@"outputUID"];
    _displayMode = [preferences integerForKey:@"displayMode"];

    _item = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"MusicRoute"];
    menu.delegate = self;
    menu.autoenablesItems = NO;
    _item.menu = menu;
    [self updateIndicator];
    dispatch_async(_audio, ^{ MRRecoverRoute(); });

    __weak typeof(self) weakSelf = self;
    _monitor.onTrackChange = ^{ [weakSelf clearDirectTrackRate]; };
    _monitor.onRate = ^(double rate, MRRateEvidence evidence) {
        (void)evidence;
        [weakSelf recognizedRate:rate];
    };
    _monitor.onStatus = ^(NSString *status) { [weakSelf updateDetail:status]; };
    _healthTimer = [NSTimer scheduledTimerWithTimeInterval:0.55 repeats:YES block:^(NSTimer *timer) {
        (void)timer;
        [weakSelf checkRoute];
    }];
}

- (void)clearDirectTrackRate {
    if (_direct) _sourceRate = 0;
}

- (void)updateDetail:(NSString *)status {
    _detail = status;
    [self updateIndicator];
}

- (void)updateIndicator {
    NSStatusBarButton *button = _item.button;
    BOOL running = _active || _direct;
    button.image = [NSImage imageWithSystemSymbolName:running ? @"waveform.circle.fill" : @"waveform.circle"
                             accessibilityDescription:@"MusicRoute"];
    button.imagePosition = NSImageLeading;
    NSMutableArray<NSString *> *labels = [NSMutableArray array];
    if (running && _actualRate && (_displayMode == 1 || _displayMode == 3)) [labels addObject:RateLabel(_actualRate)];
    if (running && _bitrate && (_displayMode == 2 || _displayMode == 3)) [labels addObject:BitrateLabel(_bitrate)];
    button.title = labels.count ? [@" " stringByAppendingString:[labels componentsJoinedByString:@" · "]] : @"";
    NSString *tooltip = @"MusicRoute";
    if (running) {
        tooltip = !_direct && _routeSource == MRRouteSourceSpotify
            ? [NSString stringWithFormat:MRText(@"MusicRoute · Spotify · Output %@ · PCM %@"), RateLabel(_actualRate), BitrateLabel(_bitrate)]
            : [NSString stringWithFormat:MRText(@"MusicRoute · Apple Music %@ · Output %@ · PCM %@"),
                                         RateLabel(_sourceRate), RateLabel(_actualRate), BitrateLabel(_bitrate)];
    }
    button.toolTip = _error ?: tooltip;
    button.accessibilityLabel = @"MusicRoute";
}

- (void)addText:(NSString *)title to:(NSMenu *)menu {
    NSMenuItem *row = [[NSMenuItem alloc] initWithTitle:title action:nil keyEquivalent:@""];
    row.enabled = NO;
    [menu addItem:row];
}

- (NSMenuItem *)addAction:(NSString *)title action:(SEL)action enabled:(BOOL)enabled to:(NSMenu *)menu {
    NSMenuItem *row = [[NSMenuItem alloc] initWithTitle:title action:action keyEquivalent:@""];
    row.target = self;
    row.enabled = enabled;
    [menu addItem:row];
    return row;
}

- (void)menuNeedsUpdate:(NSMenu *)menu {
    [menu removeAllItems];
    BOOL driver = MRDeviceForUID(MRSinkUID) != kAudioObjectUnknown;
    BOOL currentDriver = driver && MRDriverSupportsVisibility();
    NSArray<NSDictionary *> *devices = MROutputs();
    [self addText:@"MusicRoute" to:menu];
    if (_busy) [self addText:MRText(@"Configuring audio…") to:menu];
    if (_error) [self addText:_error to:menu];
    if (_active || _direct) {
        NSString *name = OutputForUID(devices, _usedUID)[@"name"];
        if (!name && !_direct) name = _usedUID;
        if (!_direct && _routeSource == MRRouteSourceSpotify)
            [self addText:MRText(@"Spotify output target: 44.1 kHz") to:menu];
        else
            [self addText:[NSString stringWithFormat:MRText(@"Apple Music: %@"), _sourceRate ? RateLabel(_sourceRate) : MRText(@"Waiting for sample rate")] to:menu];
        [self addText:[NSString stringWithFormat:MRText(@"Actual output: %@ · %@"), name ?: @"—", RateLabel(_actualRate)] to:menu];
        [self addText:OutputFormatLabel(_usedUID) to:menu];
        [self addText:[NSString stringWithFormat:MRText(@"PCM bitrate: %@"), BitrateLabel(_bitrate)] to:menu];
        if (_detail) [self addText:MRText(_detail) to:menu];
    }
    [menu addItem:NSMenuItem.separatorItem];
    [self addAction:_direct ? MRText(@"Stop Direct Sample Rate Switching") : MRText(@"Start Direct Sample Rate Switching")
             action:@selector(toggleDirect:) enabled:!_active && !_busy to:menu];
    if (currentDriver) {
        [self addAction:_active ? MRText(@"Stop and Restore System Audio") : MRText(@"Start Audio Forwarding")
                 action:@selector(toggleRoute:) enabled:!_direct && !_busy && (devices.count || _active) to:menu];
    } else {
        [self addAction:driver ? MRText(@"Update Virtual Audio Driver…") : MRText(@"Install Virtual Audio Driver…")
                 action:@selector(installDriver:) enabled:!_direct && !_busy to:menu];
    }

    if (!_direct) {
        NSMenuItem *source = [[NSMenuItem alloc] initWithTitle:MRText(@"Forward Audio From") action:nil keyEquivalent:@""];
        NSMenu *sources = [[NSMenu alloc] initWithTitle:source.title];
        sources.autoenablesItems = NO;
        NSArray<NSString *> *sourceNames = @[MRText(@"Apple Music Only"), MRText(@"Spotify Only"),
                                             MRText(@"Apple Music and Spotify"), MRText(@"System Mix")];
        for (NSUInteger i = 0; i < sourceNames.count; i++) {
            NSMenuItem *choice = [self addAction:sourceNames[i] action:@selector(selectSource:) enabled:!_busy to:sources];
            choice.tag = (NSInteger)i;
            choice.state = choice.tag == _routeSource ? NSControlStateValueOn : NSControlStateValueOff;
        }
        source.submenu = sources;
        [menu addItem:source];

        NSMenuItem *output = [[NSMenuItem alloc] initWithTitle:MRText(@"Output Device") action:nil keyEquivalent:@""];
        NSMenu *outputs = [[NSMenu alloc] initWithTitle:MRText(@"Output Device")];
        outputs.autoenablesItems = NO;
        NSMenuItem *automatic = [self addAction:MRText(@"Automatic (Follow Headphone Connections)") action:@selector(selectOutput:) enabled:!_busy to:outputs];
        automatic.state = _selectedUID ? NSControlStateValueOff : NSControlStateValueOn;
        for (NSDictionary *device in devices) {
            NSMenuItem *choice = [self addAction:device[@"name"] action:@selector(selectOutput:) enabled:!_busy to:outputs];
            choice.representedObject = device[@"uid"];
            choice.state = [_selectedUID isEqualToString:device[@"uid"]] ? NSControlStateValueOn : NSControlStateValueOff;
        }
        output.submenu = outputs;
        [menu addItem:output];
        NSMenuItem *eq = [self addAction:MRText(@"Equalizer…") action:@selector(openEqualizer:) enabled:YES to:menu];
        eq.state = _eqSettings.enabled ? NSControlStateValueOn : NSControlStateValueOff;
    }
    NSMenuItem *display = [[NSMenuItem alloc] initWithTitle:MRText(@"Menu Bar Display") action:nil keyEquivalent:@""];
    NSMenu *displayOptions = [[NSMenu alloc] initWithTitle:MRText(@"Menu Bar Display")];
    displayOptions.autoenablesItems = NO;
    NSArray<NSString *> *titles = @[MRText(@"Icon Only"), MRText(@"Show Sample Rate"), MRText(@"Show PCM Bitrate"), MRText(@"Show Sample Rate and Bitrate")];
    for (NSUInteger index = 0; index < titles.count; index++) {
        NSMenuItem *choice = [self addAction:titles[index] action:@selector(selectDisplay:) enabled:YES to:displayOptions];
        choice.tag = (NSInteger)index;
        choice.state = choice.tag == _displayMode ? NSControlStateValueOn : NSControlStateValueOff;
    }
    display.submenu = displayOptions;
    [menu addItem:display];

    NSMenuItem *language = [[NSMenuItem alloc] initWithTitle:MRText(@"Language") action:nil keyEquivalent:@""];
    NSMenu *languages = [[NSMenu alloc] initWithTitle:language.title];
    languages.autoenablesItems = NO;
    NSString *selectedLanguage = MRLanguage();
    NSArray<NSString *> *languageNames = @[@"English", @"简体中文"];
    NSArray<NSString *> *languageCodes = @[@"en", @"zh-Hans"];
    for (NSUInteger index = 0; index < languageNames.count; index++) {
        NSMenuItem *choice = [self addAction:languageNames[index] action:@selector(selectLanguage:) enabled:!_busy to:languages];
        choice.representedObject = languageCodes[index];
        choice.state = [selectedLanguage isEqualToString:choice.representedObject] ? NSControlStateValueOn : NSControlStateValueOff;
    }
    language.submenu = languages;
    [menu addItem:language];
    [menu addItem:NSMenuItem.separatorItem];
    [self addAction:MRText(@"Open Audio MIDI Setup") action:@selector(openMIDI:) enabled:YES to:menu];
    if (_error && !_direct) [self addAction:MRText(@"Open System Audio Recording Permissions") action:@selector(openAudioPermission:) enabled:YES to:menu];
    if (driver) [self addAction:MRText(@"Remove Virtual Audio Driver…") action:@selector(removeDriver:) enabled:!_direct && !_active && !_busy to:menu];
    [self addAction:MRText(@"Quit MusicRoute") action:@selector(quit:) enabled:!_busy to:menu].keyEquivalent = @"q";
}

- (void)openMIDI:(id)sender {
    (void)sender;
    [NSWorkspace.sharedWorkspace openURL:[NSURL fileURLWithPath:@"/System/Applications/Utilities/Audio MIDI Setup.app"]];
}

- (void)openAudioPermission:(id)sender {
    (void)sender;
    [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"]];
}

- (void)selectDisplay:(NSMenuItem *)sender {
    _displayMode = sender.tag;
    [NSUserDefaults.standardUserDefaults setInteger:_displayMode forKey:@"displayMode"];
    [self updateIndicator];
}

- (void)selectLanguage:(NSMenuItem *)sender {
    MRSetLanguage(sender.representedObject);
    BOOL visible = _eqWindow.window.isVisible;
    [_eqWindow close];
    _eqWindow = nil;
    if (visible) [self openEqualizer:nil];
    [self updateIndicator];
}

- (void)openEqualizer:(id)sender {
    (void)sender;
    if (!_eqWindow) {
        __weak typeof(self) weakSelf = self;
        _eqWindow = [[MREQWindow alloc] initWithSettings:_eqSettings changeHandler:^(MREQSettings settings) {
            [weakSelf updateEqualizer:settings];
        }];
    }
    [NSApp activate];
    [_eqWindow showWindow:nil];
    [_eqWindow.window makeKeyAndOrderFront:nil];
    [self updateEqualizerReadout];
}

- (void)updateEqualizerReadout {
    UInt64 overFullScale = _route.overFullScaleBlocks;
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (!_active || !_eqSettings.enabled) _overFullScaleUntil = 0;
    else if (overFullScale > _lastOverFullScaleBlocks) _overFullScaleUntil = now + 3;
    _lastOverFullScaleBlocks = overFullScale;
    if (_eqWindow.window.isVisible) {
        NSString *format = _active ? OutputFormatLabel(_usedUID) : MRText(@"Start forwarding to see the output PCM format.");
        [_eqWindow showOutputFormat:format overFullScale:now < _overFullScaleUntil];
    }
}

- (void)updateEqualizer:(MREQSettings)settings {
    _eqSettings = settings;
    NSMutableArray<NSNumber *> *bands = [NSMutableArray arrayWithCapacity:MREQBandCount];
    for (NSUInteger i = 0; i < MREQBandCount; i++) [bands addObject:@(settings.bands[i])];
    NSUserDefaults *preferences = NSUserDefaults.standardUserDefaults;
    [preferences setBool:settings.enabled forKey:@"equalizerEnabled"];
    [preferences setFloat:settings.preamp forKey:@"equalizerPreamp"];
    [preferences setObject:bands forKey:@"equalizerBands"];
    dispatch_async(_audio, ^{ [self->_route setEqualizerSettings:settings]; });
    [self updateEqualizerReadout];
}

- (void)toggleDirect:(id)sender {
    (void)sender;
    if (_busy || _active) return;
    _direct = !_direct;
    _usedUID = nil;
    _sourceRate = 0;
    _actualRate = 0;
    _bitrate = 0;
    _detail = nil;
    _error = nil;
    if (_direct) {
        [_monitor start];
        [self checkDirectOutput:NO];
    } else {
        [_monitor stop];
    }
    [self updateIndicator];
}

- (void)checkDirectOutput:(BOOL)match {
    NSString *uid = MRDefaultUID(kAudioHardwarePropertyDefaultOutputDevice);
    AudioDeviceID output = OutputForUID(MROutputs(), uid) ? MRDeviceForUID(uid) : kAudioObjectUnknown;
    double actual = MRDeviceRate(output);
    double bitrate = MRDevicePCMBitrate(output);
    BOOL changed = (uid || _usedUID) && ![_usedUID isEqualToString:uid];
    BOOL becameAvailable = actual > 0 && _actualRate == 0;
    BOOL refresh = changed || actual != _actualRate || bitrate != _bitrate;
    _usedUID = uid;
    _actualRate = actual;
    _bitrate = bitrate;
    if (!output) {
        if (!_error || changed) {
            _error = MRText(@"Choose speakers, wired headphones, or a USB audio device in macOS Sound.");
            [self updateIndicator];
        }
        return;
    }
    if (changed || becameAvailable) _error = nil;
    double requested = _sourceRate;
    if ((match || changed || becameAvailable) && requested > 0) {
        _error = nil;
        refresh = YES;
        if (actual != requested) {
            _busy = YES;
            dispatch_async(_audio, ^{
                NSString *message = nil;
                if ([uid isEqualToString:MRDefaultUID(kAudioHardwarePropertyDefaultOutputDevice)])
                    MRSetDirectSampleRate(output, requested, &message);
                dispatch_async(dispatch_get_main_queue(), ^{
                    self->_busy = NO;
                    if (self->_quitting) return;
                    self->_error = message;
                    [self checkDirectOutput:self->_sourceRate != requested];
                    [self updateIndicator];
                });
            });
        }
    }
    if (refresh) [self updateIndicator];
}

- (void)toggleRoute:(id)sender {
    (void)sender;
    if (_active) { [self stopRoute]; return; }
    if (_busy || _direct) return;
    _sourceRate = 0;
    _error = nil;
    _detail = nil;
    _busy = YES;
    NSString *selected = _selectedUID;
    MRRouteSource source = _routeSource;
    double requested = [self forwardingRate];
    _lastDevices = MROutputs();
    if (source != MRRouteSourceSpotify) [_monitor start];
    dispatch_async(_audio, ^{
        NSString *message = nil;
        BOOL ok = [self->_route startWithOutput:selected source:source sampleRate:requested message:&message];
        NSString *uid = self->_route.outputUID;
        double rate = self->_route.actualRate;
        double bitrate = MRDevicePCMBitrate(MRDeviceForUID(uid));
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_busy = NO;
            self->_active = ok;
            self->_actualRate = rate;
            self->_bitrate = bitrate;
            self->_usedUID = uid;
            self->_error = message;
            if (!ok) [self->_monitor stop];
            [self updateIndicator];
            if (ok && self->_sourceRate) [self recognizedRate:self->_sourceRate];
        });
    });
}

- (void)stopRoute {
    if (_busy) return;
    [_monitor stop];
    _busy = YES;
    dispatch_async(_audio, ^{
        [self->_route stop];
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_active = NO;
            self->_busy = NO;
            self->_actualRate = 0;
            self->_bitrate = 0;
            self->_sourceRate = 0;
            self->_usedUID = nil;
            self->_detail = nil;
            self->_error = nil;
            [self updateIndicator];
        });
    });
}

- (void)recognizedRate:(double)rate {
    BOOL first = _sourceRate == 0;
    _sourceRate = rate;
    _detail = nil;
    if (_direct && !_busy && (first || _actualRate != rate)) [self checkDirectOutput:YES];
    if (_active && !_busy && (first || _actualRate != rate)) [self reconfigure:_usedUID restart:NO];
    [self updateIndicator];
}

- (double)forwardingRate {
    return _routeSource == MRRouteSourceSpotify ? 44100 : _sourceRate;
}

- (void)selectSource:(NSMenuItem *)sender {
    if (_busy || _direct || sender.tag == _routeSource) return;
    MRRouteSource previous = _routeSource;
    _routeSource = sender.tag;
    [NSUserDefaults.standardUserDefaults setInteger:_routeSource forKey:@"routeSource"];
    if (!_active) return;
    if (_routeSource == MRRouteSourceSpotify || previous == MRRouteSourceSpotify) {
        _sourceRate = 0;
        _detail = nil;
        if (_routeSource == MRRouteSourceSpotify) [_monitor stop];
        else [_monitor start];
    }
    [self reconfigure:_usedUID restart:NO];
}

- (void)selectOutput:(NSMenuItem *)sender {
    _selectedUID = sender.representedObject;
    [NSUserDefaults.standardUserDefaults setObject:_selectedUID forKey:@"outputUID"];
    if (_active && _selectedUID && ![_selectedUID isEqualToString:_usedUID]) [self reconfigure:_selectedUID restart:NO];
}

- (void)reconfigure:(NSString *)uid restart:(BOOL)restart {
    if (_busy || !_active || !uid) return;
    _busy = YES;
    double requested = [self forwardingRate];
    MRRouteSource source = _routeSource;
    dispatch_async(_audio, ^{
        NSString *message = nil;
        if (restart) [self->_route stop];
        BOOL ok = restart ? [self->_route startWithOutput:uid source:source sampleRate:requested message:&message] :
                  [self->_route changeOutput:uid source:source sampleRate:requested message:&message];
        if (!ok) [self->_route stop];
        NSString *used = self->_route.outputUID;
        double actual = self->_route.actualRate;
        double bitrate = MRDevicePCMBitrate(MRDeviceForUID(used));
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_busy = NO;
            self->_active = ok;
            self->_usedUID = used;
            self->_actualRate = actual;
            self->_bitrate = bitrate;
            self->_error = message;
            if (!ok) [self->_monitor stop];
            if (ok && [self forwardingRate] != requested) [self reconfigure:used restart:NO];
            [self updateIndicator];
        });
    });
}

- (void)checkRoute {
    if (_busy) return;
    [self updateEqualizerReadout];
    if (_direct) {
        [self checkDirectOutput:NO];
        return;
    }
    if (!_active) {
        dispatch_async(_audio, ^{ MRObserveIdleOutput(); });
        return;
    }
    NSString *current = MRDefaultUID(kAudioHardwarePropertyDefaultOutputDevice);
    NSArray<NSDictionary *> *devices = MROutputs();
    NSDictionary *actual = OutputForUID(devices, _usedUID);
    NSDictionary *changed = OutputForUID(devices, current);

    if (![current isEqualToString:MRSinkUID]) {
        if (changed && !_selectedUID) {
            [self reconfigure:current restart:YES];
        } else {
            [self stopRoute];
        }
        return;
    }
    if (!actual) {
        NSString *fallback = devices.firstObject[@"uid"];
        if (fallback) [self reconfigure:fallback restart:NO];
        else [self stopRoute];
        return;
    }
    if (_selectedUID && ![_selectedUID isEqualToString:_usedUID] && OutputForUID(devices, _selectedUID)) {
        [self reconfigure:_selectedUID restart:NO];
        return;
    }

    if (!_selectedUID) {
        for (NSDictionary *device in devices) {
            NSString *uid = device[@"uid"];
            if (!OutputForUID(_lastDevices, uid) &&
                ([uid hasPrefix:@"BuiltInHeadphone"] || [device[@"transport"] unsignedIntValue] == kAudioDeviceTransportTypeUSB)) {
                _lastDevices = devices;
                [self reconfigure:uid restart:NO];
                return;
            }
        }
    }
    _lastDevices = devices;

    double nativeRate = MRDeviceRate(MRDeviceForUID(_usedUID));
    if (nativeRate > 0 && _actualRate && nativeRate != _actualRate) {
        [self reconfigure:_usedUID restart:NO];
        return;
    }
    double bitrate = MRDevicePCMBitrate(MRDeviceForUID(_usedUID));
    if (bitrate != _bitrate) { _bitrate = bitrate; [self updateIndicator]; }
    dispatch_async(_audio, ^{ [self->_route refreshAudio]; });
}

- (void)performDriverOperation:(NSString *)operation {
    if (_busy || _active || _direct) return;
    _busy = YES;
    _error = nil;
    NSString *authorizationPrompt = [operation isEqualToString:@"remove"] ?
        MRText(@"MusicRoute needs administrator permission to remove its virtual audio driver. Audio will briefly stop.") :
        MRText(@"MusicRoute needs administrator permission to install its virtual audio driver. Audio will briefly stop.");
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSBundle *bundle = NSBundle.mainBundle;
        NSString *temporary = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        NSString *stagedApp = [temporary stringByAppendingPathComponent:@"MusicRoute.app"];
        NSString *script = [temporary stringByAppendingPathComponent:@"change-driver.sh"];
        NSFileManager *files = NSFileManager.defaultManager;
        NSError *error = nil;
        BOOL staged = [files createDirectoryAtPath:temporary withIntermediateDirectories:NO
            attributes:@{NSFilePosixPermissions:@0700} error:&error] &&
            [files copyItemAtPath:bundle.bundlePath toPath:stagedApp error:&error] &&
            [files copyItemAtPath:[bundle pathForResource:@"change-driver" ofType:@"sh"] toPath:script error:&error];
        NSString *message = error.localizedDescription;
        if (staged) {
            NSTask *task = [NSTask new];
            task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/osascript"];
            task.arguments = @[[bundle pathForResource:@"authorize-driver" ofType:@"applescript"],
                script, operation, stagedApp, [bundle objectForInfoDictionaryKey:@"MusicRouteSigningTeam"], authorizationPrompt];
            NSPipe *errors = [NSPipe pipe];
            task.standardError = errors;
            if ([task launchAndReturnError:&error]) {
                NSData *result = errors.fileHandleForReading.readDataToEndOfFile;
                [task waitUntilExit];
                if (task.terminationStatus != EXIT_SUCCESS) {
                    message = [[NSString alloc] initWithData:result encoding:NSUTF8StringEncoding];
                    if (!message.length) message = MRText(@"The virtual audio driver operation did not complete.");
                }
            } else {
                message = error.localizedDescription;
            }
        }
        [files removeItemAtPath:temporary error:NULL];
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_busy = NO;
            self->_error = message.length ? [message stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : nil;
            [self updateIndicator];
        });
    });
}

- (void)installDriver:(id)sender { (void)sender; [self performDriverOperation:@"install"]; }
- (void)removeDriver:(id)sender { (void)sender; [self performDriverOperation:@"remove"]; }
- (void)quit:(id)sender { (void)sender; [NSApp terminate:nil]; }

- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender {
    (void)sender;
    if (_quitting) return NSTerminateLater;
    _quitting = YES;
    [_healthTimer invalidate];
    [_monitor stop];
    dispatch_async(_audio, ^{
        [self->_route stop];
        dispatch_async(dispatch_get_main_queue(), ^{ [NSApp replyToApplicationShouldTerminate:YES]; });
    });
    return NSTerminateLater;
}

@end
