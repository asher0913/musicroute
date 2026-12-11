#import "EqualizerWindow.h"
#import "Localization.h"
#include <math.h>

@implementation MREQWindow {
    MREQSettings _settings;
    void (^_changeHandler)(MREQSettings);
    NSButton *_enabled;
    NSMutableArray<NSSlider *> *_sliders;
    NSMutableArray<NSTextField *> *_values;
    NSTextField *_outputFormat;
    NSTextField *_overFullScale;
}

- (instancetype)initWithSettings:(MREQSettings)settings changeHandler:(void (^)(MREQSettings))changeHandler {
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 790, 350)
        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable backing:NSBackingStoreBuffered defer:NO];
    if (!(self = [super initWithWindow:window])) return nil;
    _settings = settings;
    _changeHandler = [changeHandler copy];
    _sliders = [NSMutableArray array];
    _values = [NSMutableArray array];
    window.title = MRText(@"MusicRoute Equalizer");
    window.releasedWhenClosed = NO;

    _enabled = [NSButton checkboxWithTitle:MRText(@"Enable Equalizer") target:self action:@selector(changeEnabled:)];
    _enabled.state = settings.enabled ? NSControlStateValueOn : NSControlStateValueOff;
    NSButton *reset = [NSButton buttonWithTitle:MRText(@"Reset to Flat") target:self action:@selector(reset:)];
    NSView *spacer = [NSView new];
    [spacer setContentHuggingPriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSStackView *toolbar = [NSStackView stackViewWithViews:@[_enabled, spacer, reset]];
    toolbar.distribution = NSStackViewDistributionFill;
    toolbar.alignment = NSLayoutAttributeCenterY;

    NSMutableArray<NSView *> *columns = [NSMutableArray array];
    [columns addObject:[self sliderColumn:MRText(@"Preamp") index:MREQBandCount gain:settings.preamp]];
    NSBox *divider = [NSBox new];
    divider.boxType = NSBoxSeparator;
    divider.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [divider.widthAnchor constraintEqualToConstant:1],
        [divider.heightAnchor constraintEqualToConstant:135],
    ]];
    [columns addObject:divider];
    for (NSUInteger i = 0; i < MREQBandCount; i++) {
        double frequency = MREQFrequencies[i];
        NSString *name = frequency < 1000 ? [NSString stringWithFormat:@"%g Hz", frequency]
                                        : [NSString stringWithFormat:@"%g kHz", frequency / 1000];
        [columns addObject:[self sliderColumn:name index:i gain:settings.bands[i]]];
    }
    NSStackView *faders = [NSStackView stackViewWithViews:columns];
    faders.alignment = NSLayoutAttributeCenterY;
    faders.distribution = NSStackViewDistributionFill;
    faders.spacing = 4;

    NSTextField *hint = [NSTextField wrappingLabelWithString:MRText(@"EQ applies to forwarded audio. Lower Preamp when boosting bands to leave room for peaks.")];
    hint.textColor = NSColor.secondaryLabelColor;
    hint.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
    _outputFormat = [NSTextField labelWithString:MRText(@"Start forwarding to see the output PCM format.")];
    _outputFormat.font = [NSFont monospacedDigitSystemFontOfSize:NSFont.smallSystemFontSize weight:NSFontWeightMedium];
    _overFullScale = [NSTextField wrappingLabelWithString:MRText(@"Peak above 0 dBFS. Lower Preamp to prevent clipping.")];
    _overFullScale.textColor = NSColor.systemOrangeColor;
    _overFullScale.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
    _overFullScale.hidden = YES;
    NSStackView *readout = [NSStackView stackViewWithViews:@[_outputFormat, hint, _overFullScale]];
    readout.orientation = NSUserInterfaceLayoutOrientationVertical;
    readout.alignment = NSLayoutAttributeLeading;
    readout.spacing = 5;

    NSStackView *body = [NSStackView stackViewWithViews:@[toolbar, faders, readout]];
    body.orientation = NSUserInterfaceLayoutOrientationVertical;
    body.alignment = NSLayoutAttributeCenterX;
    body.translatesAutoresizingMaskIntoConstraints = NO;
    body.spacing = 16;
    [window.contentView addSubview:body];
    [NSLayoutConstraint activateConstraints:@[
        [body.leadingAnchor constraintEqualToAnchor:window.contentView.leadingAnchor constant:20],
        [body.trailingAnchor constraintEqualToAnchor:window.contentView.trailingAnchor constant:-20],
        [body.topAnchor constraintEqualToAnchor:window.contentView.topAnchor constant:18],
        [body.bottomAnchor constraintLessThanOrEqualToAnchor:window.contentView.bottomAnchor constant:-18],
        [toolbar.widthAnchor constraintEqualToAnchor:body.widthAnchor],
        [readout.widthAnchor constraintEqualToAnchor:body.widthAnchor],
        [hint.widthAnchor constraintEqualToAnchor:readout.widthAnchor],
        [_overFullScale.widthAnchor constraintEqualToAnchor:readout.widthAnchor],
    ]];
    [window center];
    return self;
}

