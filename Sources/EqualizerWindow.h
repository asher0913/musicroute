#import <AppKit/AppKit.h>
#include "Equalizer.h"

@interface MREQWindow : NSWindowController
- (instancetype)initWithSettings:(MREQSettings)settings changeHandler:(void (^)(MREQSettings))changeHandler;
- (void)showOutputFormat:(NSString *)format overFullScale:(BOOL)overFullScale;
@end
