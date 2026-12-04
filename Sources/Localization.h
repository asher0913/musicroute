#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

NSString *MRLanguage(void);
void MRSetLanguage(NSString *language);
NSString *MRText(NSString *key) NS_FORMAT_ARGUMENT(1);

NS_ASSUME_NONNULL_END