- (void)showOutputFormat:(NSString *)format overFullScale:(BOOL)overFullScale {
    _outputFormat.stringValue = format;
    _overFullScale.hidden = !overFullScale;
}

- (NSStackView *)sliderColumn:(NSString *)name index:(NSUInteger)index gain:(float)gain {
    NSTextField *title = [NSTextField labelWithString:name];
    title.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize weight:NSFontWeightMedium];
    NSSlider *slider = [NSSlider sliderWithValue:gain minValue:-MREQMaxGain maxValue:MREQMaxGain
                                          target:self action:@selector(changeSlider:)];
    slider.vertical = YES;
    slider.continuous = YES;
    slider.tag = (NSInteger)index;
    slider.toolTip = name;
    slider.accessibilityLabel = name;
    NSTextField *value = [NSTextField labelWithString:[self gainText:gain]];
    value.font = [NSFont monospacedDigitSystemFontOfSize:NSFont.smallSystemFontSize weight:NSFontWeightRegular];
    value.textColor = NSColor.secondaryLabelColor;
    [_sliders addObject:slider];
    [_values addObject:value];

    NSStackView *column = [NSStackView stackViewWithViews:@[title, slider, value]];
    column.orientation = NSUserInterfaceLayoutOrientationVertical;
    column.alignment = NSLayoutAttributeCenterX;
    column.spacing = 7;
    [NSLayoutConstraint activateConstraints:@[
        [column.widthAnchor constraintEqualToConstant:59],
        [slider.heightAnchor constraintEqualToConstant:143],
    ]];
    return column;
}

- (NSString *)gainText:(float)gain {
    return gain == 0 ? @"0.0 dB" : [NSString stringWithFormat:@"%+.1f dB", gain];
}

- (void)changeEnabled:(NSButton *)sender {
    _settings.enabled = sender.state == NSControlStateValueOn;
    _changeHandler(_settings);
}

- (void)changeSlider:(NSSlider *)sender {
    float gain = roundf(sender.floatValue * 2) / 2;
    sender.floatValue = gain;
    if (sender.tag == MREQBandCount) _settings.preamp = gain;
    else _settings.bands[sender.tag] = gain;
    NSUInteger index = [_sliders indexOfObjectIdenticalTo:sender];
    _values[index].stringValue = [self gainText:gain];
    _changeHandler(_settings);
}

- (void)reset:(id)sender {
    (void)sender;
    _settings = (MREQSettings){.enabled = _settings.enabled};
    for (NSUInteger i = 0; i < _sliders.count; i++) {
        _sliders[i].floatValue = 0;
        _values[i].stringValue = [self gainText:0];
    }
    _changeHandler(_settings);
}

@end
