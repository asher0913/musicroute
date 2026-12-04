#import "Localization.h"

static NSString *const languageKey = @"interfaceLanguage";

NSString *MRLanguage(void) {
    NSString *stored = [NSUserDefaults.standardUserDefaults stringForKey:languageKey];
    return [stored isEqualToString:@"zh-Hans"] ? @"zh-Hans" : @"en";
}

void MRSetLanguage(NSString *language) {
    NSString *selected = [language isEqualToString:@"zh-Hans"] ? @"zh-Hans" : @"en";
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults setObject:selected forKey:languageKey];
    [defaults setObject:@[selected] forKey:@"AppleLanguages"];
}

NSString *MRText(NSString *key) {
    NSString *directory = [MRLanguage() stringByAppendingPathExtension:@"lproj"];
    NSURL *url = [NSBundle.mainBundle.resourceURL URLByAppendingPathComponent:directory isDirectory:YES];
    NSBundle *bundle = url ? [NSBundle bundleWithURL:url] : nil;
    return [bundle localizedStringForKey:key value:key table:nil] ?: key;
}
